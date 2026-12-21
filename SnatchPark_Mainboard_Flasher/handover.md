# Handover — SnatchPark Mainboard Flasher

Date: 2026-12-01, updated 2026-12-02 (CLI bundles in CI).
Repo: `git@github.com:monarsh/SnatchPark-Hardware-Tools.git` (private), branch `main`.
Local folder: `~/SnatchPark/SnatchPark RnD/Codes/SnatchPark Hardware Tools/SnatchPark_Mainboard_Flasher`.
Reply style: see `../SnatchPark_Mainboard_Config_Generator/handover.md` (STE, max 15 lines).
Setup (SSH key, `gh`, commit author) and release steps: same file.

## Layout
```
SnatchPark_Mainboard_Flasher/
├── SnatchPark_Mainboard_Flasher.py    GUI (PySide6). Run this file.
├── flasher_core.py                    flash map, HEX/BIN checks, CLI arguments
├── SnatchPark_Mainboard_Flasher.spec  PyInstaller spec (onefile, windowed)
├── icon.ico, icon.png                 same as the Config Generator
├── firmware_download.py               download all firmware from the OTA server (flasher API)
├── tools/download_firmware.py         same download from the command line (SNATCHPARK_EMAIL, SNATCHPARK_PASSWORD)
├── tools/make_cli_bundle.sh           makes the STM32_Programmer_CLI bundle zip
├── tools/CLI_VERSION                  CLI version for both OS (2.24.0)
├── README.txt                         user guide, goes in the package
└── handover.md
```

## Flash map (default start addresses, editable in the GUI)
| Region | Address | Size | Sectors |
|---|---|---|---|
| Bootloader | 0x08000000 | 16 KB | 0 |
| Internal Config + app metadata | 0x08004000 | 16 KB | 1 (read-modify-write only) |
| Update | 0x08008000 | 352 KB | 2-6 |
| Application | 0x08060000 | 640 KB | 7-11 |

- Defaults are from the user. Each region ends where the next starts (Application ends at 0x08100000).
- Rules: start = sector start, Bootloader < 0x08004000, Update >= 0x08008000, Application > Update.
- Addresses are saved with QSettings. "Default Setting" sets the default addresses, ticks
  Bootloader/Update/Application and unticks Internal Config.
- All 12 files in `FirmwareFiles` match the defaults (HEX ranges and BIN reset vectors checked).
  Versions: Bootloader and Update V2.0.0, Application V7.1.2.
- The old ANPR scatter files use Application 0x08080000. The new files use 0x08060000.

## Sector 1 (read-modify-write)
| Address | Data |
|---|---|
| 0x08004000 | config CRC16 (u16 LE), CRC-16/Modbus of the config text (= config address - 4) |
| 0x08004002 | config size (u16 LE) (= config address - 2) |
| 0x08004004 | config text (LF) = INTERNAL_CONFIG_ADDRESS, editable in the GUI, area to 0x08004FFF |
| 0x08005000 | application CRC16 (u16 LE), CRC-16/Modbus of the exact .bin size |
| 0x08005002 | application size (u32 LE) |
| 0x08005006 | application version, 15 bytes, text + null, rest 0x00 |

- Read check (v1.1.0-rc3): `sector1_config_problem(read, config_addr)` checks the config header at
  the config address (all 0xFF = empty = good; size must fit the area; CRC-16/Modbus must match).
  Bad: WARN, read again (`sector1-<stamp>-read2.bin`). Read 2 good: used. Read 2 = read 1: board data,
  WARN, continue. Else FAIL, nothing written. Reason: CLI reads on a user PC lost or copied bytes.
- GUI row order: Bootloader, Internal Config, Update, Application (flash address order).
- Internal Config address (default 0x08004004): multiple of 4, in sector 1, not on the metadata
  0x08005000-0x08005014. Area = address - 4 to 0x08005000, or to the sector end if after the
  metadata (`config_area`). Saved with QSettings. "Default Setting" sets 0x08004004 again.
- Facts from the user (2026-12-01). Size width u32 is from the 4-byte gap (0x08005002-0x08005005).
- Flash with config or metadata: step 1 = connect + `-r 0x08004000 0x4000 <read.bin>` (read only).
  The PC builds the new 16 KB image (`build_sector1`): the config area at the selected address
  is cleared to 0xFF then written (a config at another old address stays),
  metadata written, all other bytes stay. Step 2 writes the regions first, then `-e 1 -w <write.bin> 0x08004000 -v`.
- Files: `<app dir>/Backups/sector1-<time>-read.bin` and `-write.bin`. On a failure the log shows the backup.
- Exit deletes `Backups/` (`remove_backups`). If the last flash/erase failed while writing
  (`write_failed`), it asks "Keep the sector 1 backup?" first.
- Config file: `config-<ID>.txt` (CRLF to LF, final LF) or `InternalConfig-<ID>.hex` (CRC and size checked).
- Metadata is always written when Application is ticked (no option). No Application = metadata stays.
- Version comes from the Application file name (`version_from_name`: last `1.2`, `1.2.3` or `1.2.3.4`,
  with or without `v`/`V`). The version field is read only. No version in the name = flash refused.
- HEX application: image = data from the region start to the last address, gaps 0xFF (same CRC as the .bin).

MCU: STM32F407ZG (ID 0x413) or STM32F427IG (ID 0x419). Other IDs are refused.

## Version
- Window title and the header (logo + title + version) show `v<version>` in both tools.
- CI step "Set version" writes `_version.py` before PyInstaller: tag `v1.0.0` -> `VERSION = "1.0.0"`,
  other builds -> `dev-<sha7>`. `_version.py` is in `.gitignore`. A local run shows "dev".

## Function
- Window: logo + title, subtitle "STM32F407 / STM32F427 · ST-LINK (SWD)" and
  "4 Inch LCD Version · 10 Inch LCD Version". Groups: Connection, Firmware, Regions.
- Detect Board: `STM32_Programmer_CLI -c port=SWD freq=<kHz> mode=<NORMAL|UR|HOTPLUG>`.
- Flash: step 1 connects and checks the device ID. Step 2 runs one CLI call:
  `-e <region sectors> -w <file> [addr for .bin] -v` for each region, then `-rst`.
- File check: `.hex` data must be inside the region. `.bin` must fit, written at the region start.
- Firmware group: Board + Format (HEX/BIN). No folder field: files always come from the
  encrypted store (`firmware_store.py`, since v1.1.0-rc4, see "Firmware store"). No files at start. Detect Board sets Board
  from the device ID and selects the files (`detected` flag). After that, a Board or Format
  change selects the files again. File paths and ticks are not saved.
  Boards: "4 Inch LCD Version" = `STM32F407ZGT_4InchLCD` (0x413, Internal Config),
  "10 Inch LCD Version" = `STM32F427IGT_10InchLCD` (0x419, SD card config, no Internal Config).
  File name: `V<version>_<Region>_<file name part>.<hex|bin>`, for example
  `V7.1.2_Application_STM32F407ZGT_4InchLCD.hex`. The search needs `<Region>_<file name part>` in the
  name. Bootloader/Update/Application have a drop-down list (`FileCombo`) with all versions
  (`firmware_files`), highest first (1.10.0 > 1.9.9), highest selected. Browse... adds a file
  at the top of the list. Internal Config keeps a text field.
- Erase Chip (red button): confirm, step 1 reads sector 1 to `Backups/sector1-<time>-before-erase.bin`
  and checks the device ID, step 2 runs `-e all`.
- 10 Inch LCD Version: no Internal Config (`BOARDS[...][2] = False`, SD card config). The row is disabled
  and not used in Flash. The application metadata is still written.
- Detect Board sets Board from the device ID. Flash refuses a file whose name is for the other MCU.
- BIN check: the reset vector (word 1) must be inside the region.
- Saved with QSettings: region addresses, Internal Config address, Format. No file or tick is saved.
- CLI process environment: `cli_environment()` restores `LD_LIBRARY_PATH_ORIG` and removes Qt paths.
  Without it, the CLI loads the PySide6 Qt Core from the PyInstaller folder ("symbol lookup error").
  On Windows, `main()` resets `SetDllDirectoryW` for the same reason.
- CLI search order: `STM32_PROGRAMMER_CLI` env, `<app dir>/STM32CubeProgrammer/bin`, PATH, default install.

## Firmware download (OTA server)
- API: `monarsh/Mainboard-OTA-Firmware docs/FLASHER_API.md` (v2.0.0: configs by `mb_id`). Base `https://fware.snatchpark.com/mbfirmware`
  (env `SNATCHPARK_FIRMWARE_URL` changes it). `GET /api/flasher/firmwares`, `GET .../<id>/file`,
  header `Authorization: Bearer spf_...`.
- "Download Firmwares" button (background `QThread`, `DownloadWorker`). Key asked one time and saved
  in QSettings `server/key` (plain text). Config > Server Settings dialog: server URL (QSettings `server/url`, Default button, http(s) only) and API key (shown as spf_…XXXX, empty = keep, must start with spf_), Clear Key. 401 clears the key.
- `download_all`: server `file_name` kept; same name = overwrite (`.part` then `os.replace`); other
  files stay; same SHA-256 = no download; checks SHA-256 (header and list) and CRC16.
- `firmware_index.json(.spf)`: server data per file name (kind, version, display_type, system,
  sha256, ...). `firmware_files`, `file_version` and `file_device_id` use it when the file name has
  no region/board/version. display_type "4 Inch LCD" = F407, "10 Inch LCD" = F427.
- Tested against the real server code on this PC (OTA back-end test harness + werkzeug):
  list, download, overwrite, keep other files, second run = all same, 401 for a bad key, GUI button.
- Not tested with the production server (no key on this PC).

## CLI bundle
- ST license SLA0048 allows binary redistribution with the license text, on ST devices only.
- Linux bundle: CLI + 11 libs + Data_Base + FlashLoader + udev rules, 27 MB zip (v2.24.0).
- Windows bundle: CLI + bin/*.dll + Data_Base + FlashLoader, 42 MB zip (v2.24.0, made by the user).
- `tools/CLI_VERSION` (2.24.0) sets the CLI version. CI fails if a bundle has another version.
  The bundle script also refuses another version.
- CI downloads `STM32CubeProgrammer-CLI-<label>.zip` (Linux, Windows, macOS-AppleSilicon,
  macOS-Intel) from the draft release `stm32cubeprog-cli`.
- The workflow `cli-bundle.yml` makes all four bundles on GitHub runners (added 2026-12-02).
  It takes the ST installer zips from the draft release `stm32cubeprog-installers`, installs with
  IzPack automated mode (`tools/install_cubeprog.py`), runs `tools/make_cli_bundle.sh`, uploads the bundle.
  To update the version: upload the new installer zips, change `tools/CLI_VERSION`, run the workflow.
- `tools/make_cli_bundle.sh` also works on a local install (Git Bash on Windows).
- The user has no Mac. The user downloads the ST installers (ST account) to
  `~/Downloads/STM32CubeProgrammer/`. Claude uploads them and runs the workflow.
- Both drafts stay (user decision 2026-12-02): `stm32cubeprog-cli` and `stm32cubeprog-installers`.

### `tools/install_cubeprog.py` (ST installer layouts, 2.24.0)
- All ST installers are IzPack jars with their own `jre/`. No silent switch.
  `-options` (properties) fails: `ShortcutProgrammerPanel` has no console panel.
  Automated mode with `auto.xml` works. Panel ids come from `resources/panelsOrder` in the jar.
- Linux zip: `jre/` + `SetupSTM32CubeProgrammer-<ver>.exe` (the jar). Start it in its own folder,
  because `copy_jre_linux.sh` copies `jre` from the current folder.
- Windows zip: the `.exe` is a 7-Zip SFX with the same `jre/` + jar. The script cuts the 7z part and
  runs `7z x`. The pack runs `stlink_winusb_install.bat` (dpinst driver wizard), which waits for a
  click: the script kills `dpinst_*.exe` while the installer runs. Exit code != 0 is OK if the CLI is there.
- macOS zip: jar in `Setup...app/Contents/Resources/`. Extract with `unzip` (Python zipfile drops modes
  and symlinks, then `copy_jre_mac.sh` fails). The CLI is in `STM32CubeProgrammer.app/Contents/Resources/bin`.
  The license text is up to 3 folders above; `make_cli_bundle.sh` searches there.
- Tested on this PC: Linux install (bundle = the hand-made bundle, 246 files) and the Windows SFX unpack.

### Bundle status (2026-12-02)
- In the draft: `-Linux` (CI-made, pass), `-Windows` (hand-made). macOS bundles dropped (no macOS build).
  The Mac installer zips in `stm32cubeprog-installers` are not used now.
- Last runs: Windows hung at dpinst (fix 9a869b8), macOS failed at the jre copy (fix 2d88ed3).
  Both fixes are not tested in CI yet.
- GitHub Actions is blocked: "recent account payments have failed or your spending limit needs to be
  increased". The user must fix billing. Then: run `cli-bundle.yml` with `all`, then rerun `build.yml`.
- Release `stm32cubeprog-cli` is a draft (not shown on the Releases page). The `flasher` job has
  `permissions: contents: write`, because only a token with push access can read a draft.
  A missing bundle fails the job (no package without the CLI).

## macOS (back in CI 2026-12-10, released in v0.3.0-rc8; not tested on a real Mac)
- 2026-12-10: the repo is public, so the macOS jobs run on GitHub-hosted runners. Both macOS CLI bundles
  are in `stm32cubeprog-cli` (made by `cli-bundle.yml`). The CLI loads Qt frameworks with rpath
  `@executable_path/.`: `make_cli_bundle.sh` copies `bin/*.framework` and any missing `@rpath` library.

### Old notes (2026-12-02)
- Two builds: Apple Silicon (`macos-15`) and Intel (`macos-15-intel`). ST has one installer per
  architecture, so each build has its own CLI bundle (`-macOS-AppleSilicon`, `-macOS-Intel`).
- `make_cli_bundle.sh` on macOS: default source `.../STM32CubeProgrammer.app/Contents/Resources`. It copies
  the CLI, `bin/*.dylib`, `lib/`, `Frameworks/` (if there), `Data_Base`, `FlashLoader`, writes `ARCH.txt`
  (`lipo -archs`), and zips with `ditto` (keeps symlinks). CI extracts it with `ditto`.
  The `bin/` path is from the CI install (2.24.0). The dylib layout is not checked yet.
  If the bundle test fails, the script prints `otool -L`.
- `app_dir()`: for a `.app` it is the folder that holds the `.app`. `main()` changes to it.
- `is_translocated()`: warning with the `xattr` step. "Server Settings..." has `NoRole`
  (Qt on macOS moves "Settings" actions to the app menu).
- `find_cli()` also checks the default macOS install path.
- Until the macOS bundle is in the draft release, the 2 macOS flasher jobs fail, and the tag release job fails.

## Build (CI)
- Job `flasher` in `.github/workflows/build.yml`: Linux (self-hosted, ubuntu:22.04) and Windows (self-hosted).
  The Windows job needs `gh` on the Windows runner PC to download the bundle. It downloads the bundle
  `STM32CubeProgrammer-CLI-<matrix.label>.zip` and checks its version.
- The PySide6 Flasher keeps its package name until the Flutter Flasher release (phase 7, then `-Fallback`).
- Package: program + `README.txt` + `FirmwareFiles/` + `STM32CubeProgrammer/` (Linux ~108 MB, Windows ~92 MB).
- The package is in release v1.0.0 with the Config Generator.

## Tests done
- File checks: real ANPR bootloader/application HEX and BIN pass. Wrong region, too big, empty, bad HEX fail.
- GUI flash flow with a fake CLI: correct arguments, sector 1 not erased, progress 6/6.
- Sector 1 with a fake CLI: app + metadata keeps the old config; config only keeps the old
  metadata; other bytes stay; no sector 1 step when nothing in sector 1 is selected.
- Application CRC16: HEX and BIN give the same value (F407 0xD6BB, F427 0xCCBA).
- Bundled CLI finds the ST-LINK/V2 (`-l st-link`).
- PyInstaller test: CLI fails with the PyInstaller `LD_LIBRARY_PATH`, runs with `cli_environment()`.
- CI package (Linux): CLI 2.24.0 runs from the package, `FirmwareFiles` has 12 files.

## Open problems
- Sector 1 layout not checked against the firmware source (it is not on this PC).
- No real board flash test. Hot-plug connect gave "No STM32 target found" (board not wired or not powered).
- User test of v1.0.0 Detect Board after the `cli_environment()` fix: not reported yet.
- Windows Flasher `.exe` not tested on a real Windows PC.
- Windows needs the ST-LINK USB driver (STSW-LINK009) if the PC does not have it. Linux needs the udev rules.
- Windows CLI DLL list is not checked. The script copies all `bin/*.dll`.

## Changes 2026-12-03 (user test of v0.3.0-rc4)
- `HexBinFiles` renamed to `FirmwareFiles` (code, CI, docs). `core.firmware_dir()` renames an old
  `HexBinFiles` folder at start.
- Button "Download Firmwares" moved before the Board label. It also downloads the internal configs
  (`fwdl.download_configs`, HEX only, `GET /api/flasher/configs` + `/configs/<pole_id>/hex`,
  `X-Config-CRC16` checked) into `FirmwareFiles/InternalConfigs`.
- Internal Config row: `FileCombo` drop-down list of `FirmwareFiles/InternalConfigs` (nothing selected
  at start), plus Browse....
- Since v1.1.0-rc4 the package has no `FirmwareFiles` folder (encrypted store). The 12 test firmware
  files were removed from the repo on 2026-12-14 (user request; still in the git history).

## Dart flasher core (Flutter phase 4, 2026-12-03)
Same logic as `flasher_core.py` + `firmware_download.py`, in `flutter/packages/snatchpark_core`:
- `lib/src/flasher/flash_map.dart`: sectors, `Region`, `makeRegions`, `parseFlashAddress`, `boards`.
- `lib/src/flasher/firmware_file.dart`: Intel HEX reader, `checkFile`, versions, `firmwareFiles` (names +
  `firmware_index.json`), `fileDeviceId`. Pure Dart: the app reads the files and passes the bytes.
- `lib/src/flasher/sector1.dart`: `configArea`, `configBlob`, `configInfo`, `appImage`, `appMetadata`,
  `buildSector1`, `readMetadata`.
- `lib/src/flasher/cli_args.dart`: STM32_Programmer_CLI arguments, `parseDeviceId`.
- `lib/src/flasher/firmware_download.dart`: `downloadAll`, `downloadConfigs` with `HttpTransport` and
  `FileStore`; `lib/flasher_io.dart` has the dart:io versions (not for the web).
- Fixtures: `tools/flasher_fixtures.py` (called by `make_fixtures.py`) writes `tests/fixtures/flasher`
  (input files + `expected.json` from the Python core). `test/flasher_fixtures_test.dart` must give the
  same results. `test/firmware_download_test.dart`: download rules with a fake server.
- When `flasher_core.py` changes: change the Dart file too, then run `python3 tools/make_fixtures.py`.
- Python fix: a server `file_name` or `pole_id` that is null is now "" (was the text "None").

## Flutter Flasher desktop (Flutter phase 5, 2026-12-04)
- `snatchpark_core/lib/src/flasher/flash_flow.dart`: `Programmer` interface, `prepareFlash` (the checks and
  message texts before Flash), `runDetect`, `runFlash`, `runErase` (same steps and log lines as PySide6).
- `snatchpark_core/lib/flasher_io.dart`: `CliProgrammer` (runs STM32_Programmer_CLI, Backups files
  `sector1-<time>-read/write/before-erase.bin`), `findCli` (same search order as PySide6), `appDir`.
- `flutter/apps/flasher/lib/flasher_state.dart` + `main.dart`: the desktop screen (Connection, Firmware with
  Download Firmwares, Regions, Internal Config drop-down, Verify/Reset, log, Server Settings). Phones show
  "not ready yet" (USB flash is phase 6). Program file: `SnatchPark_Mainboard_Flasher`.
- Flow test: `tests/fake_cli/STM32_Programmer_CLI` (python3) logs the arguments and the bytes it must write.
  `tools/make_flow_fixture.py` (needs PySide6, not in CI) runs the PySide6 Flasher offscreen with the fake
  CLI and writes `tests/fixtures/flasher_flow`. `snatchpark_core/test/flash_flow_test.dart` must give the
  same CLI calls, written bytes, message boxes and result log lines (19 scenarios, Linux and macOS only).
- When the PySide6 flow or its texts change: change `flash_flow.dart` too, then run
  `python3 tools/make_flow_fixture.py`.
- PySide6 fix: a CLI error with a known MCU now says "STM32_Programmer_CLI reported an error. See the log."
  (was "Device ID 0x413 is not a SnatchPark mainboard MCU.").
- Still to do: one real board flash with the Flutter Flasher (Linux or Windows).

## Firmware store (v1.1.0-rc4, user decision 2026-12-14: encrypted, hidden folder, keep Browse)
- `firmware_store.py` = Flutter `snatchpark_core` `firmware_store.dart` + `flasher_io.dart` (same bytes:
  `tests/store_vector.json` from `tools/make_store_vector.py`, Dart test `firmware_store_test.dart`).
- Folder: Windows `%LOCALAPPDATA%\SnatchPark\Flasher\FirmwareFiles`, Linux `$XDG_DATA_HOME` or
  `~/.local/share/...`, macOS `~/Library/Application Support/...`; `InternalConfigs` inside.
- File `<name>.spf` = `SPF1` + nonce 12 + AES-256-GCM (AAD `SPF1` + name). Index encrypted too.
- Key = SHA-256(`SnatchPark-Flasher-store-v1` 0 secret 0 machine-ID). Secret: GitHub secret
  `FIRMWARE_STORE_KEY` (CI writes `store_secret.py`; Flutter `--dart-define`); "dev" in local/test
  builds; tag builds fail without it. Machine ID: Windows MachineGuid (64-bit view), Linux
  `/etc/machine-id`, macOS IOPlatformUUID; lower case.
- Core: names and suffixes via `store.plain_name/plain_path`, bytes via `store.read_file`. Flash: `core.plain_jobs`
  decrypts store files into a temp folder for the CLI; `flash_done` and exit delete it.
- Browse never starts in the store folder; tool tips show only the name of a store file.
- Limit: the key is in the program. This stops copying and casual reading, not an expert.

## v1.1.0-rc20 (2026-12-16): GUI removed
- The desktop Flutter Flasher passed the user's real board tests (7 of 7). The PySide6 GUI
  (SnatchPark_Mainboard_Flasher.py, .spec, icons), CI job `flasher` and tools/make_flow_fixture.py
  are removed. README.txt moved to flutter/apps/flasher/README.txt (updated: System, 5 newest,
  /mbfirmware, mb_id). The Python core and scripts stay (see README.txt in this folder).
