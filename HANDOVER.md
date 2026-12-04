# HANDOVER — SnatchPark Hardware Tools

Date: 2026-12-04. Read this first in a new session. Then read `PLAN_Flutter.md` and the tool handovers:
`SnatchPark_Mainboard_Flasher/handover.md`, `SnatchPark_Mainboard_Config_Generator/handover.md`.

## Rules from the user (must follow)
1. Reply style: Simplified Technical English. Answer first. Max 15 lines. Max 20 words per sentence.
   Active voice. No intro.
2. CI uses only the user's self-hosted runners. Ask the user before you use a GitHub-hosted runner.
3. No Mac. Claude builds all STM32CubeProgrammer CLI bundles in CI (`cli-bundle.yml`) from the ST
   installers that the user downloads. The bundles are in the draft release `stm32cubeprog-cli`.
4. Commit or push only when the user asks. Ask before a hard-to-undo action (delete a tag or release,
   force push, delete artifacts).
5. Commit messages end with the `Co-Authored-By` / `Claude-Session` lines of the session.
6. Do not push to `main` while a tag build runs: both builds use the same few runners.

## Repo layout
| Folder | What |
|---|---|
| `SnatchPark_Mainboard_Config_Generator/` | PySide6 Config Generator + bash scripts (the fallback tool) |
| `SnatchPark_Mainboard_Flasher/` | PySide6 Flasher (`flasher_core.py`, `firmware_download.py`). The working flasher. |
| `flutter/packages/snatchpark_core/` | Pure Dart core (config + flasher). `lib/flasher_io.dart` = dart:io parts. |
| `flutter/apps/config_generator/` | Flutter Config Generator (Android, Linux, Windows) |
| `flutter/apps/flasher/` | Flutter Flasher (desktop done in phase 5; phones say "not ready yet") |
| `tests/fixtures/` | Python results that the Dart tests must match |
| `tests/fake_cli/STM32_Programmer_CLI` | Fake CLI (python3) for the flash flow test |
| `tools/` | `make_fixtures.py` (CI checks it), `flasher_fixtures.py`, `make_flow_fixture.py` (needs PySide6) |
| `.github/workflows/` | `build.yml` (all builds), `cli-bundle.yml`, `runner-probe.yml` |

## Status of the Flutter plan
- Phases 0–4: done.
- Phase 5 (Flutter desktop Flasher with `CliProgrammer`): code done, commit `deb5ff9`.
  - Fake CLI test: the Dart flow gives the same CLI calls, written bytes, messages and log lines as the
    PySide6 Flasher for 19 scenarios (`snatchpark_core/test/flash_flow_test.dart`).
  - Still to do: one real board flash by the user with the Flutter Flasher (Linux or Windows CI build).
  - No desktop release of the Flutter Flasher yet (user decision: phase 5 is a test step).
- Next: phase 6a (Android `UsbProgrammer`, ST-LINK/V2 over USB OTG, go/no-go). See `PLAN_Flutter.md`.

## Releases
- Last published pre-release: `v0.3.0-rc5` (user tested it).
- `v0.3.0-rc6` (commit `e9b8d87`, Config Generator program file renamed to
  `SnatchPark_Mainboard_Config_Generator`): still a DRAFT.
  - 13 of 15 jobs pass. The Linux tar is correct (program file + `list.csv`).
  - The 2 Flutter Windows jobs fail: Visual Studio 18 on the RnD-PC gives MSBuild `MSB6003`
    (`.tlog` folder not found, path about 244 characters).
  - Fix on main: commit `5e61efd` builds from a short `subst` drive (W: or X:, one per runner).
    The main build 47328874434 proves the fix: both Flutter Windows jobs pass.
  - A rerun of rc6 uses the old commit, so it cannot get the fix. Proposed to the user: tag
    `v0.3.0-rc7` after the main build passes on Windows. Not answered yet. Ask first.
  - Then delete the rc6 draft and tag (ask the user first).

## CI and runners
- Runners (2026-12-04):
  - `RnD-PC Linux Runner 1`, `RnD-PC Linux Runner 2` — new, labels `self-hosted, Linux, X64`.
    Linux jobs run in `ubuntu:22.04` containers with the volume `/home/user/ci-artifacts:/ci-artifacts`.
  - `RnD-PC Runner 1`, `RnD-PC Runner 2` — Windows, labels `self-hosted, Windows, X64`.
    Visual Studio 18 Community (MSVC 14.52). The jobs add Git Bash, 7-Zip, gh, a `jq` download and an
    `unzip` shim (7z) to PATH.
  - The old Linux runners (Debian VM 192.168.70.246) are gone from the list. Ask the user if this is final.
- New Linux runner dry test: branch `runner-probe`, run
  https://github.com/monarsh/SnatchPark-Hardware-Tools/actions/runs/47339121487
  It checks docker, `ubuntu:22.04` pull, `/home/user/ci-artifacts` (exists, writable from a container),
  network (GitHub, pub.dev, Google, Maven, Gradle, Ubuntu, PyPI), disk 30 GB+, an apt install in the
  container, and `make_fixtures.py --check`.
  Result (2026-12-04): all checks OK on `RnD-PC Linux Runner 2` (host SNATCHPRND-PC, Ubuntu 22.04,
  12 cores, 11 GB RAM, 824 GB free, user in the `docker` group, no passwordless sudo: not needed).
  All 4 Linux probe jobs ran on Runner 2 (Runner 1 was busy). Runner 1 runs real build jobs, but run
  the probe again when it is free to test it fully. Merge or delete the branch after (ask the user).
- Main build 47328874434 (phase 5 + the Windows fix): all jobs passed (2026-12-04). The Windows Flutter
  builds ran from `W:` and `X:`. Runner 1 ran the Flutter tests (fake CLI) and the Android build: OK.
- Tag builds: job `draft` makes the draft release; builds upload with `gh release upload`; job
  `release` publishes only when all jobs pass. No GitHub artifacts (quota).
- Builds without a tag: Linux jobs save to `/ci-artifacts/<ref>/<run_number>-<sha7>` (newest 10 kept).
  Windows jobs upload to the draft release `ci-windows-relay`; job `relay-windows` (Linux) moves the
  files to the runner folder and deletes them from the draft.
- Android APK: signed with the release key from GitHub secrets (`ANDROID_KEYSTORE_*`). CI checks the
  certificate SHA-256 in `flutter/android_cert_sha256.txt`. The key file is on the user's PC only.
- Suggested to the user (not confirmed): `git config --system core.longpaths true` on the Windows PC.

## How to test
- Flutter 3.50.1 (`FLUTTER_VERSION` in `build.yml`).
- `cd flutter/packages/snatchpark_core && dart analyze && dart test` (71 tests; the flow test needs
  python3, Linux or macOS).
- `cd flutter/apps/flasher && flutter test`; `cd flutter/apps/config_generator && flutter test`.
- `python3 tools/make_fixtures.py --check` (CI). After a change in the Python core:
  `python3 tools/make_fixtures.py`, and change the Dart code to match.
- After a change in the PySide6 flash flow or its texts: `python3 tools/make_flow_fixture.py`
  (needs PySide6, runs the PySide6 Flasher offscreen), and change `flash_flow.dart` to match.
- The user's PC has no CMake: Linux/Windows desktop builds are tested only in CI.

## Open items
1. rc7 decision (above), then the Windows zip check: `SnatchPark_Mainboard_Config_Generator.exe` +
   `list.csv`.
2. Optional: runner probe on `RnD-PC Linux Runner 1` (it already passed real build jobs).
3. Real board flash with the Flutter Flasher (user).
4. Phase 6a (after the user says go).
