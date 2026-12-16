#!/usr/bin/env python3
"""Download all firmware files and internal config HEX files from the OTA server into the store.

Usage:
  SNATCHPARK_FLASHER_KEY=spf_... python3 tools/download_firmware.py [FOLDER]
  FOLDER default: the encrypted firmware store of this PC (firmware_store.py), as the Flasher.
  Files are saved encrypted (<name>.spf) in any FOLDER.
  SNATCHPARK_FIRMWARE_URL changes the server (default https://fware.snatchpark.com/mbfirmware).

Same rules as the "Download Firmwares" button: the server file name is kept, a
file with the same name is overwritten, other files stay.
"""
import os
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import firmware_download as fwdl  # noqa: E402
import firmware_store as store  # noqa: E402


def main():
    key = os.environ.get("SNATCHPARK_FLASHER_KEY", "").strip()
    if not key:
        print("Set SNATCHPARK_FLASHER_KEY=spf_... first.")
        return 2
    folder = Path(sys.argv[1]) if len(sys.argv) > 1 else store.store_dir()
    print(f"Download from {fwdl.BASE_URL} to {folder}")
    try:
        got, same, failed = fwdl.download_all(key, folder)
        print(f"Firmwares: {got} new or changed, {same} same, {failed} failed.")
        cgot, csame, cfailed = fwdl.download_configs(key, folder / fwdl.CONFIG_DIR)
        print(f"Internal configs: {cgot} new or changed, {csame} same, {cfailed} failed.")
    except fwdl.DownloadError as e:
        print(f"FAIL  {e}")
        return 1
    return 1 if failed or cfailed else 0


if __name__ == "__main__":
    sys.exit(main())
