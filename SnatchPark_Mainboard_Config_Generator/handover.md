# Handover — SnatchPark Mainboard Config Generator

Date: 2026-11-30
Repo: `git@github.com:monarsh/SnatchPark-Tools.git` (private), branch `main`.

## Reply style (user rule)
Use Simplified Technical English. Answer first, then reason, then steps. Max 15 lines.
One idea per sentence, max 20 words. Active voice. No synonyms. No intro. Do not repeat the question.
Language can be Malay, English or mixed.

## Layout
```
SnatchPark_Mainboard_Config_Generator/
├── GUI/                                       PySide6 app (one window, three tabs)
│   ├── SnatchPark_Mainboard_Config_Generator.py   main window, menu, status bar. Run this file.
│   ├── sdcard_tab.py                              tab "SD Card Config"
│   ├── internal_tab.py                            tabs "Internal Config (Single)" and "(Bulk)"
│   ├── SnatchPark_Mainboard_Config_Generator.spec PyInstaller spec (onefile, windowed)
│   ├── icon.ico, icon.png
│   └── list.csv                                   small sample, loaded at start in dev mode
├── Script/                                    bash scripts (+ .bat wrappers for Windows Git Bash)
│   ├── ..._SDCard_Config_Generator.sh             v5.0: list.csv -> Config_Files/config-<ID>.txt
│   ├── ..._Internal_Config_Generator.sh           Config_Files/config-*.txt -> InternalConfig-<ID>.hex
│   │                                              Options: -y (no prompts), -a ADDR, -o DIR, FILE|DIR...
│   └── list.csv                                   real pole list (35 poles)
└── handover.md
```
CI: `.github/workflows/build.yml` builds the app on `ubuntu-22.04` and `windows-latest`.
Get the binaries from the run page → Artifacts, or `gh run download <run-id>`.

## Function
- SD Card tab: pole table → `config-<PoleID>.txt` (`KEY=value`, CRLF, key order = v5.0 script).
  CSV load maps columns by header name. Header can start with `#`. v4.0 `Master *` → `Begate *`.
  "Generate" also adds the new `.txt` files to the Bulk tab.
- Internal tabs: `config-*.txt` → Intel HEX at `0x08004000`.
  Payload: `[CRC16-MODBUS LE][length LE][ASCII config]`. Output: `Config_Files/InternalConfig-<ID>.hex`.

Test: `Script/list.csv` → 35 `.txt` (same as v5.0 script, CR ignored) → 35 `.hex`.
Internal bash script output = GUI output (35 poles, plus edge cases: 64 KB boundary, no ID, CR, non-ASCII).

## Clean-up done
- Two GUIs merged into one. Two CI jobs per OS merged into one.
- Deleted: v4.0 script (`old/`), PyInstaller `build/` and `dist/`, `.bak`, `Thumbs.db`, `__pycache__`.
  The v4.0 script is still in git history (commit `0994ee5`).

## Open problems (not fixed)
- Bulk: duplicate IDs overwrite the same `.hex` file. It only shows a warning.
- No check of payload size against the flash sector at `0x08004000`.
- Internal output folder is always next to the program. The user cannot choose it.
- Internal tabs read text mode, so the HEX payload has LF, not CRLF. Confirm what the firmware expects.
- Test the Windows `.exe`: load `Script/list.csv`, generate, check the GATED_LOG keys.
