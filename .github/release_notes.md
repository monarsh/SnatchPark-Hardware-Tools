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
- `FirmwareFiles` is empty. Click "Download Firmwares" first: it gets the firmwares and the internal config HEX files from the OTA server (API key needed).
