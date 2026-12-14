#!/usr/bin/env python3
"""Flasher flow fixture: run the PySide6 Flasher (offscreen) with the fake CLI and record the calls.

The Dart flash flow (Flutter Flasher, CliProgrammer) must make the same CLI calls with the same
written bytes (test: flutter/packages/snatchpark_core/test/flash_flow_test.dart).

Needs PySide6 (not in CI). Run after a change of the PySide6 flow:
  python3 tools/make_flow_fixture.py

Writes tests/fixtures/flasher_flow/:
  files/*          input firmware and config files
  scenarios.json   what each scenario selects
  expected.json    per scenario: the CLI calls (paths made generic), warning text, final status
"""
import json
import os
import re
import shutil
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "tests" / "fixtures" / "flasher_flow"
FAKE = ROOT / "tests" / "fake_cli" / "STM32_Programmer_CLI"
FLASHER = ROOT / "SnatchPark_Mainboard_Flasher"
sys.path.insert(0, str(ROOT / "tools"))
import flasher_fixtures as ff  # noqa: E402

F407 = ff.F407

FILES = {
    f"V3.0.0_Bootloader_{F407}.hex": ff.intel_hex([(0x08000000, ff.pattern(300))]),
    f"V4.1.0_Update_{F407}.hex": ff.intel_hex([(0x08008000, ff.pattern(500, 4))]),
    f"V7.1.2_Application_{F407}.hex": ff.intel_hex([(0x08060000, ff.pattern(700, 5))]),
    f"V7.1.2_Application_{F407}.bin": ff.vector_bin(0x08060189, 256),
    f"V8.0.0_Application_{ff.F427}.bin": ff.vector_bin(0x08060189, 64),
    "Application_noversion.bin": ff.vector_bin(0x08060189, 64),
    "InternalConfig-2016.hex": ff.config_hex(ff.CONFIG_TEXT),
    "config-2016.txt": ff.CONFIG_TEXT.replace(b"\n", b"\r\n"),
    "boot_into_config.hex": ff.intel_hex([(0x08003FF0, ff.pattern(32))]),
    f"V4.2.0_Update_{F407}.hex": ff.intel_hex([(0x08010000, ff.pattern(200, 6))]),
    f"V3.0.0_Bootloader_{ff.F427}.hex": ff.intel_hex([(0x08000000, ff.pattern(100, 8))]),
}

BOOT, UPD = f"V3.0.0_Bootloader_{F407}.hex", f"V4.1.0_Update_{F407}.hex"
APP_HEX, APP_BIN = f"V7.1.2_Application_{F407}.hex", f"V7.1.2_Application_{F407}.bin"

# Defaults: Normal, 4000 kHz, board 4 Inch, default addresses, verify and reset on, no config.
SCENARIOS = [
    {"name": "detect", "action": "detect"},
    {"name": "detect_under_reset", "action": "detect", "mode": "Under Reset", "freq": 1800},
    {"name": "detect_other_mcu", "action": "detect", "device": "0x410"},
    {"name": "flash_all_hex_with_config", "action": "flash", "mode": "Under Reset", "freq": 1800,
     "files": {"Bootloader": BOOT, "Update": UPD, "Application": APP_HEX}, "config": "InternalConfig-2016.hex"},
    {"name": "flash_app_bin_no_verify_no_reset", "action": "flash",
     "files": {"Application": APP_BIN}, "verify": False, "reset": False},
    {"name": "flash_config_txt_only", "action": "flash", "config": "config-2016.txt", "config_addr": "0x0800501C"},
    {"name": "flash_boot_update_only", "action": "flash", "files": {"Bootloader": BOOT, "Update": UPD}},
    {"name": "flash_custom_addresses", "action": "flash",
     "starts": {"Update": "0x08010000", "Application": "0x08080000"},
     "files": {"Update": f"V4.2.0_Update_{F407}.hex"}},
    {"name": "flash_wrong_board_file", "action": "flash", "files": {"Application": f"V8.0.0_Application_{ff.F427}.bin"}},
    {"name": "flash_wrong_mcu", "action": "flash", "device": "0x419", "files": {"Application": APP_BIN}},
    {"name": "flash_cli_error", "action": "flash", "fail": True, "files": {"Bootloader": BOOT}},
    {"name": "flash_write_error", "action": "flash", "fail": "write",
     "files": {"Application": APP_BIN}, "config": "InternalConfig-2016.hex"},
    {"name": "flash_file_outside_region", "action": "flash", "files": {"Bootloader": "boot_into_config.hex"}},
    {"name": "flash_app_no_version", "action": "flash", "files": {"Application": "Application_noversion.bin"}},
    {"name": "flash_nothing", "action": "flash"},
    {"name": "flash_10inch_ignores_config", "action": "flash", "board": "10 Inch LCD Version", "device": "0x419",
     "config": "InternalConfig-2016.hex", "files": {"Bootloader": f"V3.0.0_Bootloader_{ff.F427}.hex"}},
    {"name": "flash_bad_config_address", "action": "flash", "config": "InternalConfig-2016.hex",
     "config_addr": "0x08004006"},
    {"name": "flash_read_bad_once", "action": "flash", "read": "bad_once", "files": {"Application": APP_BIN}},
    {"name": "flash_read_bad_same", "action": "flash", "read": "bad_same", "files": {"Application": APP_BIN}},
    {"name": "flash_read_bad_same_new_config", "action": "flash", "read": "bad_same",
     "config": "InternalConfig-2016.hex"},
    {"name": "flash_read_unstable", "action": "flash", "read": "unstable", "files": {"Application": APP_BIN}},
    {"name": "erase", "action": "erase", "mode": "Hot Plug", "freq": 480},
    {"name": "erase_no_board", "action": "erase", "fail": True},
]


LOG_PREFIXES = ("OK", "FAIL", "WARN", "Sector 1 backup", "App metadata", "Internal config", "Board set to",
                "      If sector 1")


def generic_text(text, files_dir, backups_dir):
    """Same as generic(), for paths inside a log line."""
    text = text.replace(str(files_dir) + os.sep, "files/")
    return re.sub(re.escape(str(backups_dir) + os.sep) + r"sector1-\d{8}-\d{6}-\d{3}-(read2|read|write|before-erase)\.bin",
                  lambda m: f"<backups>/{m.group(1)}.bin", text)


def generic(path_text, files_dir):
    """Paths in the CLI arguments: files/<name>, <backups>/read.bin, write.bin, before-erase.bin."""
    p = str(path_text)
    name = Path(p).name
    if Path(p).parent.resolve() == files_dir.resolve():
        return f"files/{name}"
    m = re.fullmatch(r"sector1-\d{8}-\d{6}-\d{3}-(read2|read|write|before-erase)\.bin", name)
    if m:
        return f"<backups>/{m.group(1)}.bin"
    return p


def run_scenarios(files_dir, settings_dir):
    os.environ["QT_QPA_PLATFORM"] = "offscreen"
    os.environ["STM32_PROGRAMMER_CLI"] = str(FAKE)
    sys.path.insert(0, str(FLASHER))
    from PySide6.QtCore import QProcess, QSettings
    from PySide6.QtWidgets import QApplication, QMessageBox
    QSettings.setPath(QSettings.NativeFormat, QSettings.UserScope, str(settings_dir))
    QSettings.setPath(QSettings.IniFormat, QSettings.UserScope, str(settings_dir))
    import SnatchPark_Mainboard_Flasher as gui
    import flasher_core as core

    app = QApplication.instance() or QApplication([])
    messages = []
    QMessageBox.question = staticmethod(lambda *a, **k: QMessageBox.Yes)
    for kind in ("warning", "information", "critical"):
        setattr(QMessageBox, kind, staticmethod(lambda _p, title, text, *a, **k: messages.append(f"{title}: {text}")))

    results = {}
    for sc in SCENARIOS:
        log = Path(tempfile.mkstemp(suffix=".jsonl")[1])
        os.environ["FAKE_CLI_LOG"] = str(log)
        os.environ["FAKE_CLI_DEVICE"] = sc.get("device", "0x413")
        os.environ["FAKE_CLI_FAIL"] = {True: "1", "write": "write"}.get(sc.get("fail"), "0")
        os.environ["FAKE_CLI_READ"] = sc.get("read", "good")
        messages.clear()
        w = gui.MainWindow()
        w.mode.setCurrentText(sc.get("mode", "Normal"))
        w.freq.setCurrentText(str(sc.get("freq", 4000)))
        w.board.setCurrentText(sc.get("board", "4 Inch LCD Version"))
        for row in w.rows:
            row["addr"].setText(sc.get("starts", {}).get(row["name"], f"0x{core.DEFAULT_STARTS[row['name']]:08X}"))
        w.update_regions()
        for row in w.rows:
            f = sc.get("files", {}).get(row["name"])
            row["path"].set_files([])
            if f:
                row["path"].setText(str(files_dir / f))
            row["enable"].setChecked(bool(f))
            w.check_row(row)
        w.cfg_addr.setText(sc.get("config_addr", "0x08004004"))
        if sc.get("config"):
            w.cfg_path.setText(str(files_dir / sc["config"]))
        w.cfg_enable.setChecked(bool(sc.get("config")))
        w.check_config()
        w.verify.setChecked(sc.get("verify", True))
        w.reset.setChecked(sc.get("reset", True))
        {"detect": w.detect, "flash": w.flash, "erase": w.erase_chip}[sc["action"]]()
        idle = 0
        for _ in range(4000):
            app.processEvents()
            running = w.proc is not None and w.proc.state() != QProcess.NotRunning
            idle = 0 if running else idle + 1
            if idle > 40:
                break
            w.proc and w.proc.waitForFinished(5)
        calls = []
        for line in log.read_text().splitlines():
            c = json.loads(line)
            calls.append({"args": [generic(a, files_dir) if ("/" in a or "\\" in a) else a for a in c["args"]],
                          "writes": {generic(k, files_dir): v for k, v in c["writes"].items()}})
        log.unlink()
        lines = [generic_text(l, files_dir, core.app_dir() / "Backups")
                 for l in w.log.toPlainText().splitlines() if l.startswith(LOG_PREFIXES)]
        results[sc["name"]] = {"calls": calls, "messages": list(messages), "log": lines}
        w.write_failed = False
        w.remove_backups()
        w.deleteLater()
    return results


def main():
    shutil.rmtree(OUT, ignore_errors=True)
    (OUT / "files").mkdir(parents=True)
    for name, data in FILES.items():
        (OUT / "files" / name).write_bytes(data)
    (OUT / "scenarios.json").write_text(json.dumps(SCENARIOS, indent=1) + "\n")
    with tempfile.TemporaryDirectory() as t:
        results = run_scenarios(OUT / "files", Path(t))
    (OUT / "expected.json").write_text(json.dumps(results, indent=1, sort_keys=True) + "\n")
    for k, v in results.items():
        print(f"{k:34} {len(v['calls'])} call(s)  {'; '.join(v['messages'])[:60]}")
        for line in v["log"]:
            print("      ", line[:110])


if __name__ == "__main__":
    main()
