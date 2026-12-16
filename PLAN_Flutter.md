# Plan — Flutter Config Generator and Flutter Flasher

Date: 2026-12-14. Status: phases 0–4 done, phase 5 code done, phase 6a GO (real phone test passed 2026-12-14), phase 6b PASSED 2026-12-15 (phone read = st-flash read), phase 6c-1 PASSED 2026-12-15, phase 6c-2 code done 2026-12-15 (user test open) (phase 3: v0.3.0-rc4 pre-release passed 2026-12-03; phase 4: Dart flasher core = Python, 2026-12-03; phase 5: fake CLI test = PySide6, 2026-12-04, a real board flash is still to do).

## Desktop Flasher status (2026-12-16) — PASSED
User test of the desktop Flutter Flasher (`v1.1.0-rc17`..`rc19`, Windows and Linux, real board):
tests 1-7 OK. Fixes from the test: short window log (rc18), Windows CLI bar characters (rc19).
Then (`v1.1.0-rc20`): the PySide6 Flasher GUI, its CI job `flasher` and `tools/make_flow_fixture.py`
were removed. `flasher_core.py`, `firmware_store.py`, `firmware_download.py` and the CLI bundle
tools stay (fixtures and scripts). The flow fixture is frozen. The desktop user guide is
`flutter/apps/flasher/README.txt` (in each desktop package).

## Phase 7 status (2026-12-16) — PASSED
User: "start phase 7". `v1.1.0-rc12`: release notes section "Flasher (Flutter, Android)" (install
and use steps, no "test build"), phase comments removed from the app code, README updated. The APK
was already release-signed (secrets ANDROID_KEYSTORE_*) and its versionCode is the run number.
User check: install rc12 over rc11 (update keeps the files), Download Firmwares not needed again,
one full flash, board starts. Then phase 7 PASSED; the production release comes when the user asks.
Result (user, 2026-12-16): rc17 (V8.8.0 Application_GatedANPR, System Gated/ANPR) flash OK, board
starts. Phase 7 PASSED. All Flutter phases (0-7) are done for Android.

## Phase 6d status (2026-12-16) — PASSED
Code in `v1.1.0-rc9` (user: "start phase 6d. Add clear log button too"):
- `stlink.dart` `_session`: the first error stays the error in the log (clean-up steps lock, NRST,
  exit debug go through `_quiet`). `StlinkUsbLost` (Android code "usb_gone"/"not_open"): "The ST-LINK
  USB connection was lost". After an SWD error the voltage is read: < 1.6 V gives "The board has no
  power now". After `_prepareWrite` (first erase): "The flash was stopped after the erase started.
  The board can be empty now ...".
- `MainActivity.kt`: "usb_gone" when the device is not in the device list after a failed transfer;
  read loop has a deadline; after open, old IN data is dropped (8 x 20 ms reads).
- Under Reset connect (Detect): halt, NRST high, then read the flash size (was 0 KBytes with NRST
  low); then the core runs again (DEMCR VC off, DHCSR run).
- Clear Log button (Flasher screen and ST-LINK Tests page), off while busy.
- Tests: fake ST-LINK with `cutAfter` (cable out) and `powerOffAfter` (voltage 0, SWD status 0x14).
- `v1.1.0-rc10`: SWD error names and the "does not answer on SWD" line (after test 5).

Phase 6d test list (phone, rc9). Save Log after each test that fails.
1. Full flash, Normal, 4 Inch: OK, board starts.
2. Full flash, Under Reset, 10 Inch: OK, board starts. Detect shows "Flash size : 1 MBytes".
3. Erase Chip, then full flash: OK, board starts.
4. Pull the USB OTG cable during the write of the Application: log says "connection was lost" and
   "erase started". Connect again, Detect Board, flash again: OK, board starts.
5. Switch off the board power during the write: log says "no power now". Power on, Detect Board,
   flash again: OK, board starts.
6. Pull the USB OTG cable during Erase Chip. Connect again, flash again: OK, board starts.
7. Clear Log empties the log; it is off during a run.
Pass: tests 1-7 pass, and 20 full flashes (tests 1-3, both boards) pass without a failure.
Results (rc9): 1. OK (user, 2026-12-16).
2. OK (2026-12-16, 10 Inch, Under Reset): first UR Detect shows "Flash size : 1 MBytes" (fix works).
   Run was Erase Chip (mass erase 8738 ms) + full flash, all regions verified, "OK    Flash complete."
   Board starts (user). Counts as test 3 too (Erase Chip + full flash). Full flashes OK: 2 of 20.
4. OK (2026-12-16, 10 Inch, Normal): cable out during the Application write (after erase [7 11]):
   "The ST-LINK USB connection was lost" + "erase started" note + backup path. Cable in, Detect
   (ST-LINK mode DFU after the replug: handled), flash again: all regions verified, "OK    Flash
   complete." Board start: not yet confirmed.
5. Recovery OK (2026-12-16, 10 Inch, Normal): power off during the Application write: "Write
   0x40023C10 failed (ST-LINK status 0x16)" + "erase started" note. Power on, Detect, flash again:
   all regions verified, "OK    Flash complete." Message gap: no "no power now" line (the voltage
   read after the error was 1.6 V or more; the cause is not known). Fix in `v1.1.0-rc10`: SWD status names,
   `StlinkSwdError`, line "The board does not answer on SWD ...", voltage read up to 3 times.
   Board start: not yet confirmed.
6. Recovery OK (2026-12-16, 10 Inch, Normal): cable out during Erase Chip: "USB write failed (-1 of
   16 bytes)" + "erase started" note. Cable in, Detect, flash: metadata before empty (the MCU ended
   the mass erase alone), all regions verified, "OK    Flash complete." Message gap: Android still
   listed the ST-LINK just after the failed write, so no "connection was lost". Fix in
   `v1.1.0-rc11`: `MainActivity.kt` checks the device list for up to 1 s; other USB errors end with
   "Check the USB OTG cable and the ST-LINK." Board start: not yet confirmed.
Board starts after the flash again of tests 4, 5 and 6 (user, 2026-12-16). Recovery: PASSED for
cable out (write, Erase Chip) and power off. Open: messages of tests 5 and 6 with rc11.
Full flashes OK: 5 of 20 (tests 1, 2+3, and the flash again of 4, 5, 6).
5 again (rc11, 2026-12-16): power off during the Application write: "status 0x16: SWD DP error" +
"The board does not answer on SWD ..." + "erase started" note. Message: PASSED. Flash again (without
Detect): all regions verified, "OK    Flash complete." Board starts (user). Full flashes OK: 6 of 20.
6 again (rc11, 2026-12-16): cable out during Erase Chip: "The ST-LINK USB connection was lost" +
"erase started" note. Message: PASSED. Flash again (without Detect, ST-LINK in DFU after the replug):
metadata before empty, all regions verified, "OK    Flash complete." Board starts (user). Full flashes OK: 7 of 20.
Tests 1-6 PASSED (recovery and messages).
7. OK (user, 2026-12-16): Clear Log empties the log and is off during a run. Tests 1-7 PASSED.
13 more full flashes OK, 0 failed (user, 2026-12-16): 20 of 20 full flashes OK.
Phase 6d PASSED 2026-12-16 (rc9..rc11). Next: phase 7 (Android production APK), when the user says go.

## Phase 6c-2 status (2026-12-15) — PASSED
- Android runs the desktop Flasher screen and flow (`FlasherState`, `runFlash`, `runErase`, `runDetect`)
  with `UsbProgrammer` in place of `CliProgrammer` (`FlasherState(prefs, usb:, dataDir:)`, `canRun`).
  Same checks, sector 1 rules (config CRC, read 2), metadata, progress bar and log.
- `UsbProgrammer.flash`: reads all files first (nothing erased if a file is missing or bad;
  `flashBlocks`: .bin at the region start, .hex merged ranges on 32-bit words), voltage >= 2.7 V,
  halt, unlock, per region: erase its sectors, write in 16 KB steps, verify (read and compare),
  then sector 1, lock, reset (if asked). `eraseAll`: mass erase (CR MER, 60 s time out).
  It sends `onCommand` with the CLI arguments of the same step (`flashArgs`, `readSector1Args`,
  `eraseChipArgs`, `connectArgs`) and `onOutput` with the CLI step lines and bar lines, so
  `RunProgress` and the log work unchanged. Log: "> ST-LINK (USB): <args>".
- Android files: app files folder (`Android/data/com.snatchpark.flasher/files`): `FirmwareFiles`
  (encrypted store, key with ANDROID_ID as the machine ID: `storeMachineId`), `backups`.
  Browse uses the Android file picker. INTERNET permission added (Download Firmwares).
- Phone layout (width < 900): one card per region, the page scrolls, log 360 px high. Desktop
  layout unchanged. AppBar button "ST-LINK Tests" opens the 6a-6c-1 test page.
- Tests: fake ST-LINK flash of a HEX file + sector 1 (data, erased sectors, lock, reset, progress
  6 of 6 steps), missing file, file outside the region, verify error, no verify/no reset, mass
  erase, .bin blocks; app: phone layout at 400 px without overflow, flash through the USB programmer.
- 2026-12-15 (user): the log is too long for screenshots. `v1.1.0-rc8`: Copy Log and Save Log
  (Android: share menu) in the Flasher screen and the ST-LINK Tests page (`log_export.dart`).
  Proof for 6c-2 = the saved log files.
- User test 2026-12-15, `v1.1.0-rc7` APK, 4 Inch LCD board (STM32F407, 0x413, rev 0x101F), V2J46S7,
  3.07 V, Normal, 4000 kHz: Detect (3 of 3 files from the store), Flash Selected Regions with all
  regions + config ID 2006: "OK    Flash complete." Erase/write/verify: Bootloader 241/165/144 ms
  (11980 B), Update sectors 2-6 3180/2258/1821 ms (148256 B), Application sectors 7-11
  5395/6456/4980 ms (426816 B), sector 1 236/209/227 ms. About 26 s in all, write about 65 KB/s.
  First phone test on an F407.
- User test 2026-12-15, `v1.1.0-rc7`, 10 Inch LCD board (STM32F42x, 0x419), Normal, 4000 kHz: full
  flash (no config: SD card board) "OK    Flash complete." Erase/write/verify: Bootloader
  225/122/78 ms (8920 B), Update 2954/1995/1806 ms (136704 B), Application 5602/2695/2640 ms
  (208064 B), sector 1 226/247/223 ms. About 20 s in all. Both MCUs flash from the phone.
  Both boards start and work normally after the phone flash (user, 2026-12-15).
  Read Sector 1 after the flash, 4 Inch (F407): config OK (CRC good), metadata CRC 0xD6BB, size
  426816, version 7.1.2 (= the flash log), SHA-256 02295ae8...6988a8c.
  Read Sector 1 after the flash, 10 Inch (F42x): config OK (CRC good, kept: no new config was
  written), metadata CRC 0xCCBA, size 208064, version 7.1.2 (= the flash log), SHA-256
  6f042b09...bf682bee.
  Erase Chip + flash again, 10 Inch, Normal: backup before-erase, mass erase 8261 ms "OK    Chip
  erased.", then read (metadata empty), full flash "OK    Flash complete." (metadata after: CRC 0xCCBA,
  size 208064, 7.1.2). Note: the old internal config of this board (CRC good) was erased and not
  written back (10 Inch = SD card config; same as the desktop). It is in the before-erase backup.
  The 10 Inch board starts and works normally after the erase + flash (user check).
  Under Reset (mode=UR), 10 Inch, Erase Chip + full flash: backup before-erase, mass erase 8394 ms,
  read (metadata empty), all 4 regions erase/write/verify OK, "MCU Reset", "OK    Flash complete."
  Note: the first connect in UR mode showed "Flash size : 0 KBytes"; later connects showed 1 MBytes.
  The 10 Inch board starts and works normally after the Under Reset flash (user check).
  Phase 6c-2 PASSED 2026-12-15. Small open item: "Flash size : 0 KBytes" on the first UR connect (display only).
- Pass test (user): Download Firmwares on the phone, Detect Board, Flash Selected Regions (all
  regions + config), board starts. Then Read Sector 1: config OK, app metadata = the flashed version.
  Also Erase Chip, then flash again. Normal and Under Reset.

## Phase 6c-1 status (2026-12-15) — PASSED (user: board starts and works normally)
- Split (Claude, 2026-12-15): 6c-1 = flash erase and write over the ST-LINK, tested on sector 1 only.
  6c-2 = flash all regions with firmware files on Android (needs a file screen on the phone).
- `Stlink.writeMemory`: WRITEMEM_32BIT (F2 08, address le32, length le16), then the data block
  (1 KB chunks), then GETLASTRWSTATUS2 (status 0x80).
- `Stm32f4Flash` (`stm32f4_flash.dart`, RM0090): halt (DHCSR 0xA05F0003, DBGMCU_APB1_FZ IWDG/WWDG
  stop), unlock (FLASH_KEYR 0x45670123, 0xCDEF89AB), wait BSY + check SR errors (OPERR, WRPERR,
  PGAERR, PGPERR, PGSERR, RDERR), sector erase (CR = PSIZE x32 | SER | SNB<<3, then | STRT; 10 s time
  out), program (CR = PSIZE x32 | PG, then WRITEMEM of the words), lock, reset (DEMCR VC_CORERESET off,
  DHCSR run, AIRCR SYSRESETREQ). Writing needs 2.7 V or more (x32).
- `UsbProgrammer.sector1WriteTest`: read sector 1 two times (must be the same, else nothing is
  erased), backup `sector1-<time>-before-write-test.bin`, erase sector 1, check all 0xFF, write the
  backup, read and compare, lock, reset. On a failure: 1 more try. If that fails too: the log gives the
  restore command (`STM32_Programmer_CLI -c port=SWD -w <backup> 0x08004000 -v`).
- Android screen: button "Erase/Write Test" with a confirm dialog.
- Fake ST-LINK (`stlink_test.dart`) has a model of the flash controller (keys, CR, SR, erase, PG).
- Pass test (user): Read Sector 1 (note the SHA-256), Erase/Write Test (Result: OK), Read Sector 1
  again: same SHA-256. Board starts. Normal and Under Reset. Then 6c-2.
- User test 2026-12-15, `v1.1.0-rc6` APK, 10 Inch LCD board (0x419), V2J46S7, 3.07 V, 4000 kHz:
  Erase/Write Test "Result: OK" in Normal (read 163/167 ms, erase 222 ms, 0xFF check 199 ms, write
  212 ms, write check 177 ms) and Under Reset (170/186, 216, 176, 202, 185 ms). Write speed about
  77 KB/s (1 MB about 15 s). Read Sector 1 after the tests (Normal and Under Reset): SHA-256
  7dfc1a2e...7812c3f = before, config CRC good (proof 1 passed). Open: the user confirms that the
  board starts and works with its config. Then 6c-1 passes. Note: one Detect found the ST-LINK in
  DFU mode; the app left DFU and the detect worked.

## Phase 6b status (2026-12-15) — PASSED (phone read = PC read)
- Proof 2026-12-15 (user Linux PC, same ST-LINK and board): `st-flash --freq=100k read stf2.bin
  0x08004000 0x4000`, 4 reads, all SHA-256 `7dfc1a2e5998471ba72d72629d08c0696ec97364d92e224578e79726c7812c3f`
  = the phone read (Normal and Under Reset). The board data did not change.
- Root cause of the bad PC reads (user, 2026-12-15): a loose wire on the ST-LINK programmer.
  Not the PC, not the USB port, not the CLI. The user fixed the wire.
- Lesson: when two reads differ, check the ST-LINK wires first. The flash flow already says this
  (rc3 message "Sector 1 reads are not stable ... check the ST-LINK wires").
- User test 2026-12-14, `v1.1.0-rc2` APK, 10 Inch LCD board (ID 0x419), V2J46S7, 4000 kHz:
  Read Sector 1 OK in Normal (141 ms) and Under Reset (192 ms). Same SHA-256 both times:
  `7dfc1a2e5998471ba72d72629d08c0696ec97364d92e224578e79726c7812c3f`. App metadata: empty.
  The sector is not all 0xFF (data in the config area).
- CLI compare (user PC, Linux, CLI 2.24.0, same ST-LINK and board): CLI reads are not stable.
  4000 kHz (Normal and Under Reset): "Data read failed" or bad data. Under Reset 1800 kHz: 3 reads,
  3 different SHA-256. `s1.bin`: 4 bytes lost at offset 176 (config CRC BAD). `s1b.bin`: config CRC OK,
  but offset 4084-4095 holds a copy of offset 0-11 (phone: 0xFF). The phone file: config CRC OK, same in
  Normal and Under Reset. Result: the phone read is correct; the CLI read on that PC is the error.
  2026-12-14 Claude called this a pass on indirect evidence. 2026-12-15 the user did not accept it:
  the pass rule (phone read = CLI read) is not met. Proof asked from the user: compare s1c.bin,
  3 CLI reads at freq=100 Under Reset, and an st-flash (stlink-tools) read, with phone.bin.
  Pass = st-flash or 2 equal CLI reads = phone.bin (SHA-256 7dfc1a2e...7812c3f).
- Risk found: the desktop flash flow keeps the config from a CLI read of sector 1. A bad read can
  write a bad config. Fixed in `v1.1.0-rc3` (user decision 2026-12-14): config CRC check of the read,
  read again, stop on 2 different bad reads. Both Flashers (fixture scenarios `flash_read_*`).
- `Stlink.readMemory`: READMEM_32BIT (F2 07, address le32, length le16) in 1 KB chunks, then
  GETLASTRWSTATUS2 (F2 3E, 12 bytes, status 0x80) after each chunk. Read only.
- `UsbProgrammer.readSector1`: same checks and device lines as connect, then reads 16384 bytes at
  0x08004000. Refuses an MCU that is not in `deviceIds` (nothing is read). Backup through the
  `saveBackup` callback (Android: `backups/sector1-<time>-<tag>.bin` in the app external files folder).
- "Under Reset" with a read: NRST low, enter SWD, halt the core (DHCSR 0xA05F0003, DEMCR VC_CORERESET),
  release NRST, then read. Detect Board without a read keeps the 6a sequence.
- Kotlin `read` loops until all bytes have come (a 1 KB answer can come in more than one transfer).
  New channel method `filesDir`.
- Android screen: button "Read Sector 1". Log: read lines, backup path, SHA-256, app metadata.
- Pass test (user): with `v1.1.0-rc2` APK, Read Sector 1 on the board. Then read the same board with
  the CLI: `STM32_Programmer_CLI -c port=SWD -r 0x08004000 0x4000 s1.bin`, and compare the SHA-256
  (`sha256sum s1.bin`, or `Get-FileHash s1.bin` on Windows). Pass = same SHA-256. Also try Under Reset.
- Next: phase 6c (user said go 2026-12-15).

## Phase 6a status (2026-12-14) — GO (real phone + board test passed)
- User test 2026-12-14, `v1.1.0-rc1` APK, mode Normal, 4000 kHz: ST-LINK V2J46S7 (mass storage mode),
  3.07 V, SWD-DP 0x2BA01477, device ID 0x419 rev 0x2001, STM32F42x/43x, flash 1 MBytes,
  "10 Inch LCD Version". Mode "Under Reset" and other phones/ST-LINK clones: not reported yet.
- Next: phase 6b (read sector 1 = CLI read data).
- Decision: no separate `packages/stlink_usb`. The ST-LINK/V2 protocol is pure Dart in
  `snatchpark_core/lib/src/flasher/stlink.dart` (tested with a fake ST-LINK, `test/stlink_test.dart`).
  The USB host part is small Kotlin in the Flasher app: `MainActivity.kt`, channel `snatchpark/usb`
  (open with permission, bulk write to EP 0x02, bulk read from EP 0x81, close).
- `UsbProgrammer.connect`: GET_VERSION (refuse V1/V3 and firmware < V2J22), GET_CURRENT_MODE (leave
  DFU/SWIM/debug), target voltage (refuse < 1.6 V), SWD frequency, NRST low for "Under Reset",
  enter SWD, DP ID, DBGMCU_IDCODE 0xE0042000, flash size 0x1FFF7A22, exit debug.
  Output has the CLI lines "Device ID", "Device name", "Flash size": `parseDeviceInfo` works unchanged.
- Android screen (`phone_page.dart`): Mode, kHz, Detect Board, board label, log. Other steps return
  "Not ready on Android yet" (phases 6b-6d).
- Manifest: `usb.host` feature (not required), USB_DEVICE_ATTACHED filter for VID 0x0483 PID 0x3748.
- Go/no-go test (user): install the APK from `v1.1.0-rc1`, connect ST-LINK/V2 + board by OTG,
  Detect Board on each phone and each ST-LINK (genuine and clones), modes Normal and Under Reset.
  Go = the board and the flash size are shown. Then phase 6b (read sector 1).

## Phase 3 status (2026-12-02)
- Release job (tag `v*`) takes the PySide6 packages and the `Flutter-config_generator-*` artifacts.
- Names: Flutter `SnatchPark_Mainboard_Config_Generator-<tag>-<platform>`, PySide6
  `SnatchPark_Mainboard_Config_Generator-Fallback-<tag>-<platform>`. The PySide6 Flasher keeps its name
  until phase 7 (no Flutter Flasher release before then).
- Targets: Android APK and Linux only (decisions 6 and 8). Windows later.
- Release notes: `.github/release_notes.md`. A tag with `-` makes a pre-release.
- Android SDK and JDK 17 on this PC (2026-12-02): local APK builds work.

## Phase 2 status (2026-12-02)
- Config Generator app: SD Card tab (pole list + editor with checks + preview), Internal Config tab
  (file list, base address, Generate HEX), Load/Save CSV, Export ZIP, work folder (desktop).
- Store: desktop work folder (list.csv + Config_Files, same as PySide6), phone app folder, web memory.
- macOS: no app sandbox (unsigned app needs free folder access). iOS: Files app shows the app folder.
- App names and icons on all platforms. Tests: logic + widget tests at 1400 px and 400 px.
- Not tested yet on a real phone, Windows or macOS.

## Phase 0 status
- Flutter 3.50.1 (Dart 3.14.0) in `~/development/flutter`. CI pins `FLUTTER_VERSION` in `build.yml`.
- `flutter/` is a pub workspace: `packages/snatchpark_core`, `apps/config_generator`, `apps/flasher`.
- `material_ui` package replaces `package:flutter/material.dart` (deprecated after Flutter 3.47).
- `tools/make_fixtures.py` makes `tests/fixtures` (227 files) from the bash scripts. CI runs `--check`.
- CI jobs `flutter-test` and `flutter-build` (10 builds). Artifacts `Flutter-*` are not in the Release yet.
- Local tests: core `dart test`, both app `flutter test`, `flutter analyze`, web build: pass.
  Android, Linux, Windows, macOS, iOS builds: only in CI (no Android SDK or Linux toolchain on this PC).
- CI checks that each APK has the release certificate (`flutter/android_cert_sha256.txt`).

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
| 3 | Config Generator release: APK, Linux (Windows later) | M | Packages in the GitHub Release |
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
- Release names: `SnatchPark_Mainboard_Config_Generator-Fallback-*` (from phase 3),
  `SnatchPark_Mainboard_Flasher-Fallback-*` (from phase 7), next to the Flutter packages.
- The bash scripts stay in the Fallback Config Generator package.
- Retire a Python tool only by a user decision, after one release with no Flutter bugs.

## Decisions (user, 2026-12-02)
1. No Apple Developer account.
   - iOS Config Generator: CI makes an unsigned `.ipa` (`flutter build ios --no-codesign`).
     The user installs it with Sideloadly or AltStore and a free Apple ID. A free Apple ID app stops
     after 7 days; Sideloadly/AltStore signs it again. Max 3 sideloaded apps per device.
   - iOS second way: Flutter web build of the Config Generator (zip in the release). Host it on a web
     server (for example the SnatchPark server). On the iPhone: Safari > Share > Add to Home Screen.
   - macOS: unsigned app, same `xattr` step as the PySide6 app.
2. Android: APK only, signed with our release key.
   - Key: `~/.snatchpark/android-keystore/snatchpark-release.jks` (PKCS12, RSA 4096, 10000 days,
     alias `snatchpark`). Passwords in `key.properties` in the same folder. Not in git.
   - SHA-256 of the certificate: `1D:01:C5:4A:4E:3C:19:EF:E7:8F:88:4E:B8:FA:E7:1F:19:29:1F:C6:7C:E0:0B:6B:BE:2B:D2:04:07:A4:A6:98`
   - CI: GitHub secrets `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`.
   - Keep a backup of the key folder off this PC. A lost key = phones must uninstall the app to update.
3. ST-LINK models: ST-LINK/V2 and V2 clones (USB VID 0x0483, PID 0x3748). No V2-1 or V3 for now.
   Clones can have a different MCU and old firmware: phase 6a reads the ST-LINK firmware version
   and refuses a version that is too old (same as the ST CLI).
4. Test phones: Android with USB OTG.
5. App IDs: `com.snatchpark.configgenerator`, `com.snatchpark.flasher`.
6. (2026-12-02) Build and release only Android APK, Linux and Windows. No macOS, iOS or web builds.
   Reason: no Mac for a self-hosted runner, and GitHub-hosted macOS minutes are blocked/costly.
   The app code for macOS/iOS/web stays; CI has no matrix entry for them.
7. (2026-12-02) Linux jobs run on the self-hosted runner `debian13trixie-githubrunner-ip246`, in an
   `ubuntu:22.04` container.
8. (2026-12-02) Build and release Android APK, Linux and Windows. All jobs run on self-hosted runners:
   Linux Runner 1–3 (one Debian VM, ubuntu:22.04 containers) and Windows Runner 1–2 (one Windows PC).
   Windows jobs put Git Bash, 7-Zip and the GitHub CLI first on PATH ("bash" on that PC is WSL).
