## Config Generator (Flutter)
Files: `SnatchPark_Mainboard_Config_Generator-{TAG}-<platform>`

| Platform | File | Install |
|---|---|---|
| Android | `-Android.apk` | Open the APK on the phone. Allow "Install unknown apps" for your browser or file manager. |
| iPhone / iPad | `-iOS-unsigned.ipa` | Install with Sideloadly or AltStore and your Apple ID. A free Apple ID must install it again after 7 days. |
| Web | `-Web.zip` | Unzip to the root folder of a web server. Open the page in any browser, also on iPhone. |
| Windows | `-Windows.zip` | Unzip. Run `SnatchPark_Config_Generator.exe`. |
| Linux | `-Linux.tar.gz` | Untar. Run `./SnatchPark_Config_Generator`. Needs GTK 3. |
| macOS | `-macOS.zip` | One app for Apple Silicon and Intel. Unzip. In Terminal run `xattr -dr com.apple.quarantine <app>`. Then open the app. |

- Desktop: the work folder holds `list.csv` and `Config_Files`. Change it with the folder button.
- Phone and web: the files stay in the app. Use the ZIP button to get `list.csv` and `Config_Files`.

## Config Generator Fallback (PySide6 + bash scripts)
Files: `SnatchPark_Mainboard_Config_Generator-Fallback-{TAG}-<platform>`

Use it if the Flutter app fails. Each package has the GUI and the bash scripts. See README.txt.
- Windows: unzip. Run the .exe (GUI) or the .bat files (need Git Bash).
- Linux: untar. Run `./SnatchPark_Mainboard_Config_Generator` (GUI) or the .sh files.
- macOS: AppleSilicon = M1 or newer, Intel = older Macs. Unzip. Run `xattr -dr com.apple.quarantine <folder>`. Open the .app.

## Flasher (PySide6)
Files: `SnatchPark_Mainboard_Flasher-{TAG}-<platform>`

Each package has the flasher and STM32_Programmer_CLI. You do not need to install STM32CubeProgrammer.
- Windows: unzip. Run the .exe.
- Linux: untar. Run `./SnatchPark_Mainboard_Flasher`. See README.txt for the ST-LINK udev rule.
- macOS: AppleSilicon or Intel. Unzip. Run `xattr -dr com.apple.quarantine <folder>`. Open the .app.
