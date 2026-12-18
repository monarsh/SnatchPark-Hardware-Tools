# SnatchPark Mainboard Config Generator (Flutter)

Same output as the PySide6 Config Generator and the bash scripts (checked with `tests/fixtures`).

Tabs: Gated/ANPR System (SD Card Config, Internal Config) and Baylock System (Baylock Config).

- SD Card Config tab: mainboard list -> `config-<MainboardID>.txt` (CRLF). First column "Mainboard ID"
  (old files with "Pole ID" still load). "Generate Config Files" also saves `list.csv`.
- Baylock Config tab: Baylock mainboard list -> `config-<MainboardID>.txt` with Baylock keys
  (sample: `tests/fixtures/baylock/config-11.txt`). The list is saved in `baylock_list.csv`.
  Schema: `baylockSchema` in `snatchpark_core/lib/src/sdcard_config.dart`. Server type `baylock`.
- Internal Config tab: `config-*.txt` -> `InternalConfig-<ID>.hex` (default address 0x08004000).

## OTA server (Configs API)
Gated/ANPR and Baylock configs on the OTA portal (`CONFIGS_API.md` in
monarsh/Mainboard-OTA-Firmware). Both tabs have Fetch from Server and Push to Server (server type
`gated` or `baylock`).
- Sign-in: OTA portal user account (admin or operator; no API keys since server v2.0.0-rc.11).
  An admin makes the user (Users > Add user); a new user needs no password change. One user has
  one session (server v2.0.0-rc.12): a sign-in somewhere else ends this one ("Signed in
  elsewhere"), so use a user only for the Config Generator.
- Sign In / Sign Out buttons at the top (`account` in `lib/server_sync.dart`). Fetch and Push
  work only when signed in. The session stays until Sign Out or a 401 answer; closing the app
  does not sign out (the token is saved in the app settings, `configs/session`). Any 401 answer
  signs out (no automatic sign-in) and a message says why: click Sign In again. The Sign In dialog has
  user name, password and "Remember password on this device" (saved in the app settings, plain
  text).
- Server Settings (server button at the top): server URL (default
  `https://fware.snatchpark.com/mbfirmware`). A new URL signs out.
- Fetch from Server: the table gets every config of its type on the server.
- Push to Server: reads the server, compares, shows the list, then sends. New Mainboard IDs are
  added (POST). Changed rows send only the changed fields (PUT). A changed Mainboard ID of a fetched
  row renames the config. Nothing is deleted on the server. Code: `lib/server_sync.dart`,
  `snatchpark_core/lib/src/configs_api.dart`, `snatchpark_core/lib/src/server_session.dart`.

## Where the files go
- Windows, Linux, macOS: work folder (default `Documents/SnatchPark Mainboard Config Generator`).
  Change it with the folder button. The layout is the same as the PySide6 tool: `list.csv` + `Config_Files/`.
- Android: app folder. Use the ZIP button (Export ZIP) to save `list.csv` + `Config_Files`.
- iOS: app folder, shown in the Files app (On My iPhone > SnatchPark Config). ZIP button also works.
- Web: browser memory. Use the ZIP button to save the files.

## Run and test
```
flutter run -d linux        # or windows, macos, chrome, an Android phone
flutter test
```
