# SnatchPark Mainboard Config Generator (Flutter)

Same output as the PySide6 Config Generator and the bash scripts (checked with `tests/fixtures`).

Tabs: Gated/ANPR System (SD Card Config, Internal Config) and Baylock System (SD Card Config).

- SD Card Config tab: mainboard list -> `config-<MainboardID>.txt` (CRLF). First column "Mainboard ID"
  (old files with "Pole ID" still load). The tables start empty: Sign In downloads them from the
  OTA server. There is no automatic `list.csv` (v1.1.0-rc45). Load CSV and Save CSV import and
  export a table (`list.csv`, `baylock_list.csv`; same format as the PySide6 tool).
- Baylock System > SD Card Config tab: Baylock mainboard list -> `config-<MainboardID>.txt` with Baylock keys
  (sample: `tests/fixtures/baylock/config-11.txt`).
  Schema: `baylockSchema` in `snatchpark_core/lib/src/sdcard_config.dart`. Server type `baylock`.
- Internal Config tab: `config-*.txt` -> `InternalConfig-<ID>.hex` (default address 0x08004000).

## OTA server (Configs API)
Gated/ANPR and Baylock configs on the OTA portal (`CONFIGS_API.md` in
monarsh/Mainboard-OTA-Firmware). Both tables sync with the server (server type `gated` or
`baylock`). There are no Fetch or Push buttons.
- Sign-in: OTA portal user account (admin or operator; no API keys since server v2.0.0-rc.11).
  An admin makes the user (Users > Add user); a new user needs no password change. The sign-in
  sends `"app": "configs"` (server v2.0.0-rc.13: one session per user and app). The same user can
  be signed in on the web page and the Flasher. A sign-in on another Config Generator ends this
  one ("Signed in elsewhere").
- Sign In / Sign Out buttons at the top (`account` in `lib/server_sync.dart`). The sync works
  only when signed in. The session stays until Sign Out or a 401 answer; closing the app
  does not sign out (the token is saved in the app settings, `configs/session`). Any 401 answer
  signs out (no automatic sign-in) and a message says why: click Sign In again. The Sign In dialog has
  email (not the user name, server v3.0.0-rc.1), password and "Remember password on this
  device"; the display name of the user shows at the top (saved in the app settings, plain
  text).
- Server Settings (server button at the top): server URL (default
  `https://fware.snatchpark.com/mbfirmware`). A new URL signs out.
- Sync (`TableSync` in `lib/server_sync.dart`, one for each table):
  - Download: at Sign In (also with the saved session at the start) and at Sync Now, the table
    gets every config of its type on the server. Changes made while signed out go first.
  - Timed download: every 5 seconds while signed in. The table changes only when the server
    data differs. It skips while your changes wait to be sent or rows were not sent.
  - Send: 2 seconds after each change (edit, Add Row, Duplicate, Remove Selected, Clear All,
    Load CSV), the sync reads the server and sends the difference. New Mainboard IDs: POST.
    Changed rows: PUT with only the fields you changed since the last download or send
    (`ConfigTable.serverBase`), so a change of another user to another field stays. CSV rows
    and new rows with an ID on the server send every field that differs. A changed Mainboard ID of a server row renames
    the config. A removed server row is deleted (DELETE; Remove Selected and Clear All ask first).
  - Rows with problems (bad value, duplicate ID, ID not 1 to 6 digits) are not sent. The sync
    line under the toolbar says so; Details lists them.
  - Load CSV does not delete server configs that are not in the file.
  - Sync Now: send, then download (only when every row was sent).
  - Code: `lib/server_sync.dart`,
  `snatchpark_core/lib/src/configs_api.dart`, `snatchpark_core/lib/src/server_session.dart`.

## Self-update
At each start (saved session) or after Sign In, the app asks the OTA server for a newer
version (`GET /api/configs-api/update`, server v2.0.0-rc.20; Tools page). A dialog offers it.
Update downloads it (SHA-256 checked). Windows, Linux, macOS: the app closes, a script copies
the new files over the program folder (Config_Files stays) and starts the new version.
A program folder with the package name (`SnatchPark_Mainboard_Config_Generator-v<old>-<platform>`)
is renamed to the new version (`renamedFolder` in `app_update_io.dart`).
Android: the package installer opens the APK. Code: `lib/self_update.dart` (the same file is in
the Flasher), `snatchpark_core/lib/app_update_io.dart`, `snatchpark_core/lib/src/app_update.dart`.

## Where the files go
- Windows, Linux, macOS: work folder (default `Documents/SnatchPark Mainboard Config Generator`).
  Change it with the folder button. It holds `Config_Files/`. A new folder does not change the tables.
- Android: app folder. Use the ZIP button (Export ZIP) to save the tables (`list.csv`,
  `baylock_list.csv`) + `Config_Files`.
- iOS: app folder, shown in the Files app (On My iPhone > SnatchPark Config). ZIP button also works.
- Web: browser memory. Use the ZIP button to save the files.

## Run and test
```
flutter run -d linux        # or windows, macos, chrome, an Android phone
flutter test
```
