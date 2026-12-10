# Releases — SnatchPark Hardware Tools

Versions follow semantic versioning. A tag with "-" (for example `v0.3.0-rc7`) is a pre-release.
CI copies the section of the tag into the GitHub release notes. A tag without a section fails the build.

## v0.3.0-rc8 (2026-12-10)
- Flasher (PySide6): new macOS builds, Apple Silicon and Intel. Each package has the STM32_Programmer_CLI
  for its CPU. The app is not signed by Apple (see "macOS first start" in README.txt). Not tested on a Mac yet.
- Flasher (Flutter, desktop): first release, as a test build, for Linux, Windows, macOS Apple Silicon
  and macOS Intel. Each package has the STM32_Programmer_CLI. Use the PySide6 Flasher for production.
- Flutter Flasher on macOS: `FirmwareFiles`, `STM32CubeProgrammer` and `Backups` are next to the .app.
- CI: all builds run on GitHub-hosted runners (the repo is public).

## v0.3.0-rc7 (2026-12-08)
- Config Generator (Flutter), Linux and Windows: the program file is now
  `SnatchPark_Mainboard_Config_Generator` (was `SnatchPark_Config_Generator`).
- Flutter Flasher desktop (test build only, not in this release): same flash flow as the PySide6
  Flasher, with STM32_Programmer_CLI. Program file `SnatchPark_Mainboard_Flasher`.
- Flasher (PySide6): a CLI error on a correct board now says "STM32_Programmer_CLI reported an error.
  See the log." (was "is not a SnatchPark mainboard MCU").
- CI: the Windows Flutter builds use a short drive path (Visual Studio 18 path limit).
- Replaces `v0.3.0-rc6`, which was not published (its Windows Flutter builds failed).

## v0.3.0-rc6 (2026-12-04) — not published
- Config Generator program file rename. The Windows Flutter builds failed, so the draft stayed.

## v0.3.0-rc5 (2026-12-03)
- Config Generator (Flutter):
  - Android app name: SnatchPark Mainboard Config Generator.
  - Android: select the save folder (for example Documents or Download).
  - The default `list.csv` is written to the folder at the first start. Load CSV still works.
  - Linux and Windows: `list.csv` and `Config_Files` are in the program folder.
  - Selected row: dark blue with white text.
- Flasher (PySide6):
  - `HexBinFiles` is now `FirmwareFiles` (an old folder is renamed at start).
  - "Download Firmwares" is before "Board:". It also downloads the internal config HEX files.
  - Internal Config row: drop-down list of `FirmwareFiles/InternalConfigs`, plus Browse.
  - The release package has an empty `FirmwareFiles`.

## v0.3.0-rc4 (2026-12-03)
- First pre-release with the Flutter Config Generator (Android APK, Linux, Windows).
- The PySide6 Config Generator is now the "Fallback" package.
- All builds run on the self-hosted runners.

## v1.0.0 (2026-12-01)
- Flasher (PySide6): "Download Firmware" from the OTA flasher API (SHA-256 and CRC16 checks),
  `firmware_index.json`, and Server Settings (URL and API key).
