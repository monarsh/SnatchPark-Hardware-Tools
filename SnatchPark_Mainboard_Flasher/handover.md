# Handover — SnatchPark Mainboard Flasher

Date: 2026-12-01
Repo: `git@github.com:monarsh/SnatchPark-Hardware-Tools.git` (private), branch `main`.
Reply style: see `../SnatchPark_Mainboard_Config_Generator/handover.md` (STE, max 15 lines).

## Layout
```
SnatchPark_Mainboard_Flasher/
├── SnatchPark_Mainboard_Flasher.py    GUI (PySide6). Run this file.
├── flasher_core.py                    flash map, HEX/BIN checks, CLI arguments
├── SnatchPark_Mainboard_Flasher.spec  PyInstaller spec (onefile, windowed)
├── icon.ico, icon.png                 same as the Config Generator
├── HexBinFiles/                       firmware 0_<Region>_<Board>.hex/.bin (from the user)
├── tools/make_cli_bundle.sh           makes the STM32_Programmer_CLI bundle zip
├── README.txt                         user guide, goes in the package
└── handover.md
```

## Flash map (default start addresses, editable in the GUI)
| Region | Address | Size | Sectors |
|---|---|---|---|
| Bootloader | 0x08000000 | 16 KB | 0 |
| Internal Config | 0x08004000 | 16 KB | 1 (never erased) |
| Update | 0x08008000 | 352 KB | 2-6 |
| Application | 0x08060000 | 640 KB | 7-11 |

- Defaults are from the user. Each region ends where the next starts (Application ends at 0x08100000).
- Rules: start = sector start, Bootloader < 0x08004000, Update >= 0x08008000, Application > Update.
- Addresses are saved with QSettings. "Default Addresses" sets the defaults again.
- All 12 files in `HexBinFiles` match the defaults (HEX ranges and BIN reset vectors checked).
- The old ANPR scatter files use Application 0x08080000. The new files use 0x08060000.

MCU: STM32F407ZG (ID 0x413) or STM32F427IG (ID 0x419). Other IDs are refused.

## Function
- Detect Board: `STM32_Programmer_CLI -c port=SWD freq=<kHz> mode=<NORMAL|UR|HOTPLUG>`.
- Flash: step 1 connects and checks the device ID. Step 2 runs one CLI call:
  `-e <region sectors> -w <file> [addr for .bin] -v` for each region, then `-rst`.
- File check: `.hex` data must be inside the region. `.bin` must fit, written at the region start.
- Firmware group: Folder + Board + Format (HEX/BIN) fill the 3 file paths.
  Boards: "4 Inch LCD Version" = `STM32F407ZGT_4InchLCD` (0x413), "10 Inch LCD Version" = `STM32F427IGT_10InchLCD` (0x419).
  File name: `0_<Region>_<file name part>.<hex|bin>`.
- Detect Board sets Board from the device ID. Flash refuses a file whose name is for the other MCU.
- BIN check: the reset vector (word 1) must be inside the region.
- File paths, ticks, addresses, folder, board and format are saved with QSettings.
- CLI process environment: `cli_environment()` restores `LD_LIBRARY_PATH_ORIG` and removes Qt paths.
  Without it, the CLI loads the PySide6 Qt Core from the PyInstaller folder ("symbol lookup error").
  On Windows, `main()` resets `SetDllDirectoryW` for the same reason.
- CLI search order: `STM32_PROGRAMMER_CLI` env, `<app dir>/STM32CubeProgrammer/bin`, PATH, default install.

## CLI bundle
- ST license SLA0048 allows binary redistribution with the license text, on ST devices only.
- Linux bundle: CLI + 11 libs + Data_Base + FlashLoader + udev rules, 26 MB zip (v2.24.0).
- Windows bundle: CLI + bin/*.dll + Data_Base + FlashLoader, 30 MB zip.
- `tools/CLI_VERSION` (2.24.0) sets the CLI version. CI fails if a bundle has another version.
  The bundle script also refuses another version. To update: install the new version on both
  OS, change `tools/CLI_VERSION`, make and upload both bundles.
- CI downloads `STM32CubeProgrammer-CLI-<OS>.zip` from the GitHub release `stm32cubeprog-cli`.
- Windows bundle: run `tools/make_cli_bundle.sh` in Git Bash on a PC with STM32CubeProgrammer.
  Then: `gh release upload stm32cubeprog-cli STM32CubeProgrammer-CLI-Windows.zip --clobber`.

## Tests done
- File checks: real ANPR bootloader/application HEX and BIN pass. Wrong region, too big, empty, bad HEX fail.
- GUI flash flow with a fake CLI: correct arguments, sector 1 not erased, progress 6/6.
- Bundled CLI finds the ST-LINK/V2 (`-l st-link`).

## Open problems
- No real board flash test. Hot-plug connect gave "No STM32 target found" (board not wired or not powered).
- Windows CLI DLL list is not checked. The script copies all `bin/*.dll`.
