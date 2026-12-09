# HANDOVER — SnatchPark Hardware Tools

Date: 2026-12-08. Read this first in a new session. Then read `PLAN_Flutter.md` and the tool handovers:
`SnatchPark_Mainboard_Flasher/handover.md`, `SnatchPark_Mainboard_Config_Generator/handover.md`.

## Rules from the user (must follow)
1. Reply in English, in Simplified Technical English: answer first, then reason, then steps. Max 15
   lines. One idea per sentence, max 20 words. Active voice, steps as commands. One word for one
   meaning. No intro, no proverbs, no empty sentences. Do not repeat the user's question.
2. Runners (2026-12-08): public repo = GitHub-hosted runners; private repo = self-hosted runners.
   This repo is PRIVATE, so all jobs stay on the self-hosted runners. Check: `gh repo view --json visibility`.
2a. After EVERY fix or change (2026-12-08):
   - Publish a new version by semantic versioning (now `v0.3.0-rcN`; next is `v0.3.0-rc8`).
   - Add a section `## <tag> (<date>)` to `releases.md`. CI puts it in the release notes.
     The draft job fails if the tag has no section.
   - Push a tag. The CI jobs `draft` and `release` make the GitHub release.
   - Update this file. Commit and push `main` and the tag to GitHub (`origin`) AND Bitbucket (`bitbucket`),
     every time (user rule 2026-12-09). See 6a. Check after: `git ls-remote origin main` = `git ls-remote bitbucket main`.
3. No Mac. Claude builds all STM32CubeProgrammer CLI bundles in CI (`cli-bundle.yml`) from the ST
   installers that the user downloads. The bundles are in the draft release `stm32cubeprog-cli`.
4. Ask before a hard-to-undo action (delete a tag or release,
   force push, delete artifacts).
5. Commit messages end with the `Co-Authored-By` / `Claude-Session` lines of the session.
6a. Mirror to Bitbucket (2026-12-08): after each push to GitHub, push `main` and the tags also to
   `https://bitbucket.org/bayzlinkapplication/hardwaretools.git` (remote `bitbucket`, private, empty
   before 2026-12-08). Auth: a network secret for `bitbucket.org` on the Default environment
   (Basic, user `x-token-auth`, a repository access token). Git needs a dummy password, the proxy puts in
   the real one. Commands (a new session must add the remote and helper first):
   `git remote add bitbucket https://bitbucket.org/bayzlinkapplication/hardwaretools.git`
   `git config credential.https://bitbucket.org.helper '!f(){ echo username=x-token-auth; echo password=proxy-injected; }; f'`
   `git -c push.negotiate=false push bitbucket origin/main:refs/heads/main --tags`
   Use `push.negotiate=false` (the global gitconfig sets it true; Bitbucket then skips objects).
   Never push from a shallow clone: run `git fetch --unshallow origin` first.
6. Push main and the tag together. Then cancel the main-branch run of the same commit: the tag run
   builds the same code, and the runners are few.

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
- History and notes: `releases.md`. Install notes for all versions: `.github/release_notes.md`.
- Latest: `v0.3.0-rc7` (2026-12-08), tag on commit "Release v0.3.0-rc7". Run 48041785723: all jobs
  passed. Release published 2026-12-08 12:49 UTC (pre-release, 7 files). Windows Config Generator zip
  checked: `SnatchPark_Mainboard_Config_Generator.exe` + `list.csv`. The user must test rc7.
- `v0.3.0-rc6`: draft only, never published (Windows Flutter builds failed before fix `5e61efd`).
  The draft release and tag still exist. Ask the user before you delete them.
- Last tested by the user: `v0.3.0-rc5`.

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
0. Bitbucket mirror done 2026-12-08: `main` (165bbd4) and all 7 tags. Keep it in step (rule 6a).
1. rc7 is published and checked by Claude. Test by the user (Config Generator rename) still to do.
2. Optional: runner probe on `RnD-PC Linux Runner 1` (it already passed real build jobs).
3. Real board flash with the Flutter Flasher (user).
4. Phase 6a (after the user says go).
