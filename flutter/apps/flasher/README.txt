SnatchPark Mainboard Flasher
============================

Flashes the SnatchPark mainboard (STM32F407 / STM32F427) with an ST-LINK (SWD).
The package has STM32_Programmer_CLI in the STM32CubeProgrammer folder.
You do not need to install STM32CubeProgrammer.


Flash map (default addresses)
-----------------------------
  Bootloader       0x08000000   16 KB   sector 0
  Internal Config  0x08004000   16 KB   sector 1    (never erased)
  Update           0x08008000  352 KB   sectors 2-6
  Application      0x08060000  640 KB   sectors 7-11

Sector 1 has the internal config and the application metadata:
  0x08004000  config CRC16 (2 bytes, LE)        = Internal Config address - 4
  0x08004002  config size (2 bytes, LE)         = Internal Config address - 2
  0x08004004  config text (LF line ends)        = Internal Config address (editable)
  0x08005000  application CRC16 (2 bytes, LE)  CRC-16/Modbus of the exact .bin
  0x08005002  application size (4 bytes, LE)
  0x08005006  application version (15 bytes, text with a null at the end)
An erase removes the full sector. So the flasher reads sector 1, changes only the
selected part, erases sector 1 and writes the full 16 KB back. The other part stays.
Before the erase, the flasher checks the config CRC in the sector 1 read. If it is bad,
it reads again. A good second read is used. The same bad data in 2 reads is the data on
the board: the flash continues. 2 different bad reads: the flash stops, nothing is written.
The sector 1 read and write files go to the Backups folder next to the program.
The flasher deletes the Backups folder when you exit. If the last flash or erase
failed, it asks first, so you can keep the backup to restore sector 1.

The Internal Config address is editable (default 0x08004004). It must be a
multiple of 4, inside sector 1, and not on the metadata (0x08005000-0x08005014).
The config area ends at the metadata, or at the sector end if the config is
after the metadata. An InternalConfig-<ID>.hex must start at the address - 4.

You can change the start address of each region. Each region ends where the
next one starts. A start address must be a sector start. "Default Setting"
sets the values above (and 0x08004004 for the Internal Config) again. It ticks
Bootloader, Update and Application, and unticks Internal Config. Each region erases only its own sectors.


Use
---
Windows: double-click SnatchPark_Mainboard_Flasher.exe
Linux:   ./SnatchPark_Mainboard_Flasher  (needs GTK 3)
macOS:   double-click "SnatchPark Mainboard Flasher.app"
         (first time: see "macOS first start" below)

1. Connect the ST-LINK to the mainboard SWD port. Power the board.
2. Click "Detect Board". When the flasher starts, no files are selected.
   Detect Board sets Board from the MCU and selects the downloaded files
   (see "Firmware store" below):
     V<version>_Bootloader_<file name part>.<hex|bin>
     V<version>_Update_<file name part>.<hex|bin>
     V<version>_Application_<file name part>.<hex|bin>
   Each region has a drop-down list with all versions in the folder, highest
   version first. The highest version is selected. Select another version in
   the list if you need it.
   If "Detect Board" fails, set Mode to "Under Reset" and try again.
3. Select System (Gated/ANPR or Baylock). It selects the Application file:
     V<version>_Application_GatedANPR_<file name part>  (also the old name
     V<version>_Application_<file name part>)
     V<version>_Application_Baylock_<file name part>
   Select Format (HEX or BIN). The files change to the new format.
   You can also select other files with "Browse...".
4. Untick the regions that you do not want to flash.
   Internal Config: select InternalConfig-<ID>.hex in the drop-down list.
   The list shows the downloaded internal configs (from "Download Firmwares"). Nothing is selected at start. "Browse..." selects
   another config-<ID>.txt or InternalConfig-<ID>.hex (from the Config Generator).
   Application: the version comes from the file name (V7.1.2_... -> 7.1.2).
   The flasher always writes the CRC16, size and version at 0x08005000 with
   the Application. A file name with no version cannot be flashed.
5. Click "Flash Selected Regions".

The release package has no firmware files. Click "Sign In" (top right), then
"Download Firmwares" (it needs an OTA portal user account).

Firmware store: the downloaded files are encrypted (AES-256) in a hidden
folder of the user, not next to the program:
  Windows  %LOCALAPPDATA%\SnatchPark\Flasher\FirmwareFiles
  Linux    ~/.local/share/SnatchPark/Flasher/FirmwareFiles
  macOS    ~/Library/Application Support/SnatchPark/Flasher/FirmwareFiles
Each file is <name>.spf. Only the Flasher on the same PC opens them: a copy on
another PC does not open. For a flash, the Flasher writes plain copies to a
temporary folder for STM32_Programmer_CLI and deletes them after the flash.
"Browse..." still selects any .hex or .bin file (not encrypted).

Download Firmwares: downloads the firmware files from the SnatchPark server
(https://fware.snatchpark.com/mbfirmware) and the internal config of every mainboard
(InternalConfig-<ID>.hex only, no .txt; Gated/ANPR and Baylock) into the firmware store.
Each config is checked with its CRC16.
Sign In / Sign Out (buttons at the top right): the Flasher signs in with an OTA
portal user account (no API keys since the server v2.0.0-rc.11). Enter the email
of the user, not the user name (server v3.0.0-rc.1). The display name of the user
shows next to the Sign Out button. "Download Firmwares" works only when signed in.
Sign In also starts "Download Firmwares" by itself, so the store has the server state.
A downloaded internal config whose Mainboard ID is no longer on the server is deleted
at each download (and it is no longer selected).
The Flasher stays signed in until Sign Out or until the server ends the session
(HTTP 401, for example after 30 minutes with no call; a dialog and the log say
why: click Sign In again). Closing the Flasher does not sign out: the session token is saved
in the program settings and the next start is still signed in.
Self-update: at each start (with the saved session) or after Sign In, the program
asks the OTA server (Tools page) for a newer version of itself. If there is one, a
dialog offers it. Update downloads it (SHA-256 checked), closes the program, copies
the new files over the program folder (your files stay) and starts the new version.
A program folder with the package name gets the new version in its name, for
example SnatchPark_Mainboard_Flasher-v1.1.0-rc49-Windows becomes ...-v1.1.0-rc50-Windows.
Android: the Android installer opens (allow "Install unknown apps" for the app once).
If the program folder cannot be written, download the new version from the Tools
page of the OTA portal.
Internal Config shows only the configs of the selected System (Gated/ANPR or
Baylock). Download Firmwares keeps them in FirmwareFiles/InternalConfigs/gated and
FirmwareFiles/InternalConfigs/baylock.
Each sign-out (the Sign Out button, or HTTP 401 from the server) deletes all
downloaded firmwares and internal configs. Sign In and Download Firmwares to get
them again. Files selected with "Browse..." are not deleted.
  - An admin makes the user on the OTA portal: Users > Add user, role operator.
    A new user can be used at once (no password change).
  - One session per user and app: the Flasher signs in as the "flasher" app. The
    same user can be signed in on the web page and the Config Generator at the
    same time. When the same user signs in on another Flasher, the download stops
    with "this user signed in on another copy of this program". So make one user
    for each flasher PC or phone, and do not use a person's account.
  - "Remember password on this computer" saves the password in the program
    settings (plain text), so the Sign In dialog has it. A wrong password is
    not saved.
Change the server URL with the Server Settings button (a new URL signs out).
The Default button sets the URL above again.
  - Files keep the server file name. A file with the same name is overwritten.
  - Firmwares: the 5 newest versions of Bootloader, Update and Application
    for each board (and system). Older firmware files are deleted from the
    store, but only if all downloads passed.
  - Internal configs: all.
  - A file that is already the same (SHA-256) is not downloaded again.
  - Each file is checked with its SHA-256 and CRC16 before it is saved.
  - The server data of each file (type, version, display) goes into
    firmware_index.json (encrypted too). So a server file with any name shows
    in the correct list, with its version.
  - After Detect Board, the lists show the new files.
  - A FirmwareFiles folder next to the program (before v1.1.0-rc4) is not used.
    Download the firmwares again, then delete that folder.

Erase Chip: erases all sectors (Bootloader, Internal Config, metadata, Update,
Application). Sector 1 is read to the Backups folder first. The board does not
start until you flash it again.

10 Inch LCD Version: the Internal Config row is off. This board reads its
config from the SD card. The application metadata is still written.

File checks:
  .hex: all data must be inside the region.
  .bin: written at the region start. The reset vector must be inside the region.
  A file for STM32F407 cannot go to an STM32F427 board (and the other way).

Boards:
  4 Inch LCD Version    STM32F407ZGT (ID 0x413)   file name part STM32F407ZGT_4InchLCD
  10 Inch LCD Version   STM32F427IGT (ID 0x419)   file name part STM32F427IGT_10InchLCD

Keep the STM32CubeProgrammer folder next to the program.
macOS: STM32CubeProgrammer and Backups are next to the .app.


macOS first start (one time)
----------------------------
The program is not signed by Apple. macOS blocks it, or runs it from a
temporary copy that does not see the files next to it. After you unzip:
  1. Open Terminal.
  2. Type: xattr -dr com.apple.quarantine  (with a space at the end)
  3. Drag the unzipped folder into the Terminal window. Press Enter.
  4. Double-click the .app.
Use the package for your Mac: AppleSilicon = M1 or newer, Intel = older Macs.


ST-LINK driver
--------------
Windows: if Windows does not find the ST-LINK, install the ST-LINK USB driver
         (STSW-LINK009 from st.com).
Linux:   to use the ST-LINK without sudo, copy the USB rules one time:
           sudo cp STM32CubeProgrammer/Drivers/rules/*.rules /etc/udev/rules.d/
           sudo udevadm control --reload-rules
         Then plug the ST-LINK in again.
macOS:   no driver. If an Apple Silicon Mac asks to install Rosetta, click Install.


License
-------
STM32_Programmer_CLI is (c) STMicroelectronics, license SLA0048.
See STM32CubeProgrammer/LICENSE_STM32CubeProgrammer.txt.
Use it only with STMicroelectronics devices.
