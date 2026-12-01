"""Flash map, file checks and STM32_Programmer_CLI commands for the SnatchPark mainboard.

Mainboard MCU: STM32F407ZG or STM32F427IG (1 MB flash, single bank).
Default flash map (the start addresses can be changed in the GUI):
  0x08000000  16 KB  sector 0      Bootloader   (ends at the internal config)
  0x08004000  16 KB  sector 1      Internal config (never erased here)
  0x08008000 352 KB  sectors 2-6   Update       (ends at the Application start)
  0x08060000 640 KB  sectors 7-11  Application  (ends at the flash end)
"""
import os
import re
import shutil
import sys
from dataclasses import dataclass
from pathlib import Path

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


# Boards: name in the GUI -> (file name part, device ID).
# File names: 0_<Region>_<file name part>.hex or .bin (see HexBinFiles).
BOARDS = {
    "4 Inch LCD Version": ("STM32F407ZGT_4InchLCD", 0x413),
    "10 Inch LCD Version": ("STM32F427IGT_10InchLCD", 0x419),
}
FIRMWARE_DIR = "HexBinFiles"


def firmware_file(folder, region_name, board, ext):
    return Path(folder) / f"0_{region_name}_{BOARDS[board][0]}.{ext}"


def file_device_id(path):
    """Device ID that a file is built for, from its name (STM32F407 / STM32F427). None if unknown."""
    name = Path(path).name.upper()
    if "STM32F407" in name or "STM32F405" in name:
        return 0x413
    if "STM32F427" in name or "STM32F429" in name:
        return 0x419
    return None


def board_for_device(dev_id):
    for board, (_, i) in BOARDS.items():
        if i == dev_id:
            return board
    return None


def hex_ranges(path):
    """Return the merged (start, end) address ranges of the data in an Intel HEX file."""
    upper = 0
    ranges = []
    ended = False
    with open(path, "r") as f:
        for no, line in enumerate(f, 1):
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
                    start = upper + addr
                    ranges.append((start, start + n))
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
    if not ranges:
        raise FileError("no data")
    ranges.sort()
    merged = [list(ranges[0])]
    for s, e in ranges[1:]:
        if s <= merged[-1][1]:
            merged[-1][1] = max(merged[-1][1], e)
        else:
            merged.append([s, e])
    return [tuple(r) for r in merged]


def check_file(region, path):
    """Check that the file fits in the region. Returns a short description.

    .hex: all data must be inside the region.
    .bin: written at the region start; size must fit.
    """
    p = Path(path)
    if not p.is_file():
        raise FileError("file not found")
    ext = p.suffix.lower()
    size = p.stat().st_size
    if size == 0:
        raise FileError("file is empty")
    if ext == ".bin":
        if size > region.size:
            raise FileError(f"{size} bytes is bigger than the region ({region.size} bytes)")
        # Vector table: word 1 is the reset handler. It must be inside the region,
        # else the file is built for another address.
        with open(p, "rb") as f:
            head = f.read(8)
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


def app_dir():
    return Path(sys.executable).parent if getattr(sys, "frozen", False) else Path(__file__).parent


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


def flash_args(jobs, mode="Normal", freq_khz=4000, verify=True, reset=True):
    """jobs: list of (Region, file path). Erase only the sectors of each region, then write."""
    args = connect_args(mode, freq_khz) + ["-q"]
    for region, path in jobs:
        first, last = region.sectors[0], region.sectors[-1]
        # Sector range syntax of the CLI: -e [first last]
        args += ["-e", str(first)] if first == last else ["-e", f"[{first}", f"{last}]"]
        args += ["-w", str(path)]
        if Path(path).suffix.lower() == ".bin":
            args.append(f"0x{region.start:08X}")
        if verify:
            args.append("-v")
    if reset:
        args += ["-rst"]
    return args


def parse_device_id(text):
    m = re.search(r"Device ID\s*:\s*0x([0-9A-Fa-f]+)", text)
    return int(m.group(1), 16) if m else None
