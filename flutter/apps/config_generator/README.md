# SnatchPark Mainboard Config Generator (Flutter)

Same output as the PySide6 Config Generator and the bash scripts (checked with `tests/fixtures`).

- SD Card Config tab: mainboard list -> `config-<MainboardID>.txt` (CRLF). First column "Mainboard ID"
  (old files with "Pole ID" still load). "Generate Config Files" also saves `list.csv`.
- Baylock Config tab: Baylock mainboard list -> `config-<MainboardID>.txt` with Baylock keys
  (sample: `tests/fixtures/baylock/config-11.txt`). The list is saved in `baylock_list.csv`.
  Schema: `baylockSchema` in `snatchpark_core/lib/src/sdcard_config.dart`. No server buttons.
- Internal Config tab: `config-*.txt` -> `InternalConfig-<ID>.hex` (default address 0x08004000).

## OTA server (Configs API)
Gated/ANPR configs on the OTA portal (`CONFIGS_API.md` in monarsh/Mainboard-OTA-Firmware).
- Server Settings (server button at the top): URL (default
  `https://fware.snatchpark.com/mbfirmware/api/configs-api`) and the Configs API key (`spc_...`, OTA
  portal: Settings > Configs API > New Configs API key).
- Fetch from Server: the table gets every config on the server.
- Push to Server: reads the server, compares, shows the list, then sends. New Mainboard IDs are
  added (POST). Changed rows send only the changed fields (PUT). A changed Mainboard ID of a fetched
  row renames the config. Nothing is deleted on the server. Code: `lib/server_sync.dart`,
  `snatchpark_core/lib/src/configs_api.dart`.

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
