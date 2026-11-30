import struct
import os
import re
import sys
from pathlib import Path

from PySide6.QtWidgets import (
    QApplication, QMainWindow, QWidget, QVBoxLayout, QHBoxLayout,
    QLineEdit, QPushButton, QPlainTextEdit, QLabel, QGroupBox,
    QFormLayout, QStatusBar, QTextEdit, QFileDialog, QMessageBox,
    QGridLayout, QTabWidget, QTableWidget, QTableWidgetItem,
    QAbstractItemView, QHeaderView, QProgressBar
)
from PySide6.QtCore import Qt
from PySide6.QtGui import QFont, QIcon


CONFIG_DIR_NAME = "Config_Files"


def crc16_modbus(data: bytes) -> int:
    crc = 0xFFFF
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = (crc >> 1) ^ 0xA001 if crc & 0x0001 else crc >> 1
    return crc


def intel_hex_checksum(data: bytes) -> int:
    s = sum(data) & 0xFF
    return (0x100 - s) & 0xFF


def build_intel_hex(payload: bytes, base_address: int) -> str:
    crc_val = crc16_modbus(payload)
    length = len(payload)
    header = struct.pack('<HH', crc_val, length)
    full_data = header + payload

    lines = []

    CHUNK_SIZE = 32
    current_upper = None
    offset = 0
    while offset < len(full_data):
        abs_addr = base_address + offset
        upper_addr = (abs_addr >> 16) & 0xFFFF
        if upper_addr != current_upper:
            eal_record = struct.pack('>BHB', 0x02, 0x0000, 0x04) + struct.pack('>H', upper_addr)
            cs = intel_hex_checksum(eal_record)
            lines.append(':' + eal_record.hex().upper() + f'{cs:02X}')
            current_upper = upper_addr

        lower_addr = abs_addr & 0xFFFF
        chunk_len = min(CHUNK_SIZE, len(full_data) - offset, 0x10000 - lower_addr)
        chunk = full_data[offset:offset + chunk_len]
        record_data = struct.pack('>BHB', len(chunk), lower_addr, 0x00) + chunk
        cs = intel_hex_checksum(record_data)
        lines.append(':' + record_data.hex().upper() + f'{cs:02X}')
        offset += chunk_len

    lines.append(':00000001FF')
    return '\n'.join(lines) + '\n'


class BulkWidget(QWidget):
    def __init__(self):
        super().__init__()
        self.entries = []

        layout = QVBoxLayout(self)

        btn_row = QHBoxLayout()
        self.add_files_btn = QPushButton("Add Files...")
        self.add_folder_btn = QPushButton("Add Folder...")
        self.remove_btn = QPushButton("Remove Selected")
        self.clear_btn = QPushButton("Clear")
        for btn in (self.add_files_btn, self.add_folder_btn, self.remove_btn, self.clear_btn):
            btn_row.addWidget(btn)
        btn_row.addStretch()
        layout.addLayout(btn_row)

        self.table = QTableWidget(0, 4)
        self.table.setHorizontalHeaderLabels(["File", "Gate ID", "Status", "Output"])
        self.table.setSelectionBehavior(QAbstractItemView.SelectRows)
        self.table.setEditTriggers(QAbstractItemView.NoEditTriggers)
        self.table.horizontalHeader().setSectionResizeMode(QHeaderView.Stretch)
        layout.addWidget(self.table)

        addr_row = QHBoxLayout()
        self.addr_edit = QLineEdit("0x08004000")
        self.addr_edit.setFixedWidth(160)
        addr_row.addWidget(QLabel("Base Address:"))
        addr_row.addWidget(self.addr_edit)
        addr_row.addStretch()
        layout.addLayout(addr_row)

        self.generate_btn = QPushButton("Generate All")
        self.generate_btn.setFixedHeight(40)
        layout.addWidget(self.generate_btn)

        self.progress = QProgressBar()
        self.progress.setValue(0)
        layout.addWidget(self.progress)

        self.log = QPlainTextEdit()
        self.log.setReadOnly(True)
        self.log.setMaximumHeight(130)
        layout.addWidget(QLabel("Log:"))
        layout.addWidget(self.log)

        self.add_files_btn.clicked.connect(self.add_files)
        self.add_folder_btn.clicked.connect(self.add_folder)
        self.remove_btn.clicked.connect(self.remove_selected)
        self.clear_btn.clicked.connect(self.clear_all)
        self.generate_btn.clicked.connect(self.generate_all)

    def add_files(self):
        paths, _ = QFileDialog.getOpenFileNames(
            self, "Select Config Files", "", "Text Files (*.txt);;All Files (*)"
        )
        self.add_paths([Path(p) for p in paths])

    def add_folder(self):
        folder = QFileDialog.getExistingDirectory(self, "Select Config Folder")
        if folder:
            self.add_paths(sorted(Path(folder).glob("*.txt")))

    def add_paths(self, paths):
        known = {e["path"] for e in self.entries}
        for p in paths:
            if p in known:
                continue
            try:
                text = p.read_text()
            except Exception as e:
                self.log.appendPlainText(f"SKIP  {p.name}: {e}")
                continue
            m = re.search(r'^ID=(.+)$', text, re.MULTILINE)
            gate_id = m.group(1).strip() if m else "0000"
            self.entries.append({"path": p, "text": text, "gate_id": gate_id, "status": "Ready", "output": ""})
        self.refresh_table()

    def remove_selected(self):
        rows = sorted({i.row() for i in self.table.selectedIndexes()}, reverse=True)
        for r in rows:
            del self.entries[r]
        self.refresh_table()

    def clear_all(self):
        self.entries.clear()
        self.progress.setValue(0)
        self.refresh_table()

    def refresh_table(self):
        counts = {}
        for e in self.entries:
            counts[e["gate_id"]] = counts.get(e["gate_id"], 0) + 1

        self.table.setRowCount(len(self.entries))
        for row, e in enumerate(self.entries):
            status = e["status"]
            if status == "Ready" and counts[e["gate_id"]] > 1:
                status = "⚠ Duplicate ID"
            self.table.setItem(row, 0, QTableWidgetItem(e["path"].name))
            self.table.setItem(row, 1, QTableWidgetItem(e["gate_id"]))
            self.table.setItem(row, 2, QTableWidgetItem(status))
            self.table.setItem(row, 3, QTableWidgetItem(e["output"]))

    def generate_all(self):
        if not self.entries:
            QMessageBox.warning(self, "Warning", "No config files added.")
            return

        addr_text = self.addr_edit.text().strip()
        try:
            base_addr = int(addr_text, 16)
        except ValueError:
            QMessageBox.critical(self, "Error", "Invalid base address. Use hex format like 0x08004000.")
            return

        base_dir = Path(sys.executable).parent if getattr(sys, 'frozen', False) else Path(__file__).parent
        output_dir = base_dir / CONFIG_DIR_NAME
        output_dir.mkdir(exist_ok=True)

        self.log.clear()
        self.progress.setMaximum(len(self.entries))
        ok = fail = 0
        for i, e in enumerate(self.entries):
            try:
                raw = e["text"] if e["text"].endswith('\n') else e["text"] + '\n'
                payload = raw.encode('ascii')
                if base_addr < 0 or base_addr + len(payload) + 4 > 0x100000000:
                    raise ValueError("base address out of range")
                hex_content = build_intel_hex(payload, base_addr)
                safe_id = re.sub(r'[^A-Za-z0-9_.-]', '_', e["gate_id"]) or "0000"
                out_path = output_dir / f"InternalConfig-{safe_id}.hex"
                with open(out_path, 'w') as f:
                    f.write(hex_content)
                e["status"] = "✅ Done"
                e["output"] = out_path.name
                self.log.appendPlainText(f"OK    {e['path'].name} -> {out_path.name}")
                ok += 1
            except Exception as ex:
                e["status"] = "❌ Failed"
                e["output"] = ""
                self.log.appendPlainText(f"FAIL  {e['path'].name}: {ex}")
                fail += 1
            self.progress.setValue(i + 1)
            self.refresh_table()

        self.log.appendPlainText(f"Finished: {ok} succeeded, {fail} failed.")


class MainWindow(QMainWindow):
    def __init__(self):
        super().__init__()
        self.setWindowTitle("SnatchPark Mainboard Internal Config Generator")
        self.setMinimumSize(800, 600)

        base = Path(sys._MEIPASS) if getattr(sys, 'frozen', False) else Path(__file__).parent
        icon_path = base / "icon.png"
        if icon_path.exists():
            self.setWindowIcon(QIcon(str(icon_path)))

        tabs = QTabWidget()
        self.setCentralWidget(tabs)

        central = QWidget()
        tabs.addTab(central, "Single")
        tabs.addTab(BulkWidget(), "Bulk")
        layout = QVBoxLayout(central)
        layout.setSpacing(10)

        # --- Config File row ---
        file_row = QHBoxLayout()
        self.file_path_edit = QLineEdit()
        self.file_path_edit.setPlaceholderText("Select config-xxxxxxx.txt file...")
        self.file_path_edit.setReadOnly(True)
        self.browse_btn = QPushButton("Browse")
        self.browse_btn.clicked.connect(self.browse_file)
        file_row.addWidget(QLabel("Config File:"))
        file_row.addWidget(self.file_path_edit)
        file_row.addWidget(self.browse_btn)
        layout.addLayout(file_row)

        # --- Config Preview ---
        self.preview = QPlainTextEdit()
        self.preview.setReadOnly(True)
        self.preview.setFont(QFont("Courier New", 10))

        layout.addWidget(QLabel("Config Preview:"))
        layout.addWidget(self.preview)

        # --- Base Address ---
        addr_row = QHBoxLayout()
        self.addr_edit = QLineEdit("0x08004000")
        self.addr_edit.setFixedWidth(160)
        addr_row.addWidget(QLabel("Base Address:"))
        addr_row.addWidget(self.addr_edit)
        addr_row.addStretch()
        layout.addLayout(addr_row)

        # --- Generate button ---
        self.generate_btn = QPushButton("Generate")
        self.generate_btn.setFixedHeight(40)
        self.generate_btn.clicked.connect(self.generate)
        layout.addWidget(self.generate_btn)

        # --- Status display ---
        self.status_display = QTextEdit()
        self.status_display.setReadOnly(True)
        self.status_display.setFont(QFont("Courier New", 10))
        self.status_display.setMaximumHeight(130)
        layout.addWidget(QLabel("Status:"))
        layout.addWidget(self.status_display)

        self.status_bar = QStatusBar()
        self.setStatusBar(self.status_bar)
        self.status_bar.showMessage("Ready")

        self.current_config_text = ""

    def browse_file(self):
        path, _ = QFileDialog.getOpenFileName(
            self, "Select Config File", "", "Text Files (*.txt);;All Files (*)"
        )
        if not path:
            return
        self.file_path_edit.setText(path)
        try:
            with open(path, 'r') as f:
                text = f.read()
            self.current_config_text = text
            self.preview.setPlainText(text)
            self.status_bar.showMessage(f"Loaded: {path}")
        except Exception as e:
            QMessageBox.critical(self, "Error", f"Failed to read file:\n{e}")

    def generate(self):
        if not self.current_config_text:
            QMessageBox.warning(self, "Warning", "No config file loaded.")
            return

        raw = self.current_config_text
        if not raw.endswith('\n'):
            raw += '\n'
        try:
            payload = raw.encode('ascii')
        except UnicodeEncodeError as e:
            QMessageBox.critical(self, "Error", f"Config file contains non-ASCII characters:\n{e}")
            return

        addr_text = self.addr_edit.text().strip()
        try:
            base_addr = int(addr_text, 16)
        except ValueError:
            QMessageBox.critical(self, "Error", "Invalid base address. Use hex format like 0x08004000.")
            return
        if base_addr < 0 or base_addr + len(payload) + 4 > 0x100000000:
            QMessageBox.critical(self, "Error", "Base address is out of range for a 32-bit address space.")
            return

        gate_id = "0000"
        m = re.search(r'^ID=(.+)$', raw, re.MULTILINE)
        if m:
            gate_id = m.group(1).strip()
        safe_id = re.sub(r'[^A-Za-z0-9_.-]', '_', gate_id) or "0000"

        base_dir = Path(sys.executable).parent if getattr(sys, 'frozen', False) else Path(__file__).parent
        output_dir = base_dir / CONFIG_DIR_NAME
        output_dir.mkdir(exist_ok=True)
        output_path = output_dir / f"InternalConfig-{safe_id}.hex"

        hex_content = build_intel_hex(payload, base_addr)

        try:
            with open(output_path, 'w') as f:
                f.write(hex_content)
        except Exception as e:
            QMessageBox.critical(self, "Error", f"Failed to write output:\n{e}")
            return

        payload_len = len(payload)
        crc_val = crc16_modbus(payload)

        self.status_display.setPlainText(
            f"✅ Complete\n"
            f"  ├── Payload : 0x{payload_len:04X} ({payload_len} bytes)\n"
            f"  ├── CRC16   : 0x{crc_val:04X}\n"
            f"  └── Output  : {output_path}"
        )
        self.status_bar.showMessage(f"Generated: {output_path.name}")


def main():
    app = QApplication([])
    app.setStyle("Fusion")
    win = MainWindow()
    win.show()
    app.exec()


if __name__ == "__main__":
    main()
