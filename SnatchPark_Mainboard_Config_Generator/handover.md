# Handover — SnatchPark Mainboard Config Generator

**2026-12-16 (v1.1.0-rc16): the PySide6 GUI is removed (user: "remove pyside6 version"). This folder
keeps only the bash/.bat scripts, `list.csv` and `README.txt` (user: "Keep the scripts"). They are the
reference for the Flutter Config Generator fixtures (`tools/make_fixtures.py`). No release package.
The GUI is in the Flutter app `flutter/apps/config_generator`. The text below is history.**

Date: 2026-12-01, updated 2026-12-02 (Flutter phase 3).
Repo: `git@github.com:monarsh/SnatchPark-Hardware-Tools.git` (private), branch `main`.
Local folder: `~/SnatchPark/SnatchPark RnD/Codes/SnatchPark Hardware Tools` (renamed from `SnatchPark Tools`).
Other tool in this repo: `../SnatchPark_Mainboard_Flasher` (see its `handover.md`).
SSH key: `~/.ssh/git.pem`. `gh` is in `~/.local/bin` (logged in as monarsh).
Commit author (this repo only): Muhammad Hafiz Bin Mastro <hafiz@snatchpark.com>.

## Reply style (user rule)
Use Simplified Technical English. Answer first, then reason, then steps. Max 15 lines.
One idea per sentence, max 20 words. Active voice. No synonyms. No intro. Do not repeat the question.
Language can be Malay, English or mixed.

## Layout
One flat folder. No `GUI/` or `Script/` folder. The GUI and the scripts share one `list.csv`.
```
SnatchPark_Mainboard_Config_Generator/
├── SnatchPark_Mainboard_Config_Generator.py   GUI main window, File menu, status bar. Run this file.
├── sdcard_tab.py                              GUI tab "SD Card Config"
├── internal_tab.py                            GUI tab "Internal Config" (one or many files)
├── SnatchPark_Mainboard_Config_Generator.spec PyInstaller spec (onefile, windowed)
├── icon.ico, icon.png
├── ..._SDCard_Config_Generator.sh / .bat      v6.0: list.csv -> Config_Files/config-<ID>.txt
├── ..._Internal_Config_Generator.sh / .bat    v1.0: Config_Files/config-*.txt -> InternalConfig-<ID>.hex
├── README.txt                                 user guide, goes in the release package
├── list.csv                                   pole list (header + 4 poles, CRLF, no note lines)
└── handover.md
```
`Config_Files/`, `build/`, `dist/`, `package/`, `__pycache__/` are output folders. `.gitignore` ignores them.

## Build (CI)
- `.github/workflows/build.yml`: jobs `build` (this tool), `flasher`, `release`. Each tool job runs on
  `ubuntu-22.04` and `windows-latest`.
- Working directory: `SnatchPark_Mainboard_Config_Generator`. PySide6 6.11.2, PyInstaller 6.22.2.
- Artifact: `SnatchPark_Mainboard_Config_Generator-<OS>`. Get it with `gh run download <run-id>`.
- The `.spec` does not include `list.csv`. The program loads `list.csv` from its run folder.
- Each build makes one package: binary + `.sh` + `.bat` + `list.csv` + `README.txt`.
  Windows: `.zip`. Linux: `.tar.gz` (keeps the run permission).
- Release: push a tag `v*` (for example `git tag v1.0.1 && git push origin v1.0.1`).
  A tag with `-` (for example `v0.3.0-rc1`) makes a pre-release. Notes: `.github/release_notes.md`.
- Tag build (2026-12-03): job `draft` makes a draft release first. Each build job uploads its package
  to it with `gh release upload` (release files do not use the Actions artifact quota, which was full
  at 4.3 GB). Job `release` publishes the draft only when all builds pass; else it stays a draft.
  Linux jobs also save every package to `/home/user/ci-artifacts/<branch|tag>/<run>-<sha7>/` on the
  Linux runner VM (container volume `/ci-artifacts`, newest 10 runs per branch, owner uid 1000).
  Windows jobs are on another network: they upload to the private draft release `ci-windows-relay`
  (asset prefix <run id>--); job `relay-windows` downloads them into the same VM folder and deletes
  them from the draft. (The SSH key and secret CI_ARTIFACTS_SSH_KEY were deleted 2026-12-03.)
  No GitHub artifacts are used now.
- Release files:
  - Flutter Config Generator: `SnatchPark_Mainboard_Config_Generator-<tag>-<Android.apk|Linux.tar.gz>`.
  - Targets: Android APK, Linux, Windows (user decision 2026-12-02). No macOS, iOS or web.
  - All jobs on self-hosted runners; GitHub billing does not block them.
    User rule (2026-12-03): never use GitHub-hosted runners. Ask the user first if one is needed.
    Linux Runner 1–3: one Debian 13 VM (no sudo), jobs in `ubuntu:22.04` containers (root, glibc 2.35).
    Windows Runner 1–2: one Windows PC (12 cores, VS Community 2026). First step "Windows tools on PATH"
    adds Git Bash, 7-Zip and GitHub CLI (the runner `.path` file has the old PATH; `bash` there is WSL).
  - `v0.3.0-rc4` pre-release (7 files: Android, Linux, Windows) passed 2026-12-03, run 47026174333.
    rc1–rc3 were deleted. Old artifacts (4.3 GB) were deleted 2026-12-03 (quota was full).
  - This PySide6 tool as fallback: `SnatchPark_Mainboard_Config_Generator-Fallback-<tag>-<label>`.
  - PySide6 Flasher: `SnatchPark_Mainboard_Flasher-<tag>-<label>`.
- Phase 3 release is not tested yet (Actions blocked by GitHub billing, 2026-12-02).
  Test plan: push `v0.3.0-rc1`, check the pre-release, then delete it and the tag.
- Current release: v1.0.0, rebuilt on each user request (delete release + tag, tag again, push tag):
  `gh release delete v1.0.0 --yes --cleanup-tag && git tag -f v1.0.0 && git push origin v1.0.0`.
- `.gitattributes`: `.sh` LF, `.bat` CRLF, `.csv` not changed. Without it, the Windows build had CRLF `.sh`.

## Flutter apps (added 2026-12-02)
- Plan and phase status: `../PLAN_Flutter.md`. Phases 0–2 done, phase 3 pushed (fc16712), not tested.
- Code: `../flutter/` (pub workspace: `packages/snatchpark_core`, `apps/config_generator`, `apps/flasher`).
- This PC: Flutter `~/development/flutter/bin` (not on PATH), Android SDK `~/Android/Sdk`,
  JDK 17 `~/development/jdk-17` (system Java 21 has no `javac`). `flutter config` knows both.
  Local `flutter build apk --release` works and signs with the release key.
- Release key: `~/.snatchpark/android-keystore/` (user must back it up off this PC). CI secrets:
  `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`.
- CI run 46799760544: all Flutter jobs pass (10 builds + tests). Only the macOS PySide6 Flasher jobs fail
  (no macOS CLI bundle, see the Flasher handover).

## macOS (2026-12-02: removed from CI by user decision; code kept, not tested on a Mac)
- CI matrix: `macos-15` (Apple Silicon, label `macOS-AppleSilicon`) and `macos-15-intel` (`macOS-Intel`).
  Linux/Windows labels stay `Linux`/`Windows`, so their package names do not change.
- The `.spec` builds a `.app` (onedir + BUNDLE) on macOS. Other OS: onefile as before. Pillow makes the `.icns`.
- Package: `.app` + `list.csv` + `README.txt` + `.sh` (no `.bat`), zipped with `ditto`.
- Finder starts a `.app` in `/`. `main()` changes the current folder to the folder that holds the `.app`.
- App Translocation (quarantine flag): the GUI shows a warning with the `xattr -dr com.apple.quarantine` step.
- The `.sh` scripts need bash 4. On bash 3.2 they run `/opt/homebrew/bin/bash` or `/usr/local/bin/bash`, else stop.
- Not signed or notarized (no Apple Developer account). README tells the user to run `xattr`.

## Version
- Window title and the header (logo + title + version) show `v<version>` in both tools.
- CI step "Set version" writes `_version.py` before PyInstaller: tag `v1.0.0` -> `VERSION = "1.0.0"`,
  other builds -> `dev-<sha7>`. `_version.py` is in `.gitignore`. A local run shows "dev".

## Function
- SD Card tab: pole table → `config-<PoleID>.txt` (`KEY=value`, CRLF, key order = v5.0 script).
  CSV load maps columns by header name. Header can start with `#`. v4.0 `Master *` → `Begate *`.
  Loads `list.csv` at start. On a tab click, it loads `list.csv` again only if the file changed on disk.
  "Generate Config Files" saves the table to `list.csv` (overwrite, no question), then writes the `.txt` files.
  The new `.txt` files also go to the Internal Config tab.
- Both tabs use one folder: the SD Card tab "Output Directory" (default `<current folder>/Config_Files`).
  Internal Config loads `config-*.txt` from it at start and on each tab click (adds new files,
  reads changed files again, removes deleted files). It writes `.hex` files to the same folder.
- Internal Config tab: `config-*.txt` → Intel HEX at `0x08004000`. 32-byte records, ELA record when needed.
  Payload: `[CRC16-MODBUS LE][length LE][ASCII config, LF]`. Output: `<Output Directory>/InternalConfig-<ID>.hex`.

## Bash scripts
Run on Linux, or on Windows with Git Bash. The `.bat` finds Git Bash (not WSL bash) and passes all arguments.
- SD Card v6.0: `./..._SDCard_Config_Generator.sh [-y] [-x] [-o DIR] [CSV]`
  - CSV default: `list.csv` in the current folder, then in the script folder.
  - Columns by header name (any order, `#` allowed, `Master *` aliases). No header = GUI order.
  - Missing columns get the GUI defaults. Rows with no Mainboard ID are skipped (header "Mainboard ID"; old "Pole ID" is an alias since v1.1.0-rc28).
  - Writes CRLF itself. No `dos2unix`/`unix2dos`. The input CSV is not changed.
  - Warns on bad values (GUI drop-down lists, IP, port 0-65535), duplicate IDs, unknown columns.
  - `-x` runs the Internal script on the new `.txt` files only.
- Internal v1.0: `./..._Internal_Config_Generator.sh [-y] [-a ADDR] [-o DIR] [FILE|DIR ...]`
  - Default input and output: `Config_Files`. Refuses non-ASCII. Warns on duplicate IDs.

## Tests done
- SD script output = GUI output = v5.0 output (CRLF) for the old 35-pole `list.csv` (git `20000b1`).
- SD script edge cases = GUI: column order, missing columns, aliases, no header, duplicates, bad values.
- Internal script output = GUI output (35 poles, 64 KB boundary, no ID, lone CR, unsafe ID, non-ASCII).
- GUI starts from the flat folder and loads 35 rows (offscreen test).

## History
- Generate menu removed. Each tab has its own "Generate Config Files" button.
- Buttons: "Add Row", "Remove Selected", "Clear All" (both tabs).
- SD Card table columns fit the full bold header text.
- Internal Config used the program folder. Now it uses the SD Card Output Directory.
- "Internal Config (Single)" tab removed. "(Bulk)" tab renamed to "Internal Config".
- v5.0 bug: it needed `unix2dos`. With no `unix2dos`, it wrote LF files and gave no error.
- v5.0 bug: it ran `dos2unix *.csv` and changed the user's CSV files.
- v4.0 script and old layout are in git history (commit `0994ee5`).

## Open problems (not fixed)
- Internal Config tab: duplicate IDs overwrite the same `.hex` file. It only shows a warning.
- No check of payload size against the flash sector at `0x08004000`.
- HEX payload has LF, not CRLF. Confirm what the firmware expects.
- Test the Windows `.exe`: load `list.csv`, generate, check the GATED_LOG keys, run Internal Config "Generate Config Files".
- GitHub Actions blocked (billing / spending limit, 2026-12-02). The user must fix it in GitHub settings.
- GitHub shows a Node.js 20 deprecation warning for `checkout@v4`, `setup-python@v5`, `upload-artifact@v4`.
