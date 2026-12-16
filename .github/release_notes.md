## Config Generator (Flutter)
Files: `SnatchPark_Mainboard_Config_Generator-{TAG}-<platform>`

| Platform | File | Install |
|---|---|---|
| Android | `-Android.apk` | Open the APK on the phone. Allow "Install unknown apps" for your browser or file manager. |
| Windows | `-Windows.zip` | Unzip. Run `SnatchPark_Mainboard_Config_Generator.exe`. |
| Linux | `-Linux.tar.gz` | Untar. Run `./SnatchPark_Mainboard_Config_Generator`. Needs GTK 3. |

- Windows and Linux: `list.csv` and `Config_Files` are in the program folder. Load another CSV with Load CSV. Change the folder with the folder button.
- Phone: the default save folder is in the app. Select another folder (for example in Documents) with the folder button. The ZIP button gives `list.csv` and `Config_Files`.

## Config Generator Fallback (PySide6 + bash scripts)
Files: `SnatchPark_Mainboard_Config_Generator-Fallback-{TAG}-<platform>`

Use it if the Flutter app fails. Each package has the GUI and the bash scripts. See README.txt.
- Windows: unzip. Run the .exe (GUI) or the .bat files (need Git Bash).
- Linux: untar. Run `./SnatchPark_Mainboard_Config_Generator` (GUI) or the .sh files.

## Flasher (PySide6)
Files: `SnatchPark_Mainboard_Flasher-{TAG}-<platform>`

Each package has the flasher and STM32_Programmer_CLI. You do not need to install STM32CubeProgrammer.
- Windows: unzip. Run the .exe.
- Linux: untar. Run `./SnatchPark_Mainboard_Flasher`. See README.txt for the ST-LINK udev rule.
- macOS: use `-macOS-AppleSilicon` (M1 or newer) or `-macOS-Intel`. Unzip. Double-click `SnatchPark_Mainboard_Flasher.app`.
  The app is not signed by Apple. First start: see "macOS first start" in README.txt (`xattr -dr com.apple.quarantine`).
  Not tested on a Mac yet.
- No firmware files in the package. Click "Download Firmwares" first: it gets the firmwares (the 5 newest versions of Bootloader, Update and Application for each board; older ones are deleted from the store) and all internal config HEX files from the OTA server (API key needed). They are stored encrypted in a hidden folder of the user (see "Firmware store" in README.txt). "Browse..." still selects any file.

## Flasher (Flutter, desktop) — test build
Files: `SnatchPark_Mainboard_Flasher_Flutter-{TAG}-<platform>`

Same flash flow as the PySide6 Flasher, with the same STM32_Programmer_CLI in the package. Not tested on a real board yet: use the PySide6 Flasher for production.
- Windows: unzip. Run `SnatchPark_Mainboard_Flasher.exe`.
- Linux: untar. Run `./SnatchPark_Mainboard_Flasher`. Needs GTK 3 and the ST-LINK udev rule (see the PySide6 Flasher README.txt).
- macOS: use `-macOS-AppleSilicon` or `-macOS-Intel` (the app is the same, the CLI differs). Unzip. Run `xattr -dr com.apple.quarantine` on the folder, then double-click `SnatchPark Mainboard Flasher.app`. Not tested on a Mac yet.
- `STM32CubeProgrammer` and `Backups` are in the program folder (macOS: next to the .app). Downloaded files: the same encrypted store as the PySide6 Flasher.

## Flasher (Flutter, Android)
File: `SnatchPark_Mainboard_Flasher_Flutter-{TAG}-Android.apk`

Flashes the mainboard from a phone with an ST-LINK/V2 and a USB OTG cable. No PC and no STM32_Programmer_CLI.
Tested on the 4 Inch (STM32F407) and 10 Inch (STM32F42x) boards.
- Install: open the APK on the phone. Allow "Install unknown apps" for your browser or file manager.
- Connect the ST-LINK/V2 with a USB OTG cable. Allow USB access when Android asks.
- First use: click "Download Firmwares" (API key needed). It gets the 5 newest versions of Bootloader, Update and Application for each board, and all internal configs. Older firmware files are deleted. The files are stored encrypted in the app.
- Then: Detect Board, select the regions, Flash Selected Regions. Erase Chip erases the full flash.
- The board needs its own power (2.7 V or more). Use mode Under Reset if Normal cannot connect.
- If the flash stops (cable out, power off), the log says why. Fix the cause and flash again.
- Files: `Android/data/com.snatchpark.flasher/files` (sector 1 backups in `backups`, saved logs in `Logs`).
  Save Log opens the share menu. The tool button at the top opens the ST-LINK tests.
