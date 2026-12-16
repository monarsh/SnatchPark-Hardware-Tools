# SnatchPark Mainboard Flasher (Flutter)

- Android (production since phase 7): the Flasher flashes over the ST-LINK/V2 with a USB OTG cable
  (`UsbProgrammer`, ST-LINK protocol in Dart, `snatchpark_core/lib/src/flasher/stlink.dart`).
  Tested on the 4 Inch (F407) and 10 Inch (F42x) boards: 20 of 20 full flashes, cable out and power
  off recovery (phase 6d).
- Desktop (Linux, Windows, macOS): `CliProgrammer` (STM32_Programmer_CLI). Real board tests passed
  2026-12-16 (7 of 7). The PySide6 Flasher GUI was removed in v1.1.0-rc20.
- `README.txt`: the user guide in the desktop packages.
See `PLAN_Flutter.md` in the repo root and `SnatchPark_Mainboard_Flasher/handover.md`.
