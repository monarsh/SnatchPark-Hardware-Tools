"""Flasher fixtures: input files + the results of the Python flasher_core (tests/fixtures/flasher).

Used by tools/make_fixtures.py. The Dart flasher core must give the same results.

Layout:
  tests/fixtures/flasher/files/*          HEX, BIN and config input files
  tests/fixtures/flasher/folder/*         empty firmware files + firmware_index.json (file lists)
  tests/fixtures/flasher/expected.json    Python results; an error is {"error": "<message>"}
"""
import hashlib
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "SnatchPark_Mainboard_Flasher"))
import flasher_core as core  # noqa: E402

F407, F427 = "STM32F407ZGT_4InchLCD", "STM32F427IGT_10InchLCD"


# ---- Input files ----
def _record(rtype, addr, data):
    raw = bytes([len(data), (addr >> 8) & 0xFF, addr & 0xFF, rtype]) + bytes(data)
    return ":" + (raw + bytes([(-sum(raw)) & 0xFF])).hex().upper()


def intel_hex(segments, eol="\n", seg_records=False, extra=(), end=True, chunk=16):
    """segments: [(address, bytes)]. Upper address with type 04 (or type 02 if seg_records)."""
    lines, upper = [], None
    for addr, data in segments:
        for i in range(0, len(data), chunk):
            a = addr + i
            if seg_records:
                if a >> 4 & ~0xFFF != upper:
                    upper = (a >> 4) & ~0xFFF
                    lines.append(_record(0x02, 0, upper.to_bytes(2, "big")))
                lines.append(_record(0x00, a - (upper << 4), data[i:i + chunk]))
            else:
                if a >> 16 != upper:
                    upper = a >> 16
                    lines.append(_record(0x04, 0, upper.to_bytes(2, "big")))
                lines.append(_record(0x00, a & 0xFFFF, data[i:i + chunk]))
    lines += list(extra)
    if end:
        lines.append(_record(0x01, 0, b""))
    return (eol.join(lines) + eol).encode()


def _bad_checksum(rec):
    return rec[:-2] + ("01" if rec[-2:] == "00" else "00")


def pattern(n, seed=1):
    return bytes((i * 7 + seed) & 0xFF for i in range(n))


def vector_bin(reset, n=64):
    return (0x2001FFF0).to_bytes(4, "little") + reset.to_bytes(4, "little") + pattern(n - 8, 3)


def config_hex(text, addr=0x08004000, bad_crc=False):
    crc = core.crc16_modbus(text) ^ (1 if bad_crc else 0)
    blob = crc.to_bytes(2, "little") + len(text).to_bytes(2, "little") + text
    return intel_hex([(addr, blob)])


CONFIG_TEXT = b"LANGUAGE=en\nSYSTEM=anpr\nID=2016\nUDP_PORT_TYPE=a\n"


def files():
    fw = {
        # Bootloader region 0x08000000-0x08003FFF.
        f"V3.0.0_Bootloader_{F407}.hex": intel_hex([(0x08000000, pattern(300))]),
        f"V3.0.0_Bootloader_{F407}.bin": vector_bin(0x08000189, 300),
        "boot_too_big.bin": vector_bin(0x08000189, 0x4001),
        "boot_into_config.hex": intel_hex([(0x08003FF0, pattern(32))]),
        # Update region 0x08008000-0x0805FFFF.
        f"V4.1.0_Update_{F427}.hex": intel_hex([(0x08008000, pattern(100)), (0x08010000, pattern(50, 9))],
                                              eol="\r\n"),
        "seg02.hex": intel_hex([(0x0001FFF0, pattern(40))], seg_records=True),  # type 02 records (20-bit)
        # Application region 0x08060000-0x080FFFFF: gap, overlap, start/extra records.
        f"V7.1.2_Application_{F407}.hex": intel_hex(
            [(0x08060000, pattern(64)), (0x08060100, pattern(16, 5)), (0x08060020, pattern(8, 2))],
            extra=[_record(0x05, 0, (0x08060189).to_bytes(4, "big")), _record(0x03, 0, b"\x00\x00\x00\x00")]),
        f"V7.1.2_Application_{F407}.bin": vector_bin(0x08060189, 128),
        "app_wrong_vector.bin": vector_bin(0x08008189),
        "app_short.bin": b"\x00\x01\x02",
        "empty.bin": b"",
        "empty.hex": b"",
        "note.txt": b"hello\n",
        "bad_checksum.hex": (_bad_checksum(_record(0x00, 0, pattern(16))) + "\n:00000001FF\n").encode(),
        "no_eof.hex": intel_hex([(0x08060000, pattern(16))], end=False),
        "only_eof.hex": b":00000001FF\n",
        "not_hex.hex": b"hello\n",
        "odd_length.hex": b":1000000\n:00000001FF\n",
        "bad_length.hex": b":0500000001020304F1\n:00000001FF\n",
        "unknown_type.hex": b":0000000AF6\n:00000001FF\n",
        "lone_cr.hex": intel_hex([(0x08060000, pattern(20))], eol="\r"),
        "blank_lines.hex": b"\n\n" + intel_hex([(0x08060000, pattern(20))]).replace(b"\n", b"\n  \n"),
        "lower_case.hex": intel_hex([(0x08060000, pattern(20))]).lower(),
        "after_eof.hex": intel_hex([(0x08060000, pattern(8))]) + b"garbage\n",
        "app.ihex": intel_hex([(0x08060000, pattern(24))]),
        # Internal configs.
        "config-2016.txt": CONFIG_TEXT.replace(b"\n", b"\r\n"),
        "config-lf-nonl.txt": CONFIG_TEXT.rstrip(b"\n"),
        "config-cr.txt": b"ID=2018\rSYSTEM=gated\r\n",
        "config-noid.txt": b"LANGUAGE=en\r\n",
        "config-emptyid.txt": b"ID=\r\nX=1\r\nID= 77 \r\n",
        "config-empty.txt": b"",
        "config-nonascii.txt": "ID=1\r\nNAME=café\r\n".encode(),
        "config-big.txt": b"".join(b"K%04d=%s\r\n" % (i, b"x" * 40) for i in range(100)) + b"ID=9\r\n",
        "InternalConfig-2016.hex": config_hex(CONFIG_TEXT),
        "InternalConfig-at4004.hex": config_hex(CONFIG_TEXT, addr=0x08004004),
        "InternalConfig-badcrc.hex": config_hex(CONFIG_TEXT, bad_crc=True),
        "InternalConfig-short.hex": intel_hex([(0x08004000, b"\x01\x02")]),
        "config.bin": b"ID=1\n",
    }
    return fw


# ---- File lists (firmware_files, file_version, file_device_id) ----
FOLDER_FILES = [
    f"V2.0.0_Bootloader_{F407}.hex", f"V3.0.0_Bootloader_{F407}.hex", f"V3.0.0_Bootloader_{F407}.bin",
    f"V10.0.0_Bootloader_{F407}.hex", f"V3.0_Bootloader_{F407}.hex", f"v3.0.0.1_Bootloader_{F407}.HEX",
    f"Bootloader_{F407}.hex", f"V3.0.0_Bootloader_{F427}.hex",
    f"V7.1.2_Application_{F407}.hex", f"V8.8.0_Application_{F407}.hex", f"V8.8.0_Application_{F427}.hex",
    "app-2.5.hex", "app-server-only.hex", "boot-from-server.hex", "update-x.hex",
    "release.1.2.3.hex", "x1.2_Application_STM32F407ZGT_4InchLCD.hex", "V1.2.3.4.5_Application_STM32F407ZGT_4InchLCD.hex",
    "V7.1.2_Update_STM32F427IGT_10InchLCD.hex", ".hex", "notes.txt",
    f"V8.9.0_Application_GatedANPR_{F407}.hex", f"V9.0.0_Application_Baylock_{F407}.hex",
    f"V9.1.0_Application_Baylock_{F427}.bin", "app-baylock.hex", "app-gated.hex",
]
FOLDER_INDEX = {
    "app-2.5.hex": {"kind": "application", "version": "2.5.0", "display_type": "4 Inch LCD"},
    "app-server-only.hex": {"kind": "Application", "version": "9.0", "display_type": "4 Inch LCD"},
    "boot-from-server.hex": {"kind": "bootloader", "version": None, "display_type": "4 Inch LCD"},
    "update-x.hex": {"kind": "update", "version": 3, "display_type": "10 Inch LCD"},
    "release.1.2.3.hex": {"kind": "application", "display_type": "10 Inch LCD"},
    "app-baylock.hex": {"kind": "application", "version": "9.5", "display_type": "4 Inch LCD",
                        "system": "Baylock"},
    "app-gated.hex": {"kind": "application", "version": "2.6", "display_type": "4 Inch LCD",
                      "system": "Gated/ANPR"},
    "broken.hex": "not a dict",
}


def _try(fn):
    try:
        return fn()
    except (core.FileError, core.AddressError) as e:
        return {"error": str(e)}


def region_list(regions):
    return [[r.name, r.start, r.size, r.sectors] for r in regions]


def build(dest):
    d = Path(dest) / "flasher"
    (d / "files").mkdir(parents=True)
    (d / "folder").mkdir()
    fw = files()
    for name, data in fw.items():
        (d / "files" / name).write_bytes(data)
    for name in FOLDER_FILES:
        (d / "folder" / name).write_bytes(b"")
    (d / "folder" / core.INDEX_NAME).write_text(json.dumps(FOLDER_INDEX, indent=2, sort_keys=True) + "\n")

    path = lambda n: d / "files" / n  # noqa: E731
    R = {r.name: r for r in core.REGIONS}
    out = {}

    out["sectors"] = [list(s) for s in core.SECTORS]
    out["default_regions"] = region_list(core.REGIONS)
    starts = [
        dict(core.DEFAULT_STARTS),
        {"Bootloader": 0x08000000, "Update": 0x08010000, "Application": 0x08080000},
        {"Bootloader": 0x08000000, "Update": 0x08008000, "Application": 0x08008000},
        {"Bootloader": 0x08004000, "Update": 0x08008000, "Application": 0x08060000},
        {"Bootloader": 0x08000000, "Update": 0x08004000, "Application": 0x08060000},
        {"Bootloader": 0x08000000, "Update": 0x08009000, "Application": 0x08060000},
        {"Bootloader": 0x08000000, "Update": 0x08060000, "Application": 0x08020000},
    ]
    out["make_regions"] = [{"starts": s, "result": _try(lambda s=s: region_list(core.make_regions(s)))}
                           for s in starts]
    out["parse_address"] = [{"text": t, "result": _try(lambda t=t: core.parse_address(t))}
                            for t in ["0x08060000", " 08008000 ", "0X0800c000", "8000000", "0x", "",
                                      "0x123456789", "0xGG", "12 34", "-1"]]
    out["config_area"] = [{"addr": a, "result": _try(lambda a=a: list(core.config_area(a)))}
                          for a in [0x08004004, 0x08004000, 0x08004006, 0x08004F04, 0x08004F08,
                                    0x08005004, 0x08005018, 0x08007F04, 0x08007F08, 0x08008004, 0x08003FFC]]
    names = ["V7.1.2_Application_x.bin", "v2.0_Boot.hex", "fw-1.2.3.4.bin", "fw_1.2.3.4.5.bin",
             "a1.2.hex", "x_V3.0.0_and_V4.1.0.hex", "noversion.hex", "V1_Application.hex",
             "V7.1.2.hex", "dir.v1.2/thing.hex", "V12345678901234.5_x.hex", "1.2"]
    out["version_from_name"] = [{"name": n, "result": _try(lambda n=n: core.version_from_name(n))} for n in names]
    out["check_version"] = [{"text": t, "result": _try(lambda t=t: core.check_version(t))}
                            for t in ["1.2.3", "  7.1.2 ", "", "   ", "1.2.3-beta+abc", "12345678901234",
                                      "123456789012345", "1.2\t3", "café"]]

    out["check_file"] = []
    for name in sorted(fw):
        for rname in core.REGION_NAMES:
            out["check_file"].append({"file": name, "region": rname,
                                      "result": _try(lambda: core.check_file(R[rname], path(name)))})
    out["hex_ranges"] = []
    for name in sorted(fw):
        if name.lower().endswith((".hex", ".ihex")):
            out["hex_ranges"].append({"file": name, "result": _try(
                lambda: [list(r) for r in core.hex_ranges(path(name))])})
    out["config_blob"] = []
    for name in sorted(fw):
        if not (name.startswith(("config", "InternalConfig")) or name == "note.txt"):
            continue
        for addr in (0x08004004, 0x08004008, 0x08005018, 0x08004006):
            def blob(name=name, addr=addr):
                b = core.config_blob(path(name), addr)
                return {"blob": b.hex(), "info": core.config_info(b)}
            out["config_blob"].append({"file": name, "addr": addr, "result": _try(blob)})

    out["app_metadata"] = []
    for name, rname, ver in [
        (f"V7.1.2_Application_{F407}.bin", "Application", "7.1.2"),
        (f"V7.1.2_Application_{F407}.hex", "Application", "7.1.2"),
        ("app.ihex", "Application", "  1.0 "),
        (f"V4.1.0_Update_{F427}.hex", "Update", "4.1.0"),
        (f"V4.1.0_Update_{F427}.hex", "Application", "4.1.0"),
        (f"V7.1.2_Application_{F407}.bin", "Application", ""),
        (f"V7.1.2_Application_{F407}.bin", "Application", "123456789012345"),
    ]:
        def meta(name=name, rname=rname, ver=ver):
            img = core.app_image(R[rname], path(name))
            return {"image_sha256": hashlib.sha256(img).hexdigest(), "image_size": len(img),
                    "metadata": core.app_metadata(img, ver).hex()}
        out["app_metadata"].append({"file": name, "region": rname, "version": ver, "result": _try(meta)})

    olds = {"ff": b"\xFF" * core.SECTOR1.size, "pattern": pattern(core.SECTOR1.size, 11)}
    out["sector1"] = []
    for old in ("ff", "pattern"):
        for cfg, addr, app, ver in [
            (None, core.CONFIG_ADDR, None, None),
            ("config-2016.txt", 0x08004004, None, None),
            ("config-2016.txt", 0x08005018, None, None),
            (None, 0x08004004, f"V7.1.2_Application_{F407}.bin", "7.1.2"),
            ("InternalConfig-2016.hex", 0x08004004, f"V7.1.2_Application_{F407}.hex", "7.1.2"),
            ("config-big.txt", 0x08004004, "app.ihex", "1.0"),
        ]:
            def sec(old=old, cfg=cfg, addr=addr, app=app, ver=ver):
                c = core.config_blob(path(cfg), addr) if cfg else None
                m = core.app_metadata(core.app_image(R["Application"], path(app)), ver) if app else None
                img = core.build_sector1(olds[old], c, m, addr)
                return {"sha256": hashlib.sha256(img).hexdigest(), "metadata": core.read_metadata(img)}
            out["sector1"].append({"old": old, "config": cfg, "addr": addr, "app": app, "version": ver,
                                   "result": _try(sec)})
    out["build_sector1_bad_size"] = _try(lambda: core.build_sector1(b"\xFF" * 100))
    weird = bytearray(b"\xFF" * core.SECTOR1.size)
    off = core.META_ADDR - core.SECTOR1.start
    weird[off:off + 21] = b"\x34\x12\x10\x00\x00\x00" + b"it's\xFF\"x\x00junk\x00\x00\x00\x00\x00"
    out["read_metadata_weird"] = core.read_metadata(bytes(weird))

    folder = d / "folder"
    out["firmware_files"] = []
    for board in core.BOARDS:
        for rname in core.REGION_NAMES:
            for ext in ("hex", "bin"):
                for system in core.SYSTEMS:
                    out["firmware_files"].append({
                        "board": board, "region": rname, "ext": ext, "system": system,
                        "result": [f.name for f in core.firmware_files(folder, rname, board, ext, system)],
                        "first": core.firmware_file(folder, rname, board, ext, system).name})
    out["file_version"] = [{"name": n, "result": _try(lambda n=n: core.file_version(folder / n))}
                           for n in FOLDER_FILES + ["broken.hex"]]
    out["file_device_id"] = [{"name": n, "result": core.file_device_id(folder / n)}
                             for n in FOLDER_FILES + ["stm32f405_x.bin", "STM32F429.hex", "broken.hex"]]
    out["board_for_device"] = [{"id": i, "result": core.board_for_device(i)} for i in (0x413, 0x419, 0x410)]
    out["board_uses_config"] = {b: core.board_uses_config(b) for b in core.BOARDS}

    out["connect_args"] = [{"mode": m, "freq": f, "result": core.connect_args(m, f)}
                           for m, f in [("Normal", 4000), ("Under Reset", 1800), ("Hot Plug", 240)]]
    out["erase_chip_args"] = core.erase_chip_args("Under Reset", 950)
    out["read_sector1_args"] = core.read_sector1_args("Normal", 4000, "Backups/sector1.bin")
    regs = core.make_regions({"Bootloader": 0x08000000, "Update": 0x08010000, "Application": 0x08080000})
    RR = {r.name: r for r in regs}
    out["flash_args"] = []
    for jobs, kw in [
        ([("Bootloader", "fw/boot.hex"), ("Update", "fw/up.BIN"), ("Application", "C:\\fw\\app.bin")], {}),
        ([("Application", "app.hex")], {"verify": False, "reset": False}),
        ([], {"sector1_file": "s1.bin"}),
        ([("Update", "u.hex")], {"mode": "Hot Plug", "freq_khz": 480, "sector1_file": "Backups/new.bin",
                                 "verify": False}),
    ]:
        for regions_name, rmap in (("default", R), ("custom", RR)):
            args = core.flash_args([(rmap[n], p) for n, p in jobs], **kw)
            out["flash_args"].append({"regions": regions_name, "jobs": jobs,
                                      "options": kw, "result": args})
    out["parse_device_id"] = [{"text": t, "result": core.parse_device_id(t)} for t in [
        "ST-LINK SN  : 123\nDevice ID   : 0x413\nDevice name : STM32F405xx",
        "Device ID:0x419", "device id : 0x413", "Device ID : 413", "nothing"]]

    (d / "expected.json").write_text(json.dumps(out, indent=1, sort_keys=True) + "\n")
