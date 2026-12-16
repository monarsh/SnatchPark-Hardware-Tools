#!/usr/bin/env python3
"""SnatchPark Mainboard Flasher.

Flashes the Bootloader, Update and Application regions of the mainboard
(STM32F407 / STM32F427) with ST-LINK over SWD. It runs the bundled
STM32_Programmer_CLI. Each region erases only its own sectors, so the
internal config at 0x08004000 stays.
"""
import re
import shutil
import sys
import time
from datetime import datetime
from pathlib import Path

from PySide6.QtCore import QObject, QProcess, QProcessEnvironment, QSettings, Qt, QThread, QTimer, Signal
from PySide6.QtGui import QAction, QFont, QIcon, QKeySequence, QPixmap
from PySide6.QtWidgets import (
    QApplication, QCheckBox, QComboBox, QDialog, QDialogButtonBox, QFileDialog, QGridLayout, QGroupBox,
    QInputDialog,
    QHBoxLayout, QLabel, QLineEdit, QMainWindow, QMessageBox, QPlainTextEdit,
    QProgressBar, QPushButton, QStatusBar, QStyleFactory, QVBoxLayout, QWidget
)

import firmware_download as fwdl
import firmware_store as store
import flasher_core as core

# Version: CI writes _version.py from the git tag (v1.0.0 -> "1.0.0"). A local run shows "dev".
try:
    from _version import VERSION
except ImportError:
    VERSION = "dev"
VERSION_LABEL = f"v{VERSION}" if VERSION[:1].isdigit() else VERSION

APP_TITLE = "SnatchPark Mainboard Flasher"
ANSI = re.compile(r"\x1b\[[0-9;]*[A-Za-z]")



def _tip(path):
    """Tool tip: the full path, or only the name for a store file (the store folder stays hidden)."""
    return store.plain_name(path) if store.is_encrypted(path) else str(path)


def _browse_start(path):
    """Folder for Browse...: the current file, but never the hidden store."""
    return str(Path.home()) if not path or store.is_encrypted(path) else path

class DownloadWorker(QObject):
    """Downloads all firmware files from the server in a background thread."""
    line = Signal(str)
    step = Signal(int, int)
    done = Signal(str, int)          # error text ("" = OK), HTTP status (0 = none)

    def __init__(self, key, folder, base):
        super().__init__()
        self.key, self.folder, self.base = key, folder, base
        self.stop = False

    def run(self):
        try:
            got, same, failed = fwdl.download_all(
                self.key, self.folder, self.base, log=self.line.emit,
                progress=lambda n, t: self.step.emit(n, t), should_stop=lambda: self.stop)
            self.line.emit(f"Firmwares: {got} new or changed, {same} same, {failed} failed.")
            # Internal configs: HEX files only, into InternalConfigs of the store.
            cgot, csame, cfailed = fwdl.download_configs(
                self.key, Path(self.folder) / fwdl.CONFIG_DIR, self.base, log=self.line.emit,
                progress=lambda n, t: self.step.emit(n, t), should_stop=lambda: self.stop)
            self.line.emit(f"Internal configs: {cgot} new or changed, {csame} same, {cfailed} failed.")
            failed += cfailed
            self.done.emit("" if not failed else f"{failed} file(s) failed", 0)
        except fwdl.DownloadError as e:
            self.done.emit(str(e), e.status or 0)
        except Exception as e:  # noqa: BLE001  (show any problem in the log)
            self.done.emit(f"{type(e).__name__}: {e}", 0)


class FileCombo(QComboBox):
    """Drop-down list of firmware files. text() is the full path of the selected file."""

    def __init__(self, placeholder):
        super().__init__()
        self.setPlaceholderText(placeholder)
        self.setSizeAdjustPolicy(QComboBox.AdjustToMinimumContentsLengthWithIcon)
        self.setMinimumContentsLength(30)

    def set_files(self, files, select_first=True, keep=""):
        self.blockSignals(True)
        self.clear()
        for f in files:
            self.addItem(store.plain_name(f), str(f))
            self.setItemData(self.count() - 1, _tip(f), Qt.ToolTipRole)
        i = self.findData(str(keep)) if keep else -1
        self.setCurrentIndex(i if i >= 0 else (0 if files and select_first else -1))
        self.blockSignals(False)
        self.setToolTip(_tip(self.text()))

    def text(self):
        return self.currentData() or ""

    def setText(self, path):
        # Select the path. A file that is not in the list (Browse...) is added at the top.
        path = str(path)
        if not path:
            self.setCurrentIndex(-1)
            return
        i = self.findData(path)
        if i < 0:
            self.insertItem(0, store.plain_name(path), path)
            self.setItemData(0, _tip(path), Qt.ToolTipRole)
            i = 0
        self.setCurrentIndex(i)
        self.setToolTip(_tip(path))


class MainWindow(QMainWindow):
    def __init__(self):
        super().__init__()
        self.setWindowTitle(f"{APP_TITLE} {VERSION_LABEL}")
        self.resize(1100, 760)
        self.settings = QSettings("SnatchPark", "MainboardFlasher")

        resource_dir = Path(getattr(sys, "_MEIPASS", Path(__file__).parent))
        icon_path = resource_dir / "icon.ico"
        if not icon_path.exists():
            icon_path = resource_dir / "icon.png"
        self.setWindowIcon(QIcon(str(icon_path)))

        self.proc = None
        # True when the last flash or erase failed after it started to write.
        # Then the Backups folder can be needed, so the exit asks before it deletes it.
        self.write_failed = False
        self.queue = []
        self.output = ""
        self.cli = core.find_cli()

        central = QWidget()
        layout = QVBoxLayout(central)

        # Header: logo and title.
        header = QHBoxLayout()
        logo = QLabel()
        pix = QPixmap(str(resource_dir / "icon.png"))
        if not pix.isNull():
            logo.setPixmap(pix.scaled(56, 56, Qt.KeepAspectRatio, Qt.SmoothTransformation))
        title = QLabel(f"{APP_TITLE}  {VERSION_LABEL}")
        tf = title.font()
        tf.setPointSize(16)
        tf.setBold(True)
        title.setFont(tf)
        subtitle = QLabel("STM32F407 / STM32F427  ·  ST-LINK (SWD)\n4 Inch LCD Version  ·  10 Inch LCD Version")
        tbox = QVBoxLayout()
        tbox.addWidget(title)
        tbox.addWidget(subtitle)
        header.addWidget(logo)
        header.addLayout(tbox)
        header.addStretch()
        layout.addLayout(header)

        # Connection.
        conn = QGroupBox("Connection")
        cl = QHBoxLayout(conn)
        self.mode = QComboBox()
        self.mode.addItems(["Normal", "Under Reset", "Hot Plug"])
        self.freq = QComboBox()
        self.freq.addItems(["4000", "1800", "950", "480", "240"])
        self.detect_btn = QPushButton("Detect Board")
        self.detect_btn.clicked.connect(self.detect)
        self.device_label = QLabel("Board: not detected")
        cl.addWidget(QLabel("Mode:"))
        cl.addWidget(self.mode)
        cl.addWidget(QLabel("Frequency (kHz):"))
        cl.addWidget(self.freq)
        cl.addWidget(self.detect_btn)
        self.erase_btn = QPushButton("Erase Chip")
        self.erase_btn.setStyleSheet("color: #c62828;")
        self.erase_btn.clicked.connect(self.erase_chip)
        cl.addWidget(self.erase_btn)
        cl.addWidget(self.device_label, 1)
        layout.addWidget(conn)

        # Firmware: files come from the hidden, encrypted firmware store ("Download Firmwares").
        # No files at start. "Detect Board" sets Board and fills the files. Browse... adds any file.
        fw = QGroupBox("Firmware")
        fl = QHBoxLayout(fw)
        self.fw_dir = store.store_dir()
        self.flash_tmp = None
        self.detected = False
        self.board = QComboBox()
        self.board.addItems(list(core.BOARDS))
        self.fmt = QComboBox()
        self.fmt.addItems(["HEX", "BIN"])
        self.fmt.setCurrentText(self.settings.value("fw/format", "HEX"))
        # Application firmware system: Gated/ANPR or Baylock (selects the Application file).
        self.system = QComboBox()
        self.system.addItems(list(core.SYSTEMS))
        sys_saved = self.settings.value("fw/system", core.DEFAULT_SYSTEM)
        self.system.setCurrentText(sys_saved if sys_saved in core.SYSTEMS else core.DEFAULT_SYSTEM)
        self.system.setToolTip("Application firmware: Gated/ANPR or Baylock")
        self.download_btn = QPushButton("Download Firmwares")
        self.download_btn.setToolTip(f"Download all firmware files and internal config HEX files from the server "
                                     f"(Config > Server Settings) into {core.FIRMWARE_DIR}")
        self.download_btn.clicked.connect(self.download_firmware)
        fl.addWidget(self.download_btn)
        fl.addSpacing(16)
        fl.addWidget(QLabel("Board:"))
        fl.addWidget(self.board)
        fl.addWidget(QLabel("System:"))
        fl.addWidget(self.system)
        fl.addWidget(QLabel("Format:"))
        fl.addWidget(self.fmt)
        fw_note = QLabel(f"Files from {core.FIRMWARE_DIR}. Click \"Detect Board\" to select them.")
        fw_note.setStyleSheet("color: #666;")
        fl.addSpacing(16)
        fl.addWidget(fw_note, 1)
        layout.addWidget(fw)

        # Regions.
        reg = QGroupBox("Regions")
        grid = QGridLayout(reg)
        for c, h in enumerate(["Flash", "Region", "Address", "Size", "Sectors", "File", "", "Check"]):
            lbl = QLabel(h)
            lbl.setStyleSheet("font-weight: bold;")
            grid.addWidget(lbl, 0, c)
        self.rows = []
        self.region_error = None
        # Rows: 1 Bootloader, 2 Internal Config, 3 Update, 4 Application (flash address order).
        for r, name in zip((1, 3, 4), core.REGION_NAMES):
            enable = QCheckBox()
            addr = QLineEdit(self.settings.value(f"addr/{name}", f"0x{core.DEFAULT_STARTS[name]:08X}"))
            addr.setFixedWidth(110)
            size = QLabel("")
            sectors = QLabel("")
            path = FileCombo("Click Detect Board, or Browse...")
            browse = QPushButton("Browse...")
            check = QLabel("")
            check.setWordWrap(True)
            grid.addWidget(enable, r, 0, Qt.AlignCenter)
            grid.addWidget(QLabel(name), r, 1)
            grid.addWidget(addr, r, 2)
            grid.addWidget(size, r, 3)
            grid.addWidget(sectors, r, 4)
            grid.addWidget(path, r, 5)
            grid.addWidget(browse, r, 6)
            grid.addWidget(check, r, 7)
            row = {"name": name, "region": None, "enable": enable, "addr": addr, "size": size,
                   "sectors": sectors, "path": path, "check": check}
            self.rows.append(row)
            browse.clicked.connect(lambda _=False, row=row: self.browse(row))
            path.currentIndexChanged.connect(lambda _, row=row: self.check_row(row))
            addr.editingFinished.connect(self.update_regions)
        # Internal Config row: sector 1, fixed address. Written with read-modify-write.
        r = 2
        self.cfg_enable = QCheckBox()
        # Drop-down list: InternalConfigs of the store (from "Download Firmwares"), or Browse...
        self.cfg_path = FileCombo("Select InternalConfig-<ID>.hex, or Browse...")
        cfg_browse = self.cfg_browse = QPushButton("Browse...")
        self.cfg_check = QLabel("")
        self.cfg_check.setWordWrap(True)
        grid.addWidget(self.cfg_enable, r, 0, Qt.AlignCenter)
        grid.addWidget(QLabel("Internal Config"), r, 1)
        self.cfg_addr = QLineEdit(self.settings.value("cfg/addr", f"0x{core.CONFIG_ADDR:08X}"))
        self.cfg_addr.setFixedWidth(110)
        self.cfg_size = QLabel("")
        grid.addWidget(self.cfg_addr, r, 2)
        grid.addWidget(self.cfg_size, r, 3)
        grid.addWidget(QLabel("1"), r, 4)
        grid.addWidget(self.cfg_path, r, 5)
        grid.addWidget(cfg_browse, r, 6)
        grid.addWidget(self.cfg_check, r, 7)
        cfg_browse.clicked.connect(self.browse_config)
        self.cfg_path.currentIndexChanged.connect(self.config_selected)
        self.load_configs()
        self.cfg_addr.editingFinished.connect(self.check_config)

        # Application metadata in sector 1 (0x08005000): CRC16, size, version.
        # Always written when Application is flashed.
        meta = QHBoxLayout()
        # Version comes from the Application file name (read only).
        self.version = QLineEdit("")
        self.version.setReadOnly(True)
        self.version.setPlaceholderText("from file name")
        self.version.setFixedWidth(120)
        self.version_note = QLabel("")
        meta.addWidget(QLabel("Application version:"))
        meta.addWidget(self.version)
        meta.addWidget(self.version_note)
        meta.addSpacing(16)
        meta_info = QLabel(f"With Application, the CRC16, size and version are written at 0x{core.META_ADDR:08X}.")
        meta_info.setStyleSheet("color: #666;")
        meta.addWidget(meta_info)
        meta.addStretch()
        grid.addLayout(meta, len(core.REGION_NAMES) + 2, 0, 1, 8)

        grid.setColumnStretch(5, 3)
        grid.setColumnStretch(7, 2)
        bottom = QHBoxLayout()
        self.region_note = QLabel("")
        self.region_note.setWordWrap(True)
        default_btn = QPushButton("Default Setting")
        default_btn.clicked.connect(self.default_addresses)
        bottom.addWidget(self.region_note, 1)
        bottom.addWidget(default_btn)
        grid.addLayout(bottom, len(core.REGION_NAMES) + 3, 0, 1, 8)
        layout.addWidget(reg)
        self.update_regions()
        self.check_config()
        self.board.currentTextChanged.connect(lambda _: self.reload_firmware())
        self.board.currentTextChanged.connect(lambda _: self.update_board_ui())
        self.update_board_ui()
        self.fmt.currentTextChanged.connect(lambda _: self.reload_firmware())
        self.system.currentTextChanged.connect(lambda _: self.reload_firmware())

        # Options and Flash button.
        opt = QHBoxLayout()
        self.verify = QCheckBox("Verify after write")
        self.verify.setChecked(True)
        self.reset = QCheckBox("Reset board after flash")
        self.reset.setChecked(True)
        opt.addWidget(self.verify)
        opt.addWidget(self.reset)
        opt.addStretch()
        layout.addLayout(opt)

        self.flash_btn = QPushButton("Flash Selected Regions")
        self.flash_btn.setFixedHeight(44)
        self.flash_btn.clicked.connect(self.flash)
        layout.addWidget(self.flash_btn)

        self.progress = QProgressBar()
        self.progress.setValue(0)
        layout.addWidget(self.progress)
        # Step, action, percent and time of the running Flash, Erase Chip or Detect.
        self.step_label = QLabel("")
        layout.addWidget(self.step_label)
        self.prog = core.Progress()
        self.prog_running = False
        self.cli_started = False
        self.prog_timer = QTimer(self)
        self.prog_timer.setInterval(200)
        self.prog_timer.timeout.connect(self.show_progress)

        layout.addWidget(QLabel("Log:"))
        self.log = QPlainTextEdit()
        self.log.setReadOnly(True)
        self.log.setFont(QFont("Courier New", 9))
        layout.addWidget(self.log, 1)

        self.setCentralWidget(central)
        self.status = QStatusBar()
        self.setStatusBar(self.status)

        menu = self.menuBar().addMenu("File")
        exit_action = QAction("Exit", self)
        exit_action.setShortcut(QKeySequence.Quit)
        exit_action.triggered.connect(self.close)
        menu.addAction(exit_action)

        # Config menu: the server API key for "Download Firmwares".
        config_menu = self.menuBar().addMenu("Config")
        key_action = QAction("Server Settings...", self)
        key_action.setMenuRole(QAction.NoRole)   # macOS: keep it in the Config menu
        key_action.triggered.connect(self.api_key_dialog)
        config_menu.addAction(key_action)

        if self.cli:
            self.status.showMessage(f"STM32_Programmer_CLI: {self.cli}")
        else:
            self.status.showMessage("STM32_Programmer_CLI not found")
            self.log.appendPlainText(
                "STM32_Programmer_CLI not found. Put the STM32CubeProgrammer folder next to the program.")

        self.setStyleSheet("""
            QMainWindow { background: #f0f0f0; }
            QGroupBox { font-weight: bold; border: 1px solid #ccc; border-radius: 4px; margin-top: 8px; padding-top: 16px; }
            QGroupBox::title { subcontrol-origin: margin; left: 10px; padding: 0 4px; }
            QPushButton { padding: 6px 16px; }
        """)

    # ---- Regions ----
    def update_regions(self):
        # Read the start addresses, compute each region, and check the files again.
        try:
            starts = {row["name"]: core.parse_address(row["addr"].text()) for row in self.rows}
            regions = core.make_regions(starts)
            self.region_error = None
        except core.AddressError as e:
            regions = [None] * len(self.rows)
            self.region_error = str(e)
        for row, region in zip(self.rows, regions):
            row["region"] = region
            if region:
                row["addr"].setText(f"0x{region.start:08X}")
                s = region.sectors
                row["size"].setText(f"{region.size // 1024} KB")
                row["sectors"].setText(str(s[0]) if len(s) == 1 else f"{s[0]}-{s[-1]}")
            else:
                row["size"].setText("-")
                row["sectors"].setText("-")
            self.check_row(row)
        if self.region_error:
            self.region_note.setText("❌ " + self.region_error)
            self.region_note.setStyleSheet("color: #c62828;")
        else:
            c = core.CONFIG_REGION
            self.region_note.setText(
                f"Each region ends where the next one starts. Sector 1 (0x{c.start:08X}) is read, "
                f"changed and written back, so the config and the metadata stay.")
            self.region_note.setStyleSheet("color: #666;")

    def default_addresses(self):
        # Default Setting: default addresses, Bootloader/Update/Application ticked,
        # Internal Config unticked.
        for row in self.rows:
            row["addr"].setText(f"0x{core.DEFAULT_STARTS[row['name']]:08X}")
            row["enable"].setChecked(True)
        self.cfg_addr.setText(f"0x{core.CONFIG_ADDR:08X}")
        self.cfg_enable.setChecked(False)
        self.update_regions()
        self.check_config()

    # ---- Firmware download from the server ----
    def ask_api_key(self, force=False):
        key = self.settings.value("server/key", "")
        if key and not force:
            return key
        key, ok = QInputDialog.getText(
            self, "Server API Key",
            "Flasher API key (spf_...).\nMainboard OTA Update: Settings → Mainboard flasher → New flasher key.",
            QLineEdit.Password, "")
        key = key.strip()
        if not ok or not key:
            return ""
        if not key.startswith("spf_"):
            QMessageBox.warning(self, "Server API Key", "A flasher API key starts with spf_.")
            return ""
        self.settings.setValue("server/key", key)
        return key

    def server_url(self):
        return fwdl.server_base(self.settings.value("server/url", ""))

    def api_key_dialog(self):
        """Config > Server Settings: server URL and API key for "Download Firmwares"."""
        saved = self.settings.value("server/key", "")
        dlg = QDialog(self)
        dlg.setWindowTitle("Server Settings")
        dlg.setMinimumWidth(460)
        form = QVBoxLayout(dlg)

        form.addWidget(QLabel("Server URL:"))
        url_row = QHBoxLayout()
        url = QLineEdit(self.server_url())
        default_btn = QPushButton("Default")
        default_btn.setToolTip(fwdl.BASE_URL)
        default_btn.clicked.connect(lambda: url.setText(fwdl.BASE_URL))
        url_row.addWidget(url, 1)
        url_row.addWidget(default_btn)
        form.addLayout(url_row)

        form.addSpacing(8)
        form.addWidget(QLabel("Saved API key: " + (f"spf_…{saved[-4:]}" if saved else "none")))
        form.addWidget(QLabel("New flasher API key (spf_...). Empty = keep the saved key.\n"
                              "Mainboard OTA Update: Settings → Mainboard flasher → New flasher key."))
        edit = QLineEdit()
        edit.setEchoMode(QLineEdit.Password)
        edit.setPlaceholderText("spf_...")
        form.addWidget(edit)
        show = QCheckBox("Show key")
        show.toggled.connect(lambda on: edit.setEchoMode(QLineEdit.Normal if on else QLineEdit.Password))
        form.addWidget(show)
        buttons = QDialogButtonBox(QDialogButtonBox.Save | QDialogButtonBox.Cancel)
        clear_btn = buttons.addButton("Clear Key", QDialogButtonBox.DestructiveRole)
        form.addWidget(buttons)

        def save():
            u = url.text().strip().rstrip("/")
            if not re.fullmatch(r"https?://[^\s/]+(/\S*)?", u):
                QMessageBox.warning(dlg, "Server Settings", "Server URL must start with https:// or http://")
                return
            key = edit.text().strip()
            if key and not key.startswith("spf_"):
                QMessageBox.warning(dlg, "Server Settings", "A flasher API key starts with spf_.")
                return
            if u == fwdl.BASE_URL.rstrip("/"):
                self.settings.remove("server/url")
            else:
                self.settings.setValue("server/url", u)
            msg = f"Server: {u}"
            if key:
                self.settings.setValue("server/key", key)
                msg += f", API key saved (spf_…{key[-4:]})"
            self.status.showMessage(msg)
            dlg.accept()

        def clear():
            self.settings.remove("server/key")
            self.status.showMessage("Server API key cleared")
            dlg.accept()

        buttons.accepted.connect(save)
        buttons.rejected.connect(dlg.reject)
        clear_btn.clicked.connect(clear)
        dlg.exec()

    def download_firmware(self):
        key = self.ask_api_key()
        if not key:
            return
        self.log.appendPlainText("")
        self.log.appendPlainText(f"Download firmwares and internal configs from {self.server_url()} to the firmware store")
        self.progress.setMaximum(1)
        self.progress.setValue(0)
        self.step_label.setText("")
        self.busy(True)
        self.dl_thread = QThread(self)
        self.dl_worker = DownloadWorker(key, self.fw_dir, self.server_url())
        self.dl_worker.moveToThread(self.dl_thread)
        self.dl_thread.started.connect(self.dl_worker.run)
        self.dl_worker.line.connect(self.log.appendPlainText)
        # Connect to methods of the window (not lambdas): Qt then runs them in the GUI thread.
        self.dl_worker.step.connect(self.download_step)
        self.dl_worker.done.connect(self.download_done)
        self.dl_worker.done.connect(self.dl_thread.quit)
        self.dl_thread.start()

    def download_step(self, n, total):
        self.progress.setMaximum(max(total, 1))
        self.progress.setValue(n)

    def download_done(self, error, status):
        self.busy(False)
        if status == 401:
            self.settings.remove("server/key")      # wrong or deleted key: ask again next time
        if error:
            self.log.appendPlainText(f"FAIL  Download: {error}")
            self.status.showMessage("Download failed")
        else:
            self.status.showMessage("Download complete")
        # Show the new files in the lists (after Detect Board) and the new internal configs.
        self.reload_firmware()
        self.load_configs()

    # ---- Firmware folder ----
    def reload_firmware(self):
        # Board or Format changed: select the files again, only after Detect Board.
        if self.detected:
            self.load_firmware()

    def load_firmware(self):
        # Fill each region with V<version>_<Region>_<Board>.<hex|bin> from the folder.
        board, ext = self.board.currentText(), self.fmt.currentText().lower()
        system = self.system.currentText()
        found = 0
        for row in self.rows:
            # All versions in the drop-down list, the highest version selected.
            files = core.firmware_files(self.fw_dir, row["name"], board, ext, system)
            row["path"].set_files(files)
            row["enable"].setChecked(bool(files))
            found += bool(files)
            self.check_row(row)
        self.status.showMessage(f"{found} of {len(self.rows)} files found for {board}, {system} ({ext.upper()})")

    # ---- Files ----
    def browse(self, row):
        start = _browse_start(row["path"].text())
        path, _ = QFileDialog.getOpenFileName(
            self, f"Select {row['name']} file", start, "Firmware (*.hex *.bin);;All Files (*)")
        if path:
            row["path"].setText(path)
            row["enable"].setChecked(True)
            self.check_row(row)

    def update_version(self, row):
        if row["name"] != "Application":
            return
        path = row["path"].text().strip()
        try:
            self.version.setText(core.file_version(path) if path else "")
            self.version_note.setText("")
        except core.FileError as e:
            self.version.setText("")
            self.version_note.setText("❌ " + str(e))
            self.version_note.setStyleSheet("color: #c62828;")

    def check_row(self, row):
        if hasattr(self, "version"):
            self.update_version(row)
        path = row["path"].text().strip()
        if not path:
            row["check"].setText("")
            return False
        if row["region"] is None:
            row["check"].setText("")
            return False
        try:
            info = core.check_file(row["region"], path)
            row["check"].setText("✅ " + info)
            row["check"].setStyleSheet("color: #1a7f37;")
            return True
        except (core.FileError, OSError, ValueError) as e:
            row["check"].setText("❌ " + str(e))
            row["check"].setStyleSheet("color: #c62828;")
            return False

    def update_board_ui(self):
        # The 10 Inch LCD Version uses the SD card config: no Internal Config.
        uses = core.board_uses_config(self.board.currentText())
        for w in (self.cfg_enable, self.cfg_addr, self.cfg_path, self.cfg_browse):
            w.setEnabled(uses)
        if not uses:
            self.cfg_enable.setChecked(False)
        self.check_config()

    def load_configs(self):
        """Fill the Internal Config list from InternalConfigs of the store. Nothing is selected at start."""
        keep = self.cfg_path.text()
        files = core.config_files(self.fw_dir / core.CONFIG_DIR)
        self.cfg_path.set_files(files, select_first=False, keep=keep)
        if keep and self.cfg_path.text() != keep:
            self.cfg_path.setText(keep)          # a Browse... file stays selected
        self.check_config()

    def config_selected(self, _index=0):
        if self.cfg_path.text():
            self.cfg_enable.setChecked(True)
        self.cfg_path.setToolTip(self.cfg_path.text())
        self.check_config()

    def browse_config(self):
        start = _browse_start(self.cfg_path.text())
        path, _ = QFileDialog.getOpenFileName(
            self, "Select Internal Config file", start,
            "Internal Config (config-*.txt InternalConfig-*.hex *.txt *.hex);;All Files (*)")
        if path:
            self.cfg_path.setText(path)
            self.cfg_enable.setChecked(True)
            self.check_config()

    def config_address(self):
        """Config text address from the field. Shows the area size. Raises AddressError."""
        try:
            addr = core.parse_address(self.cfg_addr.text())
            start, end = core.config_area(addr)
        except core.AddressError:
            self.cfg_size.setText("-")
            raise
        self.cfg_addr.setText(f"0x{addr:08X}")
        self.cfg_size.setText(f"{(end - start) // 1024} KB" if end - start >= 1024 else f"{end - start} B")
        return addr

    def check_config(self):
        if not core.board_uses_config(self.board.currentText()):
            self.cfg_check.setText(f"Not used: {self.board.currentText()} uses the SD Card config")
            self.cfg_check.setStyleSheet("color: #666;")
            return None
        try:
            addr = self.config_address()
        except core.AddressError as e:
            self.cfg_check.setText("❌ " + str(e))
            self.cfg_check.setStyleSheet("color: #c62828;")
            return None
        path = self.cfg_path.text().strip()
        if not path:
            self.cfg_check.setText("")
            return None
        try:
            blob = core.config_blob(path, addr)
            self.cfg_check.setText("✅ " + core.config_info(blob))
            self.cfg_check.setStyleSheet("color: #1a7f37;")
            return blob
        except (core.FileError, core.AddressError, OSError, ValueError) as e:
            self.cfg_check.setText("❌ " + str(e))
            self.cfg_check.setStyleSheet("color: #c62828;")
            return None

    def save_settings(self):
        for row in self.rows:
            name = row["name"]
            self.settings.setValue(f"addr/{name}", row["addr"].text().strip())
        self.settings.setValue("fw/format", self.fmt.currentText())
        self.settings.setValue("fw/system", self.system.currentText())
        self.settings.setValue("cfg/addr", self.cfg_addr.text().strip())

    # ---- CLI runs ----
    def busy(self, on):
        for w in (self.detect_btn, self.erase_btn, self.flash_btn, self.mode, self.freq, self.download_btn):
            w.setEnabled(not on)

    # ---- Progress (rules in core.Progress) ----
    def start_progress(self, total):
        self.prog.start(total, time.monotonic())
        self.prog_running = True
        self.prog_timer.start()
        self.show_progress()

    def end_progress(self, ok):
        if not self.prog_running:
            return
        self.prog_running = False
        self.prog_timer.stop()
        self.prog.finish(ok)
        self.show_progress()
        if not ok:
            self.step_label.setText(self.step_label.text() + " - stopped")

    def show_progress(self):
        now = time.monotonic()
        self.progress.setMaximum(1000)
        self.progress.setValue(int(self.prog.value(now) * 1000))
        self.step_label.setText(self.prog.text(now))

    def run_cli(self, args, on_done):
        if not self.cli:
            QMessageBox.critical(self, "Error", "STM32_Programmer_CLI not found.")
            self.end_progress(False)
            return
        self.cli_started = True
        if self.prog_running:
            self.prog.command(args, time.monotonic())
        self.output = ""
        self.on_done = on_done
        self.proc = QProcess(self)
        env = core.cli_environment({k: v for k, v in (
            e.split("=", 1) for e in QProcessEnvironment.systemEnvironment().toStringList() if "=" in e)})
        penv = QProcessEnvironment()
        for k, v in env.items():
            penv.insert(k, v)
        self.proc.setProcessEnvironment(penv)
        self.proc.setProcessChannelMode(QProcess.MergedChannels)
        self.proc.readyReadStandardOutput.connect(self.read_output)
        self.proc.finished.connect(self.cli_finished)
        self.proc.errorOccurred.connect(self.cli_error)
        self.log.appendPlainText("> STM32_Programmer_CLI " + " ".join(args))
        self.busy(True)
        self.proc.start(str(self.cli), args)

    def read_output(self):
        text = ANSI.sub("", core.decode_cli(bytes(self.proc.readAllStandardOutput()), sys.platform == "win32"))
        self.output += text
        for line in text.replace("\r", "\n").splitlines():
            line = line.rstrip()
            if not line.strip() or set(line.strip()) <= set("-="):
                continue
            if self.prog.line(line, time.monotonic()):
                continue  # a progress bar line: shown in the bar, not in the log
            self.log.appendPlainText(line)

    def cli_error(self, err):
        if err == QProcess.FailedToStart:
            self.busy(False)
            self.log.appendPlainText(f"FAIL  Cannot start {self.cli}")
            self.end_progress(False)

    def cli_finished(self, code, _status):
        self.busy(False)
        failed = code != 0 or re.search(r"^\s*Error:", self.output, re.MULTILINE)
        self.cli_started = False
        self.on_done(not failed, self.output)
        if not self.cli_started:
            self.end_progress(False)  # the flow stopped (a success calls end_progress(True) first)

    def show_device(self, text):
        dev_id = core.parse_device_id(text)
        name = re.search(r"Device name\s*:\s*(.+)", text)
        size = re.search(r"Flash size\s*:\s*(.+)", text)
        if dev_id is None:
            self.device_label.setText("Board: not detected")
            return None
        label = f"Board: {name.group(1).strip() if name else '?'} (ID 0x{dev_id:03X})"
        if size:
            label += f", flash {size.group(1).strip()}"
        self.device_label.setText(label)
        return dev_id

    def erase_chip(self):
        if QMessageBox.question(
                self, "Erase Chip",
                "Erase the full chip?\n\nAll regions are erased: Bootloader, Internal Config,\n"
                "application metadata, Update and Application.\n"
                "The board does not start until you flash it again.\n\n"
                "Sector 1 (config and metadata) is read to the Backups folder first.\n"
                "The Backups folder is deleted when you exit the flasher.") != QMessageBox.Yes:
            return
        backups = core.app_dir() / "Backups"
        backups.mkdir(exist_ok=True)
        stamp = datetime.now().strftime("%Y%m%d-%H%M%S-%f")[:-3]
        self.erase_backup = backups / f"sector1-{stamp}-before-erase.bin"
        self.start_progress(2)
        self.log.appendPlainText("")
        # Step 1: connect, check the MCU, back up sector 1 (read only). Step 2: erase all.
        self.run_cli(core.read_sector1_args(self.mode.currentText(), int(self.freq.currentText()),
                                            self.erase_backup), self.erase_checked)

    def erase_checked(self, ok, text):
        dev_id = self.show_device(text)
        if not ok or dev_id not in core.DEVICE_IDS:
            msg = core.check_failed_message(dev_id)
            self.log.appendPlainText("FAIL  " + msg + " Nothing was erased.")
            self.status.showMessage("Erase failed")
            return
        self.log.appendPlainText(f"Sector 1 backup: {self.erase_backup}")
        self.run_cli(core.erase_chip_args(self.mode.currentText(), int(self.freq.currentText())), self.erase_done)

    def erase_done(self, ok, _text):
        self.write_failed = not ok
        if ok:
            self.end_progress(True)
            self.log.appendPlainText("OK    Chip erased.")
            self.status.showMessage("Chip erased")
        else:
            self.log.appendPlainText("FAIL  Erase failed. See the log.")
            self.status.showMessage("Erase failed")

    def detect(self):
        self.log.appendPlainText("")
        self.start_progress(1)
        self.run_cli(core.connect_args(self.mode.currentText(), int(self.freq.currentText())), self.detect_done)

    def detect_done(self, ok, text):
        dev_id = self.show_device(text)
        if ok and dev_id in core.DEVICE_IDS:
            self.end_progress(True)
            self.status.showMessage("Board detected")
            board = core.board_for_device(dev_id)
            if board:
                self.board.blockSignals(True)
                self.board.setCurrentText(board)
                self.board.blockSignals(False)
                self.update_board_ui()
                self.log.appendPlainText(f"Board set to {board} from the device ID.")
            # Select the files from the store for this board.
            self.detected = True
            self.load_firmware()
            self.log.appendPlainText(self.status.currentMessage())
        elif dev_id is not None:
            self.log.appendPlainText("FAIL  " + core.check_failed_message(dev_id))
        else:
            self.log.appendPlainText("FAIL  No board. Check the ST-LINK cable, board power, or try mode Under Reset.")

    def flash(self):
        self.update_regions()
        if self.region_error:
            QMessageBox.warning(self, "Address", self.region_error)
            return
        jobs = []
        for row in self.rows:
            if not row["enable"].isChecked():
                continue
            if not self.check_row(row):
                QMessageBox.warning(self, "Check File", f"{row['name']}: {row['check'].text()[2:]}")
                return
            jobs.append((row["region"], row["path"].text().strip()))

        # Sector 1 parts: internal config and application metadata.
        self.config = None
        self.config_addr = None
        self.metadata = None
        if self.cfg_enable.isChecked() and core.board_uses_config(self.board.currentText()):
            self.config = self.check_config()
            self.config_addr = self.config_address() if self.config is not None else None
            if self.config is None:
                QMessageBox.warning(self, "Check File", f"Internal Config: {self.cfg_check.text()[2:] or 'no file'}")
                return
        app_job = next(((r, p) for r, p in jobs if r.name == "Application"), None)
        if app_job:
            try:
                version = core.file_version(app_job[1])
                self.metadata = core.app_metadata(core.app_image(*app_job), version)
            except (core.FileError, OSError) as e:
                QMessageBox.warning(self, "Application metadata", str(e))
                return
        self.need_s1 = self.config is not None or self.metadata is not None

        if not jobs and not self.need_s1:
            QMessageBox.information(self, "Flash", "Select at least one region and its file.")
            return
        self.save_settings()
        lines = [f"{r.name}  0x{r.start:08X}  sectors {r.sectors[0]}-{r.sectors[-1]}" for r, _ in jobs]
        if self.need_s1:
            parts = [n for n, v in (("config", self.config), ("app metadata", self.metadata)) if v is not None]
            lines.insert(0, f"Sector 1  0x{core.SECTOR1.start:08X}  read, change {' + '.join(parts)}, write back")
        if QMessageBox.question(self, "Flash", "Flash these regions?\n\n" + "\n".join(lines)) != QMessageBox.Yes:
            return
        self.jobs = jobs
        per = 3 if self.verify.isChecked() else 2
        # Connect or read sector 1, then erase + write (+ verify) per region and for sector 1.
        self.start_progress(1 + (len(jobs) + (1 if self.need_s1 else 0)) * per)
        self.log.appendPlainText("")
        # Step 1: connect, check the MCU, and read sector 1 if needed (read only).
        mode, freq = self.mode.currentText(), int(self.freq.currentText())
        if self.need_s1:
            backups = core.app_dir() / "Backups"
            backups.mkdir(exist_ok=True)
            stamp = datetime.now().strftime("%Y%m%d-%H%M%S-%f")[:-3]
            self.s1_read = backups / f"sector1-{stamp}-read.bin"
            self.s1_write = backups / f"sector1-{stamp}-write.bin"
            self.s1_read2 = backups / f"sector1-{stamp}-read2.bin"
            self.run_cli(core.read_sector1_args(mode, freq, self.s1_read), self.flash_checked)
        else:
            self.run_cli(core.connect_args(mode, freq), self.flash_checked)

    def flash_checked(self, ok, text):
        dev_id = self.show_device(text)
        if not ok or dev_id not in core.DEVICE_IDS:
            msg = core.check_failed_message(dev_id)
            self.log.appendPlainText("FAIL  " + msg + " Nothing was written.")
            self.status.showMessage("Flash failed")
            return
        for region, path in self.jobs:
            want = core.file_device_id(path)
            if want is not None and want != dev_id:
                self.log.appendPlainText(
                    f"FAIL  {region.name}: {Path(path).name} is for device 0x{want:03X}, "
                    f"the board is 0x{dev_id:03X}. Nothing was written.")
                self.status.showMessage("Flash failed")
                return
        if self.need_s1:
            try:
                old = self.s1_read.read_bytes()
            except OSError as e:
                self.log.appendPlainText(f"FAIL  Sector 1: {e}. Nothing was written.")
                self.status.showMessage("Flash failed")
                return
            problem = core.sector1_config_problem(old, self.config_addr or core.CONFIG_ADDR)
            if problem:
                # A bad config in the read can be a bad read: read again before the erase.
                self.log.appendPlainText(f"WARN  Sector 1 read: {problem}. Reading again.")
                self.s1_first = old
                self.run_cli(core.read_sector1_args(self.mode.currentText(), int(self.freq.currentText()),
                                                    self.s1_read2), self.flash_read2_done)
                return
            self.flash_write(old)
        else:
            self.flash_write(None)

    def flash_read2_done(self, ok, _text):
        new_read = None
        if ok:
            try:
                new_read = self.s1_read2.read_bytes()
            except OSError:
                new_read = None
        if new_read is None:
            self.log.appendPlainText("FAIL  Sector 1 read 2 failed. Nothing was written.")
            self.status.showMessage("Flash failed")
            return
        problem = core.sector1_config_problem(new_read, self.config_addr or core.CONFIG_ADDR)
        if problem is None:
            self.log.appendPlainText("OK    Sector 1 read 2 is good. It is used.")
        elif new_read == self.s1_first:
            keep = "It is replaced by the new config." if self.config is not None else "It is kept as it is."
            self.log.appendPlainText(
                f"WARN  Sector 1 is the same in 2 reads: the config on the board is bad ({problem}). {keep}")
        else:
            self.log.appendPlainText(
                f"FAIL  Sector 1 reads are not stable ({problem}). Nothing was written. "
                "Use a lower kHz or mode Under Reset, and check the ST-LINK wires.")
            self.status.showMessage("Flash failed")
            return
        self.s1_read = self.s1_read2
        self.flash_write(new_read)

    def flash_write(self, old):
        # Step 2: erase and write the regions, then sector 1 (config and metadata).
        sector1_file = None
        if old is not None:
            try:
                new = core.build_sector1(old, self.config, self.metadata,
                                         self.config_addr or core.CONFIG_ADDR)
                self.s1_write.write_bytes(new)
            except (core.FileError, OSError) as e:
                self.log.appendPlainText(f"FAIL  Sector 1: {e}. Nothing was written.")
                self.status.showMessage("Flash failed")
                return
            self.log.appendPlainText(f"Sector 1 backup: {self.s1_read}")
            self.log.appendPlainText(f"App metadata before: {core.read_metadata(old)}")
            self.log.appendPlainText(f"App metadata after : {core.read_metadata(new)}")
            if self.config is not None:
                self.log.appendPlainText(
                    f"Internal config    : {core.config_info(self.config)} at 0x{self.config_addr:08X}")
            sector1_file = self.s1_write
        # Store files are encrypted: the CLI gets plain copies in a temporary folder.
        # flash_done deletes them.
        try:
            self.flash_tmp, jobs = core.plain_jobs(self.jobs)
        except (core.FileError, OSError) as e:
            self.log.appendPlainText(f"FAIL  {e}. Nothing was written.")
            self.status.showMessage("Flash failed")
            return
        args = core.flash_args(jobs, self.mode.currentText(), int(self.freq.currentText()),
                               self.verify.isChecked(), self.reset.isChecked(), sector1_file)
        self.run_cli(args, self.flash_done)

    def flash_done(self, ok, _text):
        self.remove_flash_tmp()
        self.write_failed = not ok
        if ok:
            self.end_progress(True)
            self.log.appendPlainText("OK    Flash complete.")
            self.status.showMessage("Flash complete")
        else:
            self.log.appendPlainText("FAIL  Flash failed. See the log.")
            if getattr(self, "need_s1", False):
                self.log.appendPlainText(
                    f"      If sector 1 is empty now, flash the backup: {self.s1_read} at 0x{core.SECTOR1.start:08X}")
            self.status.showMessage("Flash failed")

    def closeEvent(self, event):
        if getattr(self, "dl_thread", None) and self.dl_thread.isRunning():
            self.dl_worker.stop = True
            self.dl_thread.quit()
            self.dl_thread.wait(5000)
        if self.proc and self.proc.state() != QProcess.NotRunning:
            if QMessageBox.question(self, "Exit", "Flashing is running. Stop and exit?") != QMessageBox.Yes:
                event.ignore()
                return
            self.proc.kill()
        self.save_settings()
        self.remove_flash_tmp()
        self.remove_backups()
        event.accept()

    def remove_flash_tmp(self):
        if self.flash_tmp:
            shutil.rmtree(self.flash_tmp, ignore_errors=True)
            self.flash_tmp = None

    def remove_backups(self):
        # Delete the Backups folder (sector 1 read/write images) at exit.
        # If the last flash or erase failed, ask first: the backup can restore sector 1.
        backups = core.app_dir() / "Backups"
        if not backups.is_dir():
            return
        if self.write_failed and any(backups.iterdir()):
            if QMessageBox.question(
                    self, "Backups",
                    f"The last flash or erase failed.\n\nKeep the sector 1 backup?\n{backups}") == QMessageBox.Yes:
                return
        shutil.rmtree(backups, ignore_errors=True)


def main():
    if sys.platform == "win32" and getattr(sys, "frozen", False):
        # PyInstaller sets the DLL folder to its own folder. Child processes get it.
        # Reset it, so STM32_Programmer_CLI loads only its own DLLs.
        import ctypes
        ctypes.windll.kernel32.SetDllDirectoryW(None)
    if sys.platform == "darwin" and getattr(sys, "frozen", False):
        # Finder starts a .app in "/". Use the folder that holds the .app.
        import os
        os.chdir(core.app_dir())
    app = QApplication(sys.argv)
    app.setStyle(QStyleFactory.create("Fusion"))
    if core.is_translocated():
        QMessageBox.warning(
            None, "SnatchPark Mainboard Flasher",
            "macOS runs this program from a temporary copy.\n\n"
                "Close it. In Terminal, run:\n"
                "xattr -dr com.apple.quarantine <the unzipped folder>\n\n"
                "Then open the program again. See README.txt.")
    window = MainWindow()
    window.show()
    sys.exit(app.exec())


if __name__ == "__main__":
    main()
