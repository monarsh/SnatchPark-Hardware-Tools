# Plan — Flutter Config Generator and Flutter Flasher

Date: 2026-12-02. Status: plan, no Flutter code yet.

## Goal
- Flutter Config Generator: Android, iOS, macOS, Windows, Linux.
- Flutter Flasher: Windows, Linux, macOS, Android. Not iOS (iOS apps cannot use an ST-LINK over USB).
- Keep the PySide6 Config Generator, the bash scripts and the PySide6 Flasher as the fallback tools.

## Rules
1. The Python tools stay in the repo. CI builds them. The release has them as "Fallback" packages.
2. Python and Dart must give the same bytes. One fixture set, tested by both in CI.
3. A logic change goes into Python and Dart in the same commit, until the Python tools are retired.
4. The Flutter Flasher replaces nothing until it passes the same tests as the PySide6 Flasher on a real board.

## Repo layout (new)
```
flutter/
├── packages/snatchpark_core/   pure Dart: CSV, config .txt, Internal HEX, CRC16, flash map,
│                               HEX/BIN checks, sector 1 image, version from name, firmware index,
│                               OTA download client. No UI. Unit tests.
├── packages/stlink_usb/        Android ST-LINK driver (Kotlin USB plugin + Dart protocol).
├── apps/config_generator/      Flutter app (Android, iOS, macOS, Windows, Linux)
└── apps/flasher/               Flutter app (Windows, Linux, macOS, Android)
tests/fixtures/                 inputs + expected outputs, made by the Python code
tools/make_fixtures.py          makes tests/fixtures from the Python tools
```
Two apps, not one: iOS gets only the Config Generator. An iOS app with a flasher that cannot flash is rejected.

## Flasher programmer interface
One flow (same as the Python flow), two back ends:
```
abstract class Programmer {
  detect()              -> device ID, ST-LINK version, target voltage
  read(addr, len)       -> bytes          (sector 1 backup)
  eraseSectors(list)
  write(addr, bytes) + verify
  eraseAll()
  reset()
}
CliProgrammer  : runs STM32_Programmer_CLI (desktop). Same CLI bundle and arguments as now.
UsbProgrammer  : ST-LINK over USB OTG (Android). Own code.
```

## Phases
| # | Work | Size | Done when |
|---|---|---|---|
| 0 | Set up: Flutter version pin, `flutter/` folder, CI jobs, `make_fixtures.py` | S | CI builds an empty app on all OS |
| 1 | `snatchpark_core` config part: CSV (header names, aliases, `#`), `config-<ID>.txt` CRLF, Internal HEX | M | Dart output = Python output for all fixtures (35-pole list, edge cases) |
| 2 | Flutter Config Generator app: SD Card tab, Internal Config tab, file load/save per OS | M | Same files as the PySide6 GUI on desktop, Android and iOS |
| 3 | Config Generator release: APK, iOS (TestFlight), macOS, Windows, Linux | M | Packages in the GitHub Release |
| 4 | `snatchpark_core` flasher part: flash map, file checks, sector 1 image, metadata, version, index, download | M | Dart = Python `flasher_core` for all fixtures |
| 5 | Flutter Flasher desktop with `CliProgrammer` | M | Fake CLI test gives the same arguments as now; real board flash passes |
| 6a | Android `UsbProgrammer`: open ST-LINK, version, target voltage, SWD connect, read MCU ID | M | "Detect Board" works on a real phone and board |
| 6b | Read memory (sector 1 backup) | S | Read data = CLI read data |
| 6c | Erase sectors and write flash (FLASH_KEYR unlock, sector erase, word program, BSY poll; later a RAM loader for speed) | L | Flash of all regions passes, board starts |
| 6d | Verify, reset, Erase Chip, failure recovery (power loss, cable out) | M | Test list passes 20 times without a failure |
| 7 | Flutter Flasher Android release (APK) | S | APK in the GitHub Release |

Order: 0 → 1 → 2 → 3 → 4 → 5 → 6a (go/no-go) → 6b–6d → 7.
Phase 6a is the risk check. If it fails on our phones or ST-LINKs, stop Android and keep the desktop.

## Per-platform notes
- Android: file access with the system file picker; share output files as a zip. APK signed with our key
  (keystore in GitHub secrets). USB OTG cable needed. The ST-LINK takes power from the phone.
- iOS: files in the app folder, shown in the Files app. Needs a Mac and an Apple Developer account
  ($99/year). Distribution: TestFlight or App Store.
- macOS: unsigned app (same `xattr` step as the PySide6 app), or sign + notarize with the Apple account.
- Desktop Flasher: uses the same `stm32cubeprog-cli` bundles as the PySide6 Flasher.
- ST-LINK code reference: the open-source `stlink` project (BSD-3, code can be reused with the notice).
  OpenOCD is GPL: read only, do not copy code.

## Fallback packages
- Release names: `SnatchPark_Mainboard_Config_Generator-Fallback-*`, `SnatchPark_Mainboard_Flasher-Fallback-*`
  (PySide6), next to the Flutter packages.
- The bash scripts stay in the Fallback Config Generator package.
- Retire a Python tool only by a user decision, after one release with no Flutter bugs.

## Decisions needed from the user
1. Apple Developer account: yes/no (needed for iOS; optional for macOS signing).
2. Android: APK only (sideload) or also Google Play?
3. ST-LINK models in use: ST-LINK/V2, V2 clone, V2-1 (Nucleo), V3? Phase 6 supports V2/V2-1 first.
4. Android phone models for the test (USB OTG needed).
5. App IDs: `com.snatchpark.configgenerator`, `com.snatchpark.flasher` — OK?
