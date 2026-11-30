#!/usr/bin/env python3
"""SnatchPark Mainboard Config Generator (Gated / LPR pole).

One window with three tabs:
  - SD Card:          pole table -> config-<PoleID>.txt files (CRLF).
  - Internal (Single): one config-*.txt -> Intel HEX at 0x08004000.
  - Internal (Bulk):   many config-*.txt -> Intel HEX files.
"""
import sys
from pathlib import Path

from PySide6.QtWidgets import (
    QApplication, QMainWindow, QTabWidget, QStatusBar, QLabel, QStyleFactory
)
from PySide6.QtGui import QAction, QKeySequence, QIcon

from sdcard_tab import SDCardTab
from internal_tab import SingleWidget, BulkWidget

APP_TITLE = "SnatchPark Mainboard Config Generator"


class MainWindow(QMainWindow):
    def __init__(self):
        super().__init__()
        self.setWindowTitle(APP_TITLE)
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
        self.single = SingleWidget(self.status)
        self.bulk = BulkWidget()

        self.tabs = QTabWidget()
        self.tabs.addTab(self.sdcard, "SD Card Config")
        self.tabs.addTab(self.single, "Internal Config (Single)")
        self.tabs.addTab(self.bulk, "Internal Config (Bulk)")
        self.setCentralWidget(self.tabs)

        # Files from the SD Card tab go to the Bulk list, ready for HEX output.
        self.sdcard.configs_generated.connect(self.bulk.add_paths)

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

        gen_menu = menubar.addMenu("Generate")
        gen_action = QAction("Generate SD Card Config Files", self)
        gen_action.setShortcut(QKeySequence("Ctrl+G"))
        gen_action.triggered.connect(self._sdcard_action(self.sdcard.generate_configs))
        gen_menu.addAction(gen_action)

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


def main():
    app = QApplication(sys.argv)
    app.setStyle(QStyleFactory.create("Fusion"))
    window = MainWindow()
    window.show()
    sys.exit(app.exec())


if __name__ == "__main__":
    main()
