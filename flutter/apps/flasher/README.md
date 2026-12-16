# SnatchPark Mainboard Flasher (Flutter)

- Android (production since phase 7): the Flasher flashes over the ST-LINK/V2 with a USB OTG cable
  (`UsbProgrammer`, ST-LINK protocol in Dart, `snatchpark_core/lib/src/flasher/stlink.dart`).
  Tested on the 4 Inch (F407) and 10 Inch (F42x) boards: 20 of 20 full flashes, cable out and power
  off recovery (phase 6d).
- Desktop (Linux, Windows, macOS; test build): `CliProgrammer` (STM32_Programmer_CLI). Same flow as
  the PySide6 Flasher, which stays the working desktop tool until a real board flash passes.
See `PLAN_Flutter.md` in the repo root and `SnatchPark_Mainboard_Flasher/handover.md`.
