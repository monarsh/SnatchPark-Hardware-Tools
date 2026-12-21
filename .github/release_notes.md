## Self-update (Config Generator and Flasher)
From this version on, both programs update themselves: at each start (or after Sign In) they ask the OTA server Tools page for a newer version and offer it. Update downloads it, closes the program, installs it and starts the new version (Android: the installer opens). A program folder with the package name gets the new version in its name. Install this version by hand one time.

## Config Generator (Flutter)
Files: `SnatchPark_Mainboard_Config_Generator-{TAG}-<platform>`

| Platform | File | Install |
|---|---|---|
| Android | `-Android.apk` | Open the APK on the phone. Allow "Install unknown apps" for your browser or file manager. |
| Windows | `-Windows.zip` | Unzip. Run `SnatchPark_Mainboard_Config_Generator.exe`. |
| Linux | `-Linux.tar.gz` | Untar. Run `./SnatchPark_Mainboard_Config_Generator`. Needs GTK 3. |
| macOS | `-macOS.zip` | Unzip (Apple Silicon and Intel). Run `xattr -dr com.apple.quarantine` on the .app, then double-click it. Not signed by Apple. Not tested on a Mac yet. |

- Windows, Linux and macOS: `Config_Files` is in the program folder (macOS: next to the .app). Change the folder with the folder button.
- The tables start empty. Sign In downloads them from the OTA server. Load CSV and Save CSV import and export a table (`list.csv`, `baylock_list.csv`).
- OTA server sync: click Sign In at the top and enter the email and password of the OTA portal user (admin or operator; the user name does not work, OTA server v3.0.0 or newer). The display name of the user shows at the top. Sign In downloads the configs from the OTA portal (Gated/ANPR System tab: SD Card Config; Baylock System tab: SD Card Config). Each change (edit, add, remove, Load CSV) goes to the server 2 seconds later. Only the fields you changed are sent, so changes of other users to other fields stay. A removed row is deleted on the server. Rows with problems are not sent: the sync line under the toolbar shows them. Every 5 seconds the table downloads again, so changes from other users show (not while your changes wait to be sent). Sync Now sends and downloads at once.
- Tabs: Gated/ANPR System (SD Card Config, Internal Config) and Baylock System (SD Card Config).
- The first column is "Mainboard ID" (old CSV files with "Pole ID" still load).
- Baylock System > SD Card Config tab: Baylock mainboard list -> `config-<ID>.txt` with Baylock keys.
- Phone: the default save folder is in the app. Select another folder (for example in Documents) with the folder button. The ZIP button gives the tables (`list.csv`, `baylock_list.csv`) and `Config_Files`.

## Flasher (desktop)
Files: `SnatchPark_Mainboard_Flasher-{TAG}-<platform>`

Each package has the Flasher, STM32_Programmer_CLI and README.txt. You do not need to install STM32CubeProgrammer.
Tested on a real board on Windows and Linux (flash, erase, recovery, log).
- Windows: unzip. Run `SnatchPark_Mainboard_Flasher.exe`.
- Linux: untar. Run `./SnatchPark_Mainboard_Flasher`. Needs GTK 3 and the ST-LINK udev rule (see README.txt).
- macOS: use `-macOS-AppleSilicon` (M1 or newer) or `-macOS-Intel`. Unzip. Run `xattr -dr com.apple.quarantine` on the folder (see "macOS first start" in README.txt), then double-click `SnatchPark Mainboard Flasher.app`. Not tested on a Mac yet.
- First use: click "Sign In" at the top (email and password of the OTA portal user, not the user name; OTA server v3.0.0 or newer), then "Download Firmwares". It gets the 5 newest versions of Bootloader, Update and Application for each board, and all internal configs (Gated/ANPR and Baylock). Older firmware files are deleted, and internal configs that are no longer on the server. Sign In starts the download by itself. The files are stored encrypted in a hidden folder of the user (see "Firmware store" in README.txt). Sign Out (or a server sign-out) deletes all downloaded files. "Browse..." still selects any file.
- `STM32CubeProgrammer` and `Backups` are in the program folder (macOS: next to the .app).

## Flasher (Android)
File: `SnatchPark_Mainboard_Flasher-{TAG}-Android.apk`

Flashes the mainboard from a phone with an ST-LINK/V2 and a USB OTG cable. No PC and no STM32_Programmer_CLI.
Tested on the 4 Inch (STM32F407) and 10 Inch (STM32F42x) boards.
- Install: open the APK on the phone. Allow "Install unknown apps" for your browser or file manager.
- Connect the ST-LINK/V2 with a USB OTG cable. Allow USB access when Android asks.
- First use: click "Sign In" at the top (email and password of the OTA portal user, not the user name; OTA server v3.0.0 or newer), then "Download Firmwares". It gets the 5 newest versions of Bootloader, Update and Application for each board, and all internal configs (Gated/ANPR and Baylock). Older firmware files are deleted, and internal configs that are no longer on the server. Sign In starts the download by itself. The files are stored encrypted in the app. Sign Out (or a server sign-out) deletes all downloaded files.
- Then: Detect Board, select the regions, Flash Selected Regions. Erase Chip erases the full flash.
- The board needs its own power (2.7 V or more). Use mode Under Reset if Normal cannot connect.
- If the flash stops (cable out, power off), the log says why. Fix the cause and flash again.
- Files: `Android/data/com.snatchpark.flasher/files` (sector 1 backups in `backups`, saved logs in `Logs`).
  Save Log opens the share menu. The tool button at the top opens the ST-LINK tests.
