#!/usr/bin/env python3
"""Test vector for the encrypted firmware store: Python (firmware_store.py) = Dart (firmware_store.dart).

Needs the "cryptography" package. Writes tests/fixtures/store_vector.json:
fixed secret, machine ID, name, data and nonce -> key and the .spf bytes.
"""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "SnatchPark_Mainboard_Flasher"))
import firmware_store as store  # noqa: E402

cases = []
for secret, mid, name, data in [
    ("dev", "", "firmware_index.json", b'{"a": 1}'),
    ("0123456789abcdef0123456789abcdef", "4c4c4544-0042-3510-8051-b4c04f503232",
     "V7.1.2_Application_STM32F407ZGT_4InchLCD.hex", b":00000001FF\n" * 3),
    ("s3cret", "deadbeefdeadbeefdeadbeefdeadbeef", "InternalConfig-2016.hex", bytes(range(256))),
]:
    key = store.make_key(secret, mid)
    nonce = bytes((7 * i + len(name)) & 0xFF for i in range(12))
    cases.append({"secret": secret, "machine_id": mid, "name": name, "data": data.hex(),
                  "nonce": nonce.hex(), "key": key.hex(), "blob": store.encrypt(name, data, key, nonce).hex()})
out = ROOT / "tests" / "fixtures" / "store_vector.json"
out.write_text(json.dumps(cases, indent=1) + "\n")
print(f"{out}: {len(cases)} cases")
