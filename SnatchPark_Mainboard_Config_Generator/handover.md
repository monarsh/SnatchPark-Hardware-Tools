# Handover — SnatchPark Mainboard Config Generator

Date: 2026-11-30

## Reply style (user rule)
Use Simplified Technical English. Answer first, then reason, then steps. Max 15 lines.
One idea per sentence, max 20 words. Active voice. No synonyms. No intro. Do not repeat the question.
Language can be Malay, English or mixed.

## Project
Two tools for SnatchPark Gated/LPR pole mainboards. The folder is not a git repo.

1. `SnatchPark_Mainboard_Gated_LPR_Pole_SDCard_Config_Generator/`
   - Converts a CSV of poles to `config-<PoleID>.txt` files (`KEY=value`, CRLF).
   - `old/`: v4.0 bash script (MASTER_* keys, 15 columns).
   - `new/`: v5.0 bash script (BEGATE_*, LANGUAGE, SYSTEM, *_LOCATION, GATED_LOG_*; 21 columns).
   - `GUI/`: PySide6 table editor. PyInstaller spec builds the Linux binary and Windows `.exe`.
2. `SnatchPark_Mainboard_Gated_LPR_Pole_Internal_Config_Generator/`
   - PySide6 app (Single and Bulk tabs). Wraps a `config-*.txt` in Intel HEX at `0x08004000`.
   - Payload: `[CRC16-MODBUS LE][length LE][ASCII config]`. Encoder tested: correct.

## Done in this session
SD Card GUI (`GUI/SnatchPark-Mainboard-Gated-LPR-Pole-SDCard-Config-Generator.py`):
- Added `GATED_LOG_DOMAIN` (default `fware.snatchpark.com`) and `GATED_LOG_TCP_PORT` (default `5230`).
- CSV load maps columns by header name. Header can start with `#`. Old v4.0 names `Master *` map to `Begate *`.
  Missing columns get default values. No header means GUI column order.
- Default firmware domain changed from `fw.snatchpark.com` to `fware.snatchpark.com`.
- Config output uses CRLF. Key order is the same as the v5.0 script.
- "Generate" asks before it overwrites `list.csv` (Yes / No / Cancel).
- Preview and generation use one function: `build_config_lines()`.
- Original file kept as `GUI/...Generator.py.bak`. Delete it after the user accepts the changes.

Test: GUI output = v5.0 script output for all 35 poles in `new/list.csv` (CR ignored).
`dos2unix`/`unix2dos` are not installed on this PC.

Build:
- Linux binary rebuilt in `GUI/dist/` (PyInstaller 6.22.2). It starts headless with no crash.
- Windows `.exe` in `GUI/dist/` is still OLD (2026-08-20). Not rebuilt.
  Reason: no Windows Python on this PC. Install into Wine was blocked by the auto-mode permission check.

Added at project root:
- `.github/workflows/build-windows.yml`: GitHub Actions builds both `.exe` files on `windows-latest`.
  Output is in the build's Artifacts section.
- `.gitignore`: excludes `build/`, `dist/`, `*.bak`, `Thumbs.db`, `Config_Files/`, `__pycache__/`.

## Next steps
1. User makes a PRIVATE empty GitHub repo and gives the URL. CSVs contain pole IDs and server domains.
2. Run `git init`, commit, add the remote and push. Get the user's OK before the push. `gh` is not installed.
3. Get the `.exe` from Actions → Artifacts. Put it in `GUI/dist/`.
4. Test the new `.exe` on Windows: load `new/list.csv`, generate, check the log keys.

## Open problems (not fixed)
- Internal tool: duplicate IDs in Bulk overwrite the same `.hex` file. It only shows a warning.
- Internal tool: no check of payload size against the flash sector at `0x08004000`.
- Internal tool: output folder is always next to the program. The user cannot choose it.
- Internal tool reads text mode, so the HEX payload has LF, not CRLF. Confirm what the firmware expects.
- `GUI/dist/list.csv` is different from `GUI/list.csv` (poles 2006, 2007).
- `old/list.csv` uses `lprconmmk.snatchpark.com`. The newer files use `lprcontroller.snatchpark.com`.
- Folder size is 327 MB, mostly PyInstaller `build/` and `dist/` output.

## Update 2026-11-30: one GUI
The two GUIs are now one app in `SnatchPark_Mainboard_Config_Generator/GUI/`.
- `SnatchPark_Mainboard_Config_Generator.py`: main window, menu, status bar. Run this file.
- `sdcard_tab.py`: tab "SD Card Config" (was the SD Card GUI).
- `internal_tab.py`: tabs "Internal Config (Single)" and "Internal Config (Bulk)" (was the Internal GUI).
- SD Card "Generate" adds the new `config-*.txt` files to the Bulk list.
- One spec: `SnatchPark_Mainboard_Config_Generator.spec`. One CI job per OS.
- Test: 35 poles from `new/list.csv` -> 35 `.txt` (same as v5.0 script) -> 35 `.hex`.
- The old `*/GUI/` folders keep only untracked `build/`, `dist/` and `.bak` files. Delete them after the user accepts.
