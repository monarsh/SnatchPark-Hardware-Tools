#!/usr/bin/env python3
"""SnatchPark Mainboard Config Generator.

One window with two tabs:
  - SD Card Config:  pole table -> config-<PoleID>.txt files (CRLF).
  - Internal Config: config-*.txt files -> Intel HEX at 0x08004000.
"""
import sys
from pathlib import Path

from PySide6.QtWidgets import (
    QApplication, QMainWindow, QMessageBox, QTabWidget, QStatusBar, QLabel, QStyleFactory,
    QWidget, QVBoxLayout, QHBoxLayout
)
from PySide6.QtCore import Qt
from PySide6.QtGui import QAction, QKeySequence, QIcon, QPixmap

from sdcard_tab import SDCardTab
from internal_tab import InternalWidget

# Version: CI writes _version.py from the git tag (v1.0.0 -> "1.0.0"). A local run shows "dev".
try:
    from _version import VERSION
except ImportError:
    VERSION = "dev"
VERSION_LABEL = f"v{VERSION}" if VERSION[:1].isdigit() else VERSION

APP_TITLE = "SnatchPark Mainboard Config Generator"


class MainWindow(QMainWindow):
    def __init__(self):
        super().__init__()
        self.setWindowTitle(f"{APP_TITLE} {VERSION_LABEL}")
        self.resize(1400, 800)

        resource_dir = Path(getattr(sys, "_MEIPASS", Path(__file__).parent))
        icon_path = resource_dir / "icon.ico"
        if not icon_path.exists():
            icon_path = resource_dir / "icon.png"
        self.setWindowIcon(QIcon(str(icon_path)))

        self.status = QStatusBar()
        self.setStatusBar(self.status)
        self.status_label = QLabel("Ready")
        self.status.addPermanentWidget(self.status_label)
        self.status.showMessage("Ready")

        self.sdcard = SDCardTab(self.status, self.status_label, resource_dir)
        self.internal = InternalWidget(lambda: self.sdcard.output_dir)

        self.tabs = QTabWidget()
        self.tabs.addTab(self.sdcard, "SD Card Config")
        self.tabs.addTab(self.internal, "Internal Config")

        # Header: logo, title with version, subtitle (same as the Flasher).
        central = QWidget()
        layout = QVBoxLayout(central)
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
        subtitle = QLabel("SD Card Config (config-<ID>.txt)  ·  Internal Config (Intel HEX at 0x08004000)")
        tbox = QVBoxLayout()
        tbox.addWidget(title)
        tbox.addWidget(subtitle)
        header.addWidget(logo)
        header.addLayout(tbox)
        header.addStretch()
        layout.addLayout(header)
        layout.addWidget(self.tabs, 1)
        self.setCentralWidget(central)

        # Load the files again when a tab is shown.
        self.tabs.currentChanged.connect(self._tab_shown)

        # Files from the SD Card tab go to the Internal Config list, ready for HEX output.
        self.sdcard.configs_generated.connect(self.internal.add_paths)

        self._setup_menu()
        self._apply_styles()

    def _setup_menu(self):
        menubar = self.menuBar()
        file_menu = menubar.addMenu("File")

        load_action = QAction("Load CSV...", self)
        load_action.setShortcut(QKeySequence.Open)
        load_action.triggered.connect(self._sdcard_action(self.sdcard.load_csv))
        file_menu.addAction(load_action)

        save_action = QAction("Save CSV...", self)
        save_action.setShortcut(QKeySequence.Save)
        save_action.triggered.connect(self._sdcard_action(self.sdcard.save_csv))
        file_menu.addAction(save_action)

        file_menu.addSeparator()

        exit_action = QAction("Exit", self)
        exit_action.setShortcut(QKeySequence.Quit)
        exit_action.triggered.connect(self.close)
        file_menu.addAction(exit_action)


    def _tab_shown(self, index):
        widget = self.tabs.widget(index)
        if widget is self.sdcard:
            self.sdcard.reload_if_changed()
        elif widget is self.internal:
            self.internal.preload()

    def _sdcard_action(self, func):
        # Menu actions work on the SD Card tab. Show that tab first.
        def run():
            self.tabs.setCurrentWidget(self.sdcard)
            func()
        return run

    def _apply_styles(self):
        self.setStyleSheet("""
            QMainWindow { background: #f0f0f0; }
            QGroupBox { font-weight: bold; border: 1px solid #ccc; border-radius: 4px; margin-top: 8px; padding-top: 16px; }
            QGroupBox::title { subcontrol-origin: margin; left: 10px; padding: 0 4px; }
            QPushButton { padding: 6px 16px; }
            QTableWidget { gridline-color: #d0d0d0; }
            QHeaderView::section { background: #e0e0e0; padding: 4px; border: 1px solid #ccc; }
        """)


def macos_app_folder():
    """Folder that holds the macOS .app, or None when not a frozen macOS .app."""
    if sys.platform != "darwin" or not getattr(sys, "frozen", False):
        return None
    exe = Path(sys.executable).resolve()
    if exe.parent.name == "MacOS" and exe.parents[1].name == "Contents" and exe.parents[2].suffix == ".app":
        return exe.parents[3]
    return exe.parent


def main():
    folder = macos_app_folder()
    if folder:
        # Finder starts a .app in "/". list.csv and Config_Files are next to the .app.
        import os
        os.chdir(folder)
    app = QApplication(sys.argv)
    app.setStyle(QStyleFactory.create("Fusion"))
    if folder and "/AppTranslocation/" in str(folder):
        QMessageBox.warning(
            None, APP_TITLE,
            "macOS runs this program from a temporary copy.\n\n"
                "Close it. In Terminal, run:\n"
                "xattr -dr com.apple.quarantine <the unzipped folder>\n\n"
                "Then open the program again. See README.txt.")
    window = MainWindow()
    window.show()
    sys.exit(app.exec())


if __name__ == "__main__":
    main()
