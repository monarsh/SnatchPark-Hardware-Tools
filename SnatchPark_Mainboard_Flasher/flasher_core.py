"""Flash map, file checks and STM32_Programmer_CLI commands for the SnatchPark mainboard.

Mainboard MCU: STM32F407ZG or STM32F427IG (1 MB flash, single bank).
Default flash map (the start addresses can be changed in the GUI):
  0x08000000  16 KB  sector 0      Bootloader   (ends at the internal config)
  0x08004000  16 KB  sector 1      Internal config (never erased here)
  0x08008000 352 KB  sectors 2-6   Update       (ends at the Application start)
  0x08060000 640 KB  sectors 7-11  Application  (ends at the flash end)
"""
import json
import math
import os
import re
import shutil
import sys
from dataclasses import dataclass
from pathlib import Path

import firmware_store as store

# STM32F4 1 MB sectors: (index, start, size).
SECTORS = (
    [(i, 0x08000000 + i * 0x4000, 0x4000) for i in range(4)]
    + [(4, 0x08010000, 0x10000)]
    + [(i, 0x08020000 + (i - 5) * 0x20000, 0x20000) for i in range(5, 12)]
)

# Allowed device IDs: 0x413 = STM32F405/407/415/417, 0x419 = STM32F42x/43x.
DEVICE_IDS = {0x413: "STM32F405/407/415/417", 0x419: "STM32F42x/43x"}


@dataclass(frozen=True)
class Region:
    name: str
    start: int
    size: int

    @property
    def end(self):
        return self.start + self.size

    @property
    def sectors(self):
        return [i for i, s, n in SECTORS if s >= self.start and s + n <= self.end]


FLASH_END = 0x08100000
CONFIG_REGION = Region("Internal Config", 0x08004000, 0x4000)
REGION_NAMES = ["Bootloader", "Update", "Application"]
DEFAULT_STARTS = {"Bootloader": 0x08000000, "Update": 0x08008000, "Application": 0x08060000}
SECTOR_STARTS = {s for _, s, _ in SECTORS}


class AddressError(Exception):
    pass


def parse_address(text):
    t = text.strip()
    if not re.fullmatch(r"(0[xX])?[0-9A-Fa-f]{1,8}", t):
        raise AddressError(f"'{text}' is not a hex address")
    return int(t, 16)


def make_regions(starts):
    """starts: {name: start address}. Each region ends where the next one starts.

    Bootloader ends at the internal config, Update ends at the Application start,
    Application ends at the flash end. Starts must be on a sector boundary.
    """
    b, u, a = (starts[n] for n in REGION_NAMES)
    for name in REGION_NAMES:
        if starts[name] not in SECTOR_STARTS:
            raise AddressError(f"{name} 0x{starts[name]:08X} is not a sector start")
    if b >= CONFIG_REGION.start:
        raise AddressError("Bootloader must start below the internal config (0x08004000)")
    if u < CONFIG_REGION.end:
        raise AddressError("Update must start at or after 0x08008000 (after the internal config)")
    if a <= u:
        raise AddressError("Application must start after Update")
    return [
        Region("Bootloader", b, CONFIG_REGION.start - b),
        Region("Update", u, a - u),
        Region("Application", a, FLASH_END - a),
    ]


REGIONS = make_regions(DEFAULT_STARTS)


class FileError(Exception):
    pass


# Boards: name in the GUI -> (file name part, device ID, uses Internal Config, server display type).
# The 10 Inch LCD Version reads its config from the SD card, so it has no Internal Config.
# File names: V<version>_<Region>_<file name part>.hex or .bin (see FirmwareFiles).
BOARDS = {
    "4 Inch LCD Version": ("STM32F407ZGT_4InchLCD", 0x413, True, "4 Inch LCD"),
    "10 Inch LCD Version": ("STM32F427IGT_10InchLCD", 0x419, False, "10 Inch LCD"),
}
# Application firmware per system (server field "system"). File name:
# V<version>_Application_<system part>_<board part>.hex, for example
# V8.8.0_Application_GatedANPR_STM32F427IGT_10InchLCD.hex. The old name without a system part
# (V7.1.2_Application_STM32F427IGT_10InchLCD.hex) is a Gated/ANPR file.
SYSTEMS = {"Gated/ANPR": "GatedANPR", "Baylock": "Baylock"}
DEFAULT_SYSTEM = "Gated/ANPR"
FIRMWARE_DIR = "FirmwareFiles"
OLD_FIRMWARE_DIR = "HexBinFiles"          # name before v1.1: renamed at start
CONFIG_DIR = "InternalConfigs"            # FirmwareFiles/InternalConfigs: InternalConfig-<ID>.hex


def firmware_dir(base):
    """FirmwareFiles in base. An old HexBinFiles folder there is renamed to FirmwareFiles."""
    new, old = Path(base) / FIRMWARE_DIR, Path(base) / OLD_FIRMWARE_DIR
    if not new.exists() and old.is_dir():
        try:
            old.rename(new)
        except OSError:
            return old
    return new


def config_files(folder):
    """Internal config files in folder (InternalConfig-<ID>.hex and config-<ID>.txt), by name."""
    folder = Path(folder)
    if not folder.is_dir():
        return []
    return sorted((f for f in folder.iterdir()
                   if f.is_file() and store.plain_path(f).suffix.lower() in (".hex", ".txt")),
                  key=lambda f: store.plain_name(f).lower())


VERSION_RE = re.compile(r"(?<![0-9A-Za-z.])[vV]?(\d+(?:\.\d+){1,3})(?![0-9.])")


def version_from_name(path):
    """Version text from a file name, for example V7.1.2_Application_....bin -> "7.1.2".

    The last "1.2", "1.2.3" or "1.2.3.4" (with or without "v") in the name is used.
    """
    found = VERSION_RE.findall(store.plain_path(path).stem)
    if not found:
        raise FileError("no version in the file name (for example V7.1.2_Application_....bin)")
    return check_version(found[-1])


def _version_key(v):
    return tuple(int(x) for x in re.findall(r"\d+", v)) or (0,)


INDEX_NAME = "firmware_index.json"      # server data of downloaded files (firmware_download.py)
_index_cache = {}


def file_index(path):
    """Server data of a file from firmware_index.json in its folder, or {}."""
    p = Path(path)
    idx = p.parent / (INDEX_NAME + store.EXT)      # store folder: encrypted index
    if not idx.is_file():
        idx = p.parent / INDEX_NAME
    try:
        mtime = idx.stat().st_mtime_ns
    except OSError:
        return {}
    cached = _index_cache.get(str(idx))
    if not cached or cached[0] != mtime:
        try:
            data = json.loads(store.read_file(idx).decode("utf-8"))
        except (OSError, ValueError):
            data = {}
        cached = (mtime, data if isinstance(data, dict) else {})
        _index_cache[str(idx)] = cached
    entry = cached[1].get(store.plain_name(p))
    return entry if isinstance(entry, dict) else {}


def file_version(path):
    """Version of a firmware file: from the file name, else from the server index."""
    try:
        return version_from_name(path)
    except FileError:
        v = str(file_index(path).get("version") or "").strip()
        if v:
            return check_version(v)
        raise


def _is_app(region_name):
    return region_name.lower() == "application"


def file_part(region_name, board, system=DEFAULT_SYSTEM):
    """Name part of a file: "<Region>_<board part>", Application: "Application_<system>_<board part>"."""
    if _is_app(region_name):
        return f"{region_name}_{SYSTEMS[system]}_{BOARDS[board][0]}"
    return f"{region_name}_{BOARDS[board][0]}"


def firmware_files(folder, region_name, board, ext, system=DEFAULT_SYSTEM):
    """All files for a region and board, highest version first. Files with no version are last.

    A file is in the list when its name has file_part() (for example
    V8.8.0_Application_GatedANPR_STM32F407ZGT_4InchLCD.hex), or when the server index says
    the same kind and display type (a file from the server with another name). Application:
    also the same system; the old name V7.1.2_Application_<board part> and a server file with
    no system are Gated/ANPR files.
    """
    folder = Path(folder)
    keys = [file_part(region_name, board, system).lower()]
    if _is_app(region_name) and system == DEFAULT_SYSTEM:
        keys.append(f"{region_name}_{BOARDS[board][0]}".lower())
    files = []
    if folder.is_dir():
        for f in sorted(folder.iterdir()):
            plain = store.plain_path(f)
            if not f.is_file() or plain.suffix.lower() != f".{ext}":
                continue
            info = file_index(f)
            stem = plain.stem.lower()
            same_system = True
            if _is_app(region_name):
                got = str(info.get("system") or "").strip() or DEFAULT_SYSTEM
                same_system = got == system
            if any(k in stem for k in keys) or (
                    str(info.get("kind", "")).lower() == region_name.lower()
                    and info.get("display_type") == BOARDS[board][3] and same_system):
                files.append(f)
    versioned, other = [], []
    for f in files:
        try:
            versioned.append((_version_key(file_version(f)), f))
        except FileError:
            other.append(f)
    versioned.sort(key=lambda x: x[0], reverse=True)
    return [f for _, f in versioned] + other


def firmware_file(folder, region_name, board, ext, system=DEFAULT_SYSTEM):
    """The file with the highest version (see firmware_files), or a path that does not exist."""
    files = firmware_files(folder, region_name, board, ext, system)
    return files[0] if files else Path(folder) / f"V0.0.0_{file_part(region_name, board, system)}.{ext}"

def file_device_id(path):
    """Device ID that a file is built for, from its name (STM32F407 / STM32F427). None if unknown."""
    name = store.plain_name(path).upper()
    if "STM32F407" in name or "STM32F405" in name:
        return 0x413
    if "STM32F427" in name or "STM32F429" in name:
        return 0x419
    # File from the server: use its display type (4 Inch LCD = F407, 10 Inch LCD = F427).
    display = file_index(path).get("display_type")
    for _, dev, _, disp in BOARDS.values():
        if display == disp:
            return dev
    return None


def board_for_device(dev_id):
    for board, (_, i, _, _) in BOARDS.items():
        if i == dev_id:
            return board
    return None


def hex_segments(path):
    """Return the data records of an Intel HEX file as a list of (address, bytes)."""
    upper = 0
    segs = []
    ended = False
    text = store.read_file(path).decode("latin-1")
    for no, line in enumerate(text.splitlines(), 1):
        line = line.strip()
        if not line:
            continue
        if not line.startswith(":") or not re.fullmatch(r":[0-9A-Fa-f]+", line) or len(line) % 2 == 0:
            raise FileError(f"line {no}: not an Intel HEX record")
        raw = bytes.fromhex(line[1:])
        n, addr, rtype = raw[0], (raw[1] << 8) | raw[2], raw[3]
        if len(raw) != n + 5:
            raise FileError(f"line {no}: bad record length")
        if sum(raw) & 0xFF:
            raise FileError(f"line {no}: bad checksum")
        data = raw[4:4 + n]
        if rtype == 0x00:
            if n:
                segs.append((upper + addr, data))
        elif rtype == 0x01:
            ended = True
            break
        elif rtype == 0x02:
            upper = int.from_bytes(data, "big") << 4
        elif rtype == 0x04:
            upper = int.from_bytes(data, "big") << 16
        elif rtype in (0x03, 0x05):
            pass
        else:
            raise FileError(f"line {no}: unknown record type {rtype:02X}")
    if not ended:
        raise FileError("no end-of-file record")
    if not segs:
        raise FileError("no data")
    return segs


def hex_ranges(path):
    """Return the merged (start, end) address ranges of the data in an Intel HEX file."""
    ranges = sorted((a, a + len(d)) for a, d in hex_segments(path))
    merged = [list(ranges[0])]
    for s, e in ranges[1:]:
        if s <= merged[-1][1]:
            merged[-1][1] = max(merged[-1][1], e)
        else:
            merged.append([s, e])
    return [tuple(r) for r in merged]


def hex_image(path, start):
    """Bytes from 'start' to the last data address of a HEX file. Gaps are 0xFF."""
    segs = hex_segments(path)
    lo = min(a for a, _ in segs)
    if lo != start:
        raise FileError(f"data starts at 0x{lo:08X}, not at 0x{start:08X}")
    end = max(a + len(d) for a, d in segs)
    img = bytearray(b"\xFF" * (end - start))
    for a, d in segs:
        img[a - start:a - start + len(d)] = d
    return bytes(img)


def _read(path):
    """File bytes (store files decrypted). FileError if missing or not readable."""
    p = Path(path)
    if not p.is_file():
        raise FileError("file not found")
    try:
        return store.read_file(p)
    except OSError as e:
        raise FileError(str(e)) from None


def check_file(region, path):
    """Check that the file fits in the region. Returns a short description.

    .hex: all data must be inside the region.
    .bin: written at the region start; size must fit.
    """
    p = Path(path)
    data = _read(p)
    ext = store.plain_path(p).suffix.lower()
    size = len(data)
    if size == 0:
        raise FileError("file is empty")
    if ext == ".bin":
        if size > region.size:
            raise FileError(f"{size} bytes is bigger than the region ({region.size} bytes)")
        # Vector table: word 1 is the reset handler. It must be inside the region,
        # else the file is built for another address.
        head = data[:8]
        if len(head) == 8:
            reset = int.from_bytes(head[4:8], "little") & ~1
            if not region.start <= reset < region.end:
                raise FileError(
                    f"reset handler 0x{reset:08X} is outside the region. "
                    f"The file is built for another address.")
        return f"BIN {size} bytes at 0x{region.start:08X}"
    if ext in (".hex", ".ihex"):
        ranges = hex_ranges(p)
        lo, hi = ranges[0][0], ranges[-1][1]
        if lo < region.start or hi > region.end:
            raise FileError(
                f"data 0x{lo:08X}-0x{hi - 1:08X} is outside the region "
                f"0x{region.start:08X}-0x{region.end - 1:08X}"
            )
        used = sum(e - s for s, e in ranges)
        return f"HEX {used} bytes, 0x{lo:08X}-0x{hi - 1:08X}"
    raise FileError("use a .hex or .bin file")


# ---- Sector 1: internal config + application metadata ----
# Sector 1 (0x08004000, 16 KB) holds two things. An erase removes both, so the
# flasher reads the sector, changes it on the PC, erases it and writes it back.
SECTOR1 = CONFIG_REGION                 # 0x08004000, 16 KB, sector 1
# Internal config: the address is the config text (INTERNAL_CONFIG_ADDRESS).
# CRC16 LE is at address - 4, size u16 LE is at address - 2.
CONFIG_ADDR = 0x08004004                # default INTERNAL_CONFIG_ADDRESS (editable in the GUI)
META_ADDR = 0x08005000                  # application metadata
META_CRC_OFF, META_SIZE_OFF, META_VER_OFF = 0, 2, 6   # CRC16 LE, size u32 LE, version
VERSION_LEN = 15                        # "1.2.3" + null, 15 bytes with the null
META_END = META_ADDR + META_VER_OFF + VERSION_LEN    # 0x08005015


def config_area(data_addr):
    """(start, end) of the config area for a config text address.

    start = data_addr - 4 (CRC16). The area ends at the metadata (0x08005000) or,
    if the config is after the metadata, at the sector end.
    """
    start = data_addr - 4
    if data_addr % 4:
        raise AddressError(f"Internal Config 0x{data_addr:08X} is not a multiple of 4")
    if not SECTOR1.start <= start < SECTOR1.end:
        raise AddressError(f"Internal Config must be from 0x{SECTOR1.start + 4:08X} to "
                           f"0x{SECTOR1.end - 4:08X} (sector 1)")
    if start < META_ADDR:
        end = META_ADDR
    elif start >= META_END:
        end = SECTOR1.end
    else:
        raise AddressError(f"Internal Config overlaps the application metadata "
                           f"0x{META_ADDR:08X}-0x{META_END - 1:08X}")
    if end - start < 0x100:
        raise AddressError("Internal Config area is smaller than 256 bytes")
    return start, end


def crc16_modbus(data):
    """CRC-16/Modbus: reflected poly 0x8005 (0xA001), init 0xFFFF, no final XOR."""
    crc = 0xFFFF
    for b in data:
        crc ^= b
        for _ in range(8):
            crc = (crc >> 1) ^ 0xA001 if crc & 1 else crc >> 1
    return crc


def config_blob(path, data_addr=CONFIG_ADDR):
    """Config bytes [CRC16][size][text] for data_addr - 4, from config-<ID>.txt or a HEX.

    A HEX must start at data_addr - 4 (InternalConfig-<ID>.hex from the Config Generator
    starts at 0x08004000, so it fits the default address 0x08004004).
    """
    p = Path(path)
    data = _read(p)
    ext = store.plain_path(p).suffix.lower()
    if ext == ".txt":
        raw = data.replace(b"\r\n", b"\n").replace(b"\r", b"\n")
        if not raw.endswith(b"\n"):
            raw += b"\n"
        if any(b > 127 for b in raw):
            raise FileError("file contains non-ASCII characters")
        blob = crc16_modbus(raw).to_bytes(2, "little") + len(raw).to_bytes(2, "little") + raw
    elif ext in (".hex", ".ihex"):
        blob = hex_image(p, data_addr - 4)
        n = int.from_bytes(blob[2:4], "little")
        if len(blob) != n + 4 or crc16_modbus(blob[4:]) != int.from_bytes(blob[0:2], "little"):
            raise FileError("not an Internal Config HEX (CRC or size does not match)")
    else:
        raise FileError("use config-<ID>.txt or InternalConfig-<ID>.hex")
    start, end = config_area(data_addr)
    if len(blob) > end - start:
        raise FileError(f"config is {len(blob)} bytes, the area is {end - start} bytes")
    return blob


def config_info(blob):
    m = re.search(rb"^ID=(.+)$", blob[4:], re.MULTILINE)
    gid = m.group(1).decode(errors="replace").strip() if m else "?"
    return f"ID {gid}, {len(blob) - 4} bytes, CRC 0x{int.from_bytes(blob[:2], 'little'):04X}"


def check_version(text):
    t = text.strip()
    if not t:
        raise FileError("enter the application version, for example 1.2.3")
    if not re.fullmatch(r"[\x20-\x7E]+", t):
        raise FileError("version must be ASCII text")
    if len(t) > VERSION_LEN - 1:
        raise FileError(f"version is longer than {VERSION_LEN - 1} characters")
    return t


def app_image(region, path):
    """Application bytes as written to flash: the .bin, or the HEX data from the region start."""
    p = Path(path)
    if store.plain_path(p).suffix.lower() == ".bin":
        return _read(p)
    return hex_image(p, region.start)


def app_metadata(image, version):
    """21 bytes for 0x08005000: CRC16 LE, size u32 LE, version (15 bytes, null at the end)."""
    v = check_version(version).encode("ascii")
    return (crc16_modbus(image).to_bytes(2, "little") + len(image).to_bytes(4, "little")
            + v + b"\x00" * (VERSION_LEN - len(v)))


def build_sector1(old, config=None, metadata=None, config_addr=CONFIG_ADDR):
    """New 16 KB image of sector 1. Parts that are not given stay as they were read.

    The config area (config_addr - 4 to the metadata or the sector end) is set to
    0xFF, then the new config is written.
    """
    if len(old) != SECTOR1.size:
        raise FileError(f"sector 1 read is {len(old)} bytes, not {SECTOR1.size}")
    img = bytearray(old)
    if config is not None:
        start, end = config_area(config_addr)
        a, b = start - SECTOR1.start, end - SECTOR1.start
        img[a:b] = b"\xFF" * (b - a)
        img[a:a + len(config)] = config
    if metadata is not None:
        off = META_ADDR - SECTOR1.start
        img[off:off + len(metadata)] = metadata
    return bytes(img)


def sector1_config_problem(sector, config_addr=CONFIG_ADDR):
    """Check the config in a sector 1 read. None: the config is good or empty (all 0xFF header).

    Otherwise the reason (size or CRC). A bad config in a read can be a bad read: read again.
    """
    start, end = config_area(config_addr)
    a = start - SECTOR1.start
    head = bytes(sector[a:a + 4])
    if head == b"\xFF" * 4:
        return None
    crc = int.from_bytes(head[0:2], "little")
    n = int.from_bytes(head[2:4], "little")
    if n == 0 or n + 4 > end - start:
        return f"config size {n} does not fit the config area ({end - start - 4} bytes)"
    calc = crc16_modbus(sector[a + 4:a + 4 + n])
    if calc != crc:
        return f"config CRC is 0x{calc:04X}, the stored CRC is 0x{crc:04X}"
    return None


def read_metadata(sector):
    """Decode the application metadata from a sector 1 image (for the log)."""
    off = META_ADDR - SECTOR1.start
    m = sector[off:off + 6 + VERSION_LEN]
    if m[:6] == b"\xFF" * 6:
        return "empty"
    ver = m[6:].split(b"\x00")[0].decode(errors="replace")
    return (f"CRC 0x{int.from_bytes(m[0:2], 'little'):04X}, size {int.from_bytes(m[2:6], 'little')}, "
            f"version {ver!r}")


def app_dir():
    """Program folder. For a macOS .app it is the folder that holds the .app.

    FirmwareFiles, STM32CubeProgrammer and Backups are next to the .app, not in it.
    """
    if not getattr(sys, "frozen", False):
        return Path(__file__).parent
    exe = Path(sys.executable).resolve()
    if (sys.platform == "darwin" and exe.parent.name == "MacOS"
            and exe.parents[1].name == "Contents" and exe.parents[2].suffix == ".app"):
        return exe.parents[3]
    return exe.parent


def is_translocated():
    """True when macOS runs the .app from a random read-only copy (App Translocation).

    It happens when the downloaded folder still has the quarantine flag. The program
    then cannot find FirmwareFiles or STM32CubeProgrammer next to the .app.
    """
    return sys.platform == "darwin" and "/AppTranslocation/" in str(Path(sys.executable).resolve())


def find_cli():
    """Find STM32_Programmer_CLI. The bundled copy next to the app comes first."""
    exe = "STM32_Programmer_CLI.exe" if os.name == "nt" else "STM32_Programmer_CLI"
    candidates = [app_dir() / "STM32CubeProgrammer" / "bin" / exe]
    env = os.environ.get("STM32_PROGRAMMER_CLI")
    if env:
        candidates.insert(0, Path(env))
    found = shutil.which(exe)
    if found:
        candidates.append(Path(found))
    if os.name == "nt":
        for base in (os.environ.get("ProgramFiles", r"C:\Program Files"),
                     os.environ.get("ProgramFiles(x86)", r"C:\Program Files (x86)")):
            candidates.append(Path(base) / "STMicroelectronics" / "STM32Cube" / "STM32CubeProgrammer" / "bin" / exe)
    elif sys.platform == "darwin":
        candidates.append(Path("/Applications/STMicroelectronics/STM32Cube/STM32CubeProgrammer/"
                               "STM32CubeProgrammer.app/Contents/MacOs/bin") / exe)
    else:
        candidates.append(Path.home() / "STMicroelectronics" / "STM32Cube" / "STM32CubeProgrammer" / "bin" / exe)
    for c in candidates:
        if c.is_file():
            return c
    return None


def cli_environment(env):
    """Clean environment for STM32_Programmer_CLI (env: dict, changed in place).

    The PyInstaller program sets LD_LIBRARY_PATH to its own folder with Qt 6 from
    PySide6. The CLI then loads that Qt Core with its own Qt libraries, and they do
    not match ("symbol lookup error"). Give the CLI the original values.
    """
    for key in ("LD_LIBRARY_PATH", "DYLD_LIBRARY_PATH"):
        orig = env.pop(key + "_ORIG", None)
        if orig is not None:
            env[key] = orig
        elif getattr(sys, "frozen", False):
            env.pop(key, None)
    for key in ("QT_PLUGIN_PATH", "QT_QPA_PLATFORM_PLUGIN_PATH", "QML2_IMPORT_PATH", "QML_IMPORT_PATH"):
        env.pop(key, None)
    return env


def connect_args(mode="Normal", freq_khz=4000):
    mode_arg = {"Normal": "NORMAL", "Under Reset": "UR", "Hot Plug": "HOTPLUG"}[mode]
    return ["-c", "port=SWD", f"freq={freq_khz}", f"mode={mode_arg}"]


def board_uses_config(board):
    return BOARDS[board][2]


def erase_chip_args(mode="Normal", freq_khz=4000):
    """Full chip erase (all sectors, also the internal config and the metadata)."""
    return connect_args(mode, freq_khz) + ["-e", "all"]


def read_sector1_args(mode, freq_khz, out_file):
    """Connect and read sector 1 to a file (read only)."""
    return connect_args(mode, freq_khz) + ["-r", f"0x{SECTOR1.start:08X}", f"0x{SECTOR1.size:X}", str(out_file)]


def plain_jobs(jobs):
    """(temp_folder, jobs) for the CLI: each store file (.spf) is decrypted into a new temporary
    folder with its plain name. Other files stay. temp_folder is None if no file was a store file.
    The caller deletes temp_folder after the flash.
    """
    import tempfile
    tmp, out = None, []
    try:
        for region, path in jobs:
            if store.is_encrypted(path):
                if tmp is None:
                    tmp = Path(tempfile.mkdtemp(prefix="spf-"))
                plain = tmp / store.plain_name(path)
                plain.write_bytes(_read(path))
                out.append((region, plain))
            else:
                out.append((region, path))
    except BaseException:
        if tmp:
            shutil.rmtree(tmp, ignore_errors=True)
        raise
    return tmp, out


def flash_args(jobs, mode="Normal", freq_khz=4000, verify=True, reset=True, sector1_file=None):
    """jobs: list of (Region, file path). Erase only the sectors of each region, then write.

    sector1_file: new 16 KB image of sector 1. It is written last, after the
    application, so the metadata is only there when the application is there.
    """
    args = connect_args(mode, freq_khz)
    for region, path in jobs:
        first, last = region.sectors[0], region.sectors[-1]
        # Sector range syntax of the CLI: -e [first last]
        args += ["-e", str(first)] if first == last else ["-e", f"[{first}", f"{last}]"]
        args += ["-w", str(path)]
        if store.plain_path(path).suffix.lower() == ".bin":
            args.append(f"0x{region.start:08X}")
        if verify:
            args.append("-v")
    if sector1_file:
        args += ["-e", "1", "-w", str(sector1_file), f"0x{SECTOR1.start:08X}"]
        if verify:
            args.append("-v")
    if reset:
        args += ["-rst"]
    return args


def check_failed_message(dev_id):
    """Reason when the connect step (Detect, or step 1 of Flash or Erase) does not pass."""
    if dev_id is None:
        return "No board found."
    if dev_id not in DEVICE_IDS:
        return f"Device ID 0x{dev_id:03X} is not a SnatchPark mainboard MCU."
    return "STM32_Programmer_CLI reported an error. See the log."


def parse_device_id(text):
    m = re.search(r"Device ID\s*:\s*0x([0-9A-Fa-f]+)", text)
    return int(m.group(1), 16) if m else None


# ---- Progress (same rules as progress.dart of the Flutter Flasher) ----
# Each CLI command (-r read, -e erase, -w write, -v verify; a run without one = connect) is one
# step. A step ends on a step line of the CLI output, or when the next CLI run starts. In a step,
# the bar moves by the CLI percent ("[=====   ]  45%"). With no percent (erase, connect), the bar
# moves by time, up to 90 % of the step.

STEP_LINES = ("Erasing internal memory sector", "File download complete", "Download verified successfully")
_PERCENT = re.compile(r"(\d{1,3})\s*%")
_LETTER = re.compile(r"[A-Za-z]")
# Windows CLI bar: block characters only, no percent. About 100 blocks = 100 % (in more lines).
BLOCKS = "\u2588\u2593\u2592\u2591\u25a0"
# Code page 437 bytes of the block characters (Windows console output of the CLI).
CP437_BLOCKS = {0xDB: "\u2588", 0xB2: "\u2593", 0xB1: "\u2592", 0xB0: "\u2591", 0xFE: "\u25a0",
                0xDC: "\u2584", 0xDF: "\u2580"}


def decode_cli(data, windows):
    """CLI output bytes to text. Windows: ASCII and code page 437 blocks; other: UTF-8."""
    if not windows:
        return data.decode(errors="replace")
    return "".join(chr(b) if b < 0x80 else CP437_BLOCKS.get(b, bytes([b]).decode("latin-1"))
                   for b in data)


def block_count(line):
    """The number of blocks of a Windows bar line, or None if the line is not only blocks."""
    t = line.strip()
    if not t or any(c not in BLOCKS for c in t):
        return None
    return len(t)


def progress_percent(line):
    """The percent of a progress bar line, or None if the line is not only a progress bar."""
    m = _PERCENT.findall(line)
    if not m or _LETTER.search(_PERCENT.sub("", line)):
        return None
    return max(0, min(100, int(m[-1])))


def run_actions(args):
    """The steps (actions) of one CLI run."""
    out = []
    for i, a in enumerate(args):
        if a == "-r":
            out.append("Reading")
        elif a == "-e":
            out.append("Erasing the full chip" if i + 1 < len(args) and args[i + 1] == "all" else "Erasing")
        elif a == "-w":
            out.append("Writing")
        elif a == "-v":
            out.append("Verifying")
    return out or ["Connecting"]


class Progress:
    """Times are seconds (time.monotonic()). The bar never moves back in one operation."""

    def __init__(self):
        self.start(1, 0.0)

    def start(self, total, now):
        self.steps = max(total, 1)
        self.done = 0
        self.percent = None
        self._actions = ["Starting"]
        self._begin = self._step_start = now
        self._run_base = 0
        self._tau = 3.0
        self._shown = 0.0
        self._blocks = 0

    @property
    def action(self):
        """The action of the running step: from the CLI command, not from the output text."""
        i = self.done - self._run_base
        return self._actions[max(0, min(i, len(self._actions) - 1))]

    def command(self, args, now):
        """A CLI run starts: the steps of the run before it are done."""
        if self._actions != ["Starting"]:
            self.done = min(max(self.done, self._run_base + len(self._actions)), self.steps)
        self._actions = run_actions(args)
        self._run_base = self.done
        self.steps = max(self.steps, self._run_base + len(self._actions))
        self.percent = None
        self._blocks = 0
        self._step_start = now
        self._tau = 10.0 if self.action == "Erasing the full chip" else 3.0

    def line(self, line, now):
        """One output line. Returns True if the line is only a progress bar (not for the log)."""
        p = progress_percent(line)
        if p is not None:
            self.percent = p
            return True
        b = block_count(line)
        if b is not None:
            self._blocks += b
            self.percent = min(self._blocks, 100)
            return True
        if any(s in line for s in STEP_LINES) and self._actions != ["Starting"]:
            self.done = min(self.done + 1, self._run_base + len(self._actions), self.steps)
            self.percent = None
            self._blocks = 0
            self._step_start = now
        return False

    def finish(self, ok):
        if ok:
            self.done = self.steps
        self.percent = None

    def _part(self, now):
        if self.percent is not None:
            return self.percent / 100
        return 0.9 * (1 - math.exp(-(now - self._step_start) / self._tau))

    def value(self, now):
        """0..1 for the bar."""
        if self.done >= self.steps:
            return 1.0
        v = max(0.0, min(0.99, (self.done + min(self._part(now), 0.999)) / self.steps))
        self._shown = max(self._shown, v)
        return self._shown

    def text(self, now):
        """"Step 3 of 7: Writing 45 % (12 s)"."""
        step = min(self.done + 1, self.steps)
        p = "" if self.percent is None else f" {self.percent} %"
        return f"Step {step} of {self.steps}: {self.action}{p} ({int(now - self._begin)} s)"
