# SnatchPark Mainboard Config Generator (Flutter)

Same output as the PySide6 Config Generator and the bash scripts (checked with `tests/fixtures`).

- SD Card Config tab: pole list -> `config-<PoleID>.txt` (CRLF). "Generate Config Files" also saves `list.csv`.
- Internal Config tab: `config-*.txt` -> `InternalConfig-<ID>.hex` (default address 0x08004000).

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
