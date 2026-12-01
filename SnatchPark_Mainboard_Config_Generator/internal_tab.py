"""Internal Config tab: wrap config-*.txt files in Intel HEX for the mainboard flash."""
import struct
import re
from pathlib import Path

from PySide6.QtWidgets import (
    QWidget, QVBoxLayout, QHBoxLayout,
    QLineEdit, QPushButton, QPlainTextEdit, QLabel,
    QFileDialog, QMessageBox,
    QTableWidget, QTableWidgetItem,
    QAbstractItemView, QHeaderView, QProgressBar
)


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


class InternalWidget(QWidget):
    def __init__(self, output_dir):
        # output_dir: function that returns the Config_Files folder.
        # The SD Card tab gives its Output Directory, so both tabs use one folder.
        super().__init__()
        self.output_dir = output_dir
        self.entries = []

        layout = QVBoxLayout(self)

        btn_row = QHBoxLayout()
        self.add_files_btn = QPushButton("Add Files...")
        self.add_folder_btn = QPushButton("Add Folder...")
        self.remove_btn = QPushButton("Remove Selected")
        self.clear_btn = QPushButton("Clear All")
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

        self.generate_btn = QPushButton("Generate Config Files")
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

        self.preload()

    def preload(self):
        # At start and when the tab is shown: load config-*.txt from the output folder.
        # New files are added, known files are read again, deleted files are removed.
        before = len(self.entries)
        self.entries = [e for e in self.entries if e["path"].exists()]
        removed = before - len(self.entries)
        folder = Path(self.output_dir())
        files = sorted(folder.glob("config-*.txt")) if folder.is_dir() else []
        added = self.add_paths(files)
        if added or removed:
            self.log.appendPlainText(f"{folder}: {added} file(s) added, {removed} removed.")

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
        # Add files to the list. A file that is already in the list is read again,
        # so the list always has the current file content. Returns the number added.
        known = {e["path"]: e for e in self.entries}
        added = 0
        for p in paths:
            p = Path(p).resolve()
            try:
                text = p.read_text()
            except Exception as e:
                self.log.appendPlainText(f"SKIP  {p.name}: {e}")
                continue
            m = re.search(r'^ID=(.+)$', text, re.MULTILINE)
            gate_id = m.group(1).strip() if m else "0000"
            if p in known:
                e = known[p]
                if e["text"] != text:
                    e.update(text=text, gate_id=gate_id, status="Ready", output="")
                continue
            e = {"path": p, "text": text, "gate_id": gate_id, "status": "Ready", "output": ""}
            self.entries.append(e)
            known[p] = e
            added += 1
        self.refresh_table()
        return added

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

        output_dir = Path(self.output_dir())
        output_dir.mkdir(parents=True, exist_ok=True)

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
