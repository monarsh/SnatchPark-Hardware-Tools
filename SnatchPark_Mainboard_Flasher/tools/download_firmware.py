#!/usr/bin/env python3
"""Download all firmware files from the SnatchPark OTA server into HexBinFiles.

Usage:
  SNATCHPARK_FLASHER_KEY=spf_... python3 tools/download_firmware.py [FOLDER]
  FOLDER default: HexBinFiles next to this tools folder.
  SNATCHPARK_FIRMWARE_URL changes the server (default https://fware.snatchpark.com/firmware).

Same rules as the "Download Firmware" button: the server file name is kept, a
file with the same name is overwritten, other files stay.
"""
import os
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import firmware_download as fwdl  # noqa: E402


def main():
    key = os.environ.get("SNATCHPARK_FLASHER_KEY", "").strip()
    if not key:
        print("Set SNATCHPARK_FLASHER_KEY=spf_... first.")
        return 2
    folder = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parent.parent / "HexBinFiles"
    print(f"Download from {fwdl.BASE_URL} to {folder}")
    try:
        got, same, failed = fwdl.download_all(key, folder)
    except fwdl.DownloadError as e:
        print(f"FAIL  {e}")
        return 1
    print(f"Done: {got} new or changed, {same} same, {failed} failed.")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
