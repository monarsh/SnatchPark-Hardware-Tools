#!/usr/bin/env python3
import sys
import csv
import os
from pathlib import Path

from PySide6.QtWidgets import (
    QApplication, QMainWindow, QWidget, QVBoxLayout, QHBoxLayout,
    QPushButton, QTableWidget, QTableWidgetItem, QFileDialog,
    QMessageBox, QStatusBar, QLabel, QHeaderView, QAbstractItemView,
    QSplitter, QGroupBox, QFormLayout, QLineEdit,
    QTextEdit, QStyleFactory, QComboBox, QStyledItemDelegate
)
from PySide6.QtCore import Qt
from PySide6.QtGui import QAction, QKeySequence, QIcon, QRegularExpressionValidator, QIntValidator

CSV_HEADERS = [
    "Pole ID", "UDP Port Type", "Language", "System",
    "Controller Location", "Controller Image Location",
    "DHCP Enabled", "IP Address", "Subnet Mask", "Default Gateway",
    "Primary DNS", "Begate Domain", "Controller Domain",
    "Controller Image Domain", "Firmware Domain", "Gated Log Domain",
    "Begate TCP Port", "Controller TCP Port",
    "Controller Image TCP Port", "Firmware TCP Port", "Gated Log TCP Port"
]

# Key order is the same as the v5.0 shell script output.
CONFIG_KEYS = [
    ("Language", "LANGUAGE"),
    ("System", "SYSTEM"),
    ("Pole ID", "ID"),
    ("UDP Port Type", "UDP_PORT_TYPE"),
    ("DHCP Enabled", "DHCP_ENABLED"),
    ("IP Address", "IP_ADDRESS"),
    ("Subnet Mask", "SUBNET_MASK"),
    ("Default Gateway", "DEFAULT_GATEWAY"),
    ("Primary DNS", "PRIMARY_DNS"),
    ("Begate TCP Port", "BEGATE_TCP_PORT"),
    ("Controller TCP Port", "CONTROLLER_TCP_PORT"),
    ("Controller Image TCP Port", "CONTROLLER_IMAGE_TCP_PORT"),
    ("Firmware TCP Port", "FIRMWARE_TCP_PORT"),
    ("Gated Log TCP Port", "GATED_LOG_TCP_PORT"),
    ("Begate Domain", "BEGATE_DOMAIN"),
    ("Controller Location", "CONTROLLER_LOCATION"),
    ("Controller Domain", "CONTROLLER_DOMAIN"),
    ("Controller Image Location", "CONTROLLER_IMAGE_LOCATION"),
    ("Controller Image Domain", "CONTROLLER_IMAGE_DOMAIN"),
    ("Firmware Domain", "FIRMWARE_DOMAIN"),
    ("Gated Log Domain", "GATED_LOG_DOMAIN"),
]

DEFAULTS = {
    "Pole ID": "",
    "UDP Port Type": "A",
    "Language": "en",
    "System": "anpr",
    "Controller Location": "local",
    "Controller Image Location": "none",
    "DHCP Enabled": "1",
    "IP Address": "0.0.0.0",
    "Subnet Mask": "0.0.0.0",
    "Default Gateway": "0.0.0.0",
    "Primary DNS": "0.0.0.0",
    "Begate Domain": "begate.snatchpark.com",
    "Controller Domain": "lprcontroller.snatchpark.com",
    "Controller Image Domain": "lprconimage.snatchpark.com",
    "Firmware Domain": "fware.snatchpark.com",
    "Gated Log Domain": "fware.snatchpark.com",
    "Begate TCP Port": "5000",
    "Controller TCP Port": "7000",
    "Controller Image TCP Port": "3123",
    "Firmware TCP Port": "5220",
    "Gated Log TCP Port": "5230",
}

# Old (v4.0) CSV column names -> current names.
HEADER_ALIASES = {
    "Master Domain": "Begate Domain",
    "Master TCP Port": "Begate TCP Port",
}


def col(header):
    return CSV_HEADERS.index(header)


def build_config_lines(data):
    lines = []
    for header, key in CONFIG_KEYS:
        val = data.get(header, "").strip()
        if key == "UDP_PORT_TYPE":
            val = val.lower()
        lines.append(f"{key}={val}")
    return lines


class ComboBoxDelegate(QStyledItemDelegate):
    def __init__(self, parent=None, items=None):
        super().__init__(parent)
        self._items = items or []

    def createEditor(self, parent, option, index):
        editor = QComboBox(parent)
        editor.addItems(self._items)
        return editor

    def setEditorData(self, editor, index):
        idx = editor.findText(index.data(Qt.DisplayRole))
        if idx >= 0:
            editor.setCurrentIndex(idx)

    def setModelData(self, editor, model, index):
        model.setData(index, editor.currentText())


class IPAddressDelegate(QStyledItemDelegate):
    def createEditor(self, parent, option, index):
        editor = QLineEdit(parent)
        editor.setValidator(QRegularExpressionValidator(r"\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}"))
        return editor

    def setEditorData(self, editor, index):
        editor.setText(index.data(Qt.DisplayRole))

    def setModelData(self, editor, model, index):
        model.setData(index, editor.text())


class PortDelegate(QStyledItemDelegate):
    def createEditor(self, parent, option, index):
        editor = QLineEdit(parent)
        editor.setValidator(QIntValidator(0, 65535))
        return editor

    def setEditorData(self, editor, index):
        editor.setText(index.data(Qt.DisplayRole))

    def setModelData(self, editor, model, index):
        model.setData(index, editor.text())


class PoleIDDelegate(QStyledItemDelegate):
    def createEditor(self, parent, option, index):
        editor = QLineEdit(parent)
        editor.setValidator(QIntValidator(0, 1000000))
        return editor

    def setEditorData(self, editor, index):
        editor.setText(index.data(Qt.DisplayRole))

    def setModelData(self, editor, model, index):
        model.setData(index, editor.text())


class ConfigGeneratorGUI(QMainWindow):
    def __init__(self):
        super().__init__()
        self.setWindowTitle("SnatchPark SD Card Config Generator")
        self.resize(1400, 800)

        self.resource_dir = Path(getattr(sys, '_MEIPASS', Path(__file__).parent))
        self.current_file = None
        self.output_dir = str(Path.cwd() / "Config_Files")
        icon_path = self.resource_dir / "icon.ico"
        if not icon_path.exists():
            icon_path = self.resource_dir / "icon.png"
        self.setWindowIcon(QIcon(str(icon_path)))

        self._setup_menu()
        self._setup_ui()
        self._setup_statusbar()
        self._apply_styles()
        self._load_default_data()

    def _setup_menu(self):
        menubar = self.menuBar()
        file_menu = menubar.addMenu("File")

        load_action = QAction("Load CSV...", self)
        load_action.setShortcut(QKeySequence.Open)
        load_action.triggered.connect(self._load_csv)
        file_menu.addAction(load_action)

        save_action = QAction("Save CSV...", self)
        save_action.setShortcut(QKeySequence.Save)
        save_action.triggered.connect(self._save_csv)
        file_menu.addAction(save_action)

        file_menu.addSeparator()

        exit_action = QAction("Exit", self)
        exit_action.setShortcut(QKeySequence.Quit)
        exit_action.triggered.connect(self.close)
        file_menu.addAction(exit_action)

        gen_menu = menubar.addMenu("Generate")
        gen_action = QAction("Generate Config Files", self)
        gen_action.setShortcut(QKeySequence("Ctrl+G"))
        gen_action.triggered.connect(self._generate_configs)
        gen_menu.addAction(gen_action)

    def _setup_ui(self):
        central = QWidget()
        self.setCentralWidget(central)
        main_layout = QVBoxLayout(central)

        splitter = QSplitter(Qt.Horizontal)

        left_panel = QWidget()
        left_layout = QVBoxLayout(left_panel)
        left_layout.setContentsMargins(0, 0, 0, 0)

        table_label = QLabel("Pole Configurations:")
        left_layout.addWidget(table_label)

        self.table = QTableWidget()
        self.table.setColumnCount(len(CSV_HEADERS))
        self.table.setHorizontalHeaderLabels(CSV_HEADERS)
        self.table.horizontalHeader().setStretchLastSection(True)
        self.table.horizontalHeader().setSectionResizeMode(QHeaderView.Interactive)
        self.table.setSelectionBehavior(QAbstractItemView.SelectRows)
        self.table.setSelectionMode(QAbstractItemView.ExtendedSelection)
        self.table.setAlternatingRowColors(True)
        font = self.table.font()
        font.setPointSize(10)
        self.table.setFont(font)
        self.table.verticalHeader().setDefaultSectionSize(22)
        left_layout.addWidget(self.table)

        t = self.table
        t.setItemDelegateForColumn(col("Pole ID"), PoleIDDelegate(t))
        t.setItemDelegateForColumn(col("UDP Port Type"), ComboBoxDelegate(t, ["A", "B", "C", "D"]))
        t.setItemDelegateForColumn(col("Language"), ComboBoxDelegate(t, ["en", "my"]))
        t.setItemDelegateForColumn(col("System"), ComboBoxDelegate(t, ["anpr", "gated"]))
        t.setItemDelegateForColumn(col("Controller Location"), ComboBoxDelegate(t, ["cloud", "local", "none"]))
        t.setItemDelegateForColumn(col("Controller Image Location"), ComboBoxDelegate(t, ["cloud", "local", "none"]))
        t.setItemDelegateForColumn(col("DHCP Enabled"), ComboBoxDelegate(t, ["0", "1"]))
        ip_delegate = IPAddressDelegate(t)
        for h in ["IP Address", "Subnet Mask", "Default Gateway", "Primary DNS"]:
            t.setItemDelegateForColumn(col(h), ip_delegate)
        port_delegate = PortDelegate(t)
        for h in CSV_HEADERS:
            if h.endswith("TCP Port"):
                t.setItemDelegateForColumn(col(h), port_delegate)

        btn_row = QHBoxLayout()
        add_btn = QPushButton("+ Add Row")
        add_btn.clicked.connect(self._add_row)
        delete_btn = QPushButton("- Delete Selected")
        delete_btn.clicked.connect(self._delete_rows)
        clear_btn = QPushButton("Clear All")
        clear_btn.clicked.connect(self._clear_all)
        btn_row.addWidget(add_btn)
        btn_row.addWidget(delete_btn)
        btn_row.addWidget(clear_btn)
        btn_row.addStretch()
        left_layout.addLayout(btn_row)

        splitter.addWidget(left_panel)

        right_panel = QWidget()
        right_layout = QVBoxLayout(right_panel)
        right_layout.setContentsMargins(0, 0, 0, 0)

        settings_group = QGroupBox("Output Settings")
        settings_layout = QFormLayout(settings_group)

        self.output_path_edit = QLineEdit(self.output_dir)
        self.output_path_edit.setReadOnly(True)
        browse_btn = QPushButton("Browse...")
        browse_btn.clicked.connect(self._browse_output)

        path_row = QHBoxLayout()
        path_row.addWidget(self.output_path_edit)
        path_row.addWidget(browse_btn)
        settings_layout.addRow("Output Directory:", path_row)

        right_layout.addWidget(settings_group)

        preview_group = QGroupBox("Preview (selected row)")
        preview_layout = QVBoxLayout(preview_group)
        self.preview_text = QTextEdit()
        self.preview_text.setReadOnly(True)
        self.preview_text.setMinimumHeight(500)
        preview_layout.addWidget(self.preview_text)
        right_layout.addWidget(preview_group)

        right_layout.addStretch()

        gen_btn = QPushButton("Generate Config Files")
        gen_btn.setMinimumHeight(40)
        gen_btn.clicked.connect(self._generate_configs)
        right_layout.addWidget(gen_btn)

        splitter.addWidget(right_panel)
        splitter.setSizes([900, 500])

        main_layout.addWidget(splitter)

        self.table.itemSelectionChanged.connect(self._update_preview)
        self.table.cellChanged.connect(self._update_preview)

    def _setup_statusbar(self):
        self.status = QStatusBar()
        self.setStatusBar(self.status)
        self.status_label = QLabel("Ready")
        self.status.addPermanentWidget(self.status_label)
        self.status.showMessage("Ready")

    def _apply_styles(self):
        self.setStyleSheet("""
            QMainWindow { background: #f0f0f0; }
            QGroupBox { font-weight: bold; border: 1px solid #ccc; border-radius: 4px; margin-top: 8px; padding-top: 16px; }
            QGroupBox::title { subcontrol-origin: margin; left: 10px; padding: 0 4px; }
            QPushButton { padding: 6px 16px; }
            QTableWidget { gridline-color: #d0d0d0; }
            QHeaderView::section { background: #e0e0e0; padding: 4px; border: 1px solid #ccc; }
        """)

    def _load_default_data(self):
        csv_path = Path.cwd() / "list.csv"
        if not csv_path.exists():
            csv_path = self.resource_dir / "list.csv"
        if csv_path.exists():
            self._load_csv_file(str(csv_path))
        else:
            self.table.setRowCount(0)

    def _load_csv(self):
        path, _ = QFileDialog.getOpenFileName(
            self, "Open CSV", "", "CSV Files (*.csv);;All Files (*)"
        )
        if path:
            self._load_csv_file(path)

    def _load_csv_file(self, path):
        self.table.blockSignals(True)
        try:
            with open(path, "r", newline="") as f:
                lines = [l for l in f.read().splitlines() if l.strip()]
            rows = list(csv.reader(lines))

            # Map file columns to table columns by header name.
            # The header can start with "#" (shell script CSV format).
            # With no header, use the GUI column order.
            mapping = list(range(len(CSV_HEADERS)))
            unknown = []
            data_rows = []
            for row in rows:
                first = row[0].strip().lstrip("#").strip() if row else ""
                if first == "Pole ID":
                    mapping = []
                    for name in row:
                        name = name.strip().lstrip("#").strip()
                        name = HEADER_ALIASES.get(name, name)
                        if name in CSV_HEADERS:
                            mapping.append(col(name))
                        else:
                            mapping.append(None)
                            if name:
                                unknown.append(name)
                    continue
                if not row or row[0].strip().startswith("#"):
                    continue
                if all(c.strip() == "" for c in row):
                    continue
                data_rows.append(row)

            self.table.setRowCount(0)
            row_idx = 0
            for row in data_rows:
                values = dict(DEFAULTS)
                for i, val in enumerate(row):
                    if i < len(mapping) and mapping[i] is not None:
                        values[CSV_HEADERS[mapping[i]]] = val.strip()
                self.table.insertRow(row_idx)
                for c, header in enumerate(CSV_HEADERS):
                    self.table.setItem(row_idx, c, QTableWidgetItem(values[header]))
                row_idx += 1

            self.current_file = path
            msg = f"Loaded: {path} — {row_idx} rows"
            if unknown:
                msg += f" (ignored columns: {', '.join(unknown)})"
            self.status.showMessage(msg)
            self.status_label.setText(f"{row_idx} poles")
        except Exception as e:
            QMessageBox.warning(self, "Load Error", str(e))
        finally:
            self.table.blockSignals(False)
            self._update_preview()

    def _save_csv(self):
        path, _ = QFileDialog.getSaveFileName(
            self, "Save CSV", "", "CSV Files (*.csv);;All Files (*)"
        )
        if not path:
            return
        try:
            with open(path, "w", newline="") as f:
                writer = csv.writer(f)
                writer.writerow(CSV_HEADERS)
                for row_idx in range(self.table.rowCount()):
                    row_data = []
                    for col in range(len(CSV_HEADERS)):
                        item = self.table.item(row_idx, col)
                        row_data.append(item.text() if item else "")
                    writer.writerow(row_data)
            self.current_file = path
            self.status.showMessage(f"Saved: {path}")
        except Exception as e:
            QMessageBox.warning(self, "Save Error", str(e))

    def _add_row(self):
        self.table.blockSignals(True)
        row_idx = self.table.rowCount()
        self.table.insertRow(row_idx)
        for c, header in enumerate(CSV_HEADERS):
            self.table.setItem(row_idx, c, QTableWidgetItem(DEFAULTS[header]))
        self.table.blockSignals(False)
        self.status.showMessage(f"Added row {row_idx + 1}")
        self._update_preview()

    def _delete_rows(self):
        rows = set()
        for idx in self.table.selectedIndexes():
            rows.add(idx.row())
        if not rows:
            self.status.showMessage("No rows selected")
            return
        self.table.blockSignals(True)
        for row in sorted(rows, reverse=True):
            self.table.removeRow(row)
        self.table.blockSignals(False)
        self.status.showMessage(f"Deleted {len(rows)} row(s)")
        self.status_label.setText(f"{self.table.rowCount()} poles")
        self._update_preview()

    def _clear_all(self):
        if self.table.rowCount() == 0:
            return
        reply = QMessageBox.question(
            self, "Clear All", "Remove all rows?",
            QMessageBox.Yes | QMessageBox.No
        )
        if reply == QMessageBox.Yes:
            self.table.blockSignals(True)
            self.table.setRowCount(0)
            self.table.blockSignals(False)
            self.status.showMessage("Cleared all rows")
            self.status_label.setText("0 poles")
            self._update_preview()

    def _browse_output(self):
        path = QFileDialog.getExistingDirectory(
            self, "Select Output Directory", self.output_dir
        )
        if path:
            self.output_dir = path
            self.output_path_edit.setText(path)

    def _get_row_data(self, row_idx):
        data = {}
        for col in range(len(CSV_HEADERS)):
            item = self.table.item(row_idx, col)
            data[CSV_HEADERS[col]] = item.text() if item else ""
        return data

    def _update_preview(self):
        rows = self.table.selectedIndexes()
        if not rows or self.table.rowCount() == 0:
            self.preview_text.clear()
            return
        data = self._get_row_data(rows[0].row())
        self.preview_text.setText("\n".join(build_config_lines(data)))

    def _generate_configs(self):
        if self.table.rowCount() == 0:
            QMessageBox.information(self, "No Data", "Add at least one pole first.")
            return

        csv_path = Path.cwd() / "list.csv"
        reply = QMessageBox.question(
            self, "Save Table",
            f"Save the table to:\n{csv_path}\n\nThis overwrites the file.",
            QMessageBox.Yes | QMessageBox.No | QMessageBox.Cancel,
            QMessageBox.No
        )
        if reply == QMessageBox.Cancel:
            return
        if reply == QMessageBox.Yes:
            try:
                with open(csv_path, "w", newline="") as f:
                    writer = csv.writer(f)
                    writer.writerow(CSV_HEADERS)
                    for row_idx in range(self.table.rowCount()):
                        data = self._get_row_data(row_idx)
                        writer.writerow([data[h] for h in CSV_HEADERS])
            except Exception as e:
                QMessageBox.warning(self, "Save Error", str(e))
                return

        out_dir = Path(self.output_dir)
        try:
            out_dir.mkdir(parents=True, exist_ok=True)
        except Exception as e:
            QMessageBox.warning(self, "Directory Error", str(e))
            return

        generated = 0
        for row_idx in range(self.table.rowCount()):
            data = self._get_row_data(row_idx)
            pole_id = data.get("Pole ID", "").strip()
            if not pole_id:
                continue

            lines = build_config_lines(data)

            config_path = out_dir / f"config-{pole_id}.txt"
            try:
                # CRLF line endings, the same as the shell script (unix2dos).
                with open(config_path, "w", newline="") as f:
                    f.write("\r\n".join(lines) + "\r\n")
                generated += 1
            except Exception as e:
                self.status.showMessage(f"Error writing {config_path}: {e}")

        self.status.showMessage(f"Generated {generated} config file(s) in {out_dir}")
        self.status_label.setText(f"{self.table.rowCount()} poles | {generated} generated")

        QMessageBox.information(
            self, "Complete",
            f"Generated {generated} config file(s) in:\n{out_dir}"
        )


def main():
    app = QApplication(sys.argv)
    app.setStyle(QStyleFactory.create("Fusion"))
    window = ConfigGeneratorGUI()
    window.show()
    sys.exit(app.exec())


if __name__ == "__main__":
    main()
