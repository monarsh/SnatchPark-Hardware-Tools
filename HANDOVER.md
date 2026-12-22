# HANDOVER — SnatchPark Hardware Tools

Date: 2026-12-14. Read this first in a new session. Then read `PLAN_Flutter.md` and the tool handovers:
`SnatchPark_Mainboard_Flasher/handover.md`, `SnatchPark_Mainboard_Config_Generator/handover.md`.

## Rules from the user (must follow)
1. Reply in English, in Simplified Technical English: answer first, then reason, then steps. Max 15
   lines. One idea per sentence, max 20 words. Active voice, steps as commands. One word for one
   meaning. No intro, no proverbs, no empty sentences. Do not repeat the user's question.
2. Runners (2026-12-08): public repo = GitHub-hosted runners; private repo = self-hosted runners.
   Since 2026-12-10 this repo is PUBLIC, so all jobs run on GitHub-hosted runners (ubuntu-latest,
   windows-latest, macos-15, macos-15-intel). Check: `gh api repos/monarsh/snatchpark-hardware-tools --jq .visibility`.
2a. After EVERY fix or change (rules 2026-12-11):
   - Publish a PRE-RELEASE version by semantic versioning, always with a tag
     (now `v1.1.0-rcN`; next is `v1.1.0-rc2`). A tag with "-" makes a GitHub pre-release.
     Version fix 2026-12-11: `v1.0.0` (2026-12-01) is the last production release. The `v0.3.0-rcN`
     numbers (rc4..rc8) sort below it, so the pre-release line moves to `v1.1.0-rcN` (new functions).
   - Add a section `## <tag> (<date>)` to `releases.md`. CI puts it in the release notes.
     The draft job fails if the tag has no section.
   - Push a tag. The CI jobs `draft` and `release` make the GitHub release.
   - Update this file. Commit and push `main` and the tag to GitHub (`origin`) AND Bitbucket (`bitbucket`),
     every time (user rule 2026-12-09). See 6a. Check after: `git ls-remote origin main` = `git ls-remote bitbucket main`.
   - GitHub refuses tag pushes from the Claude session. Since 2026-12-15 the workflow `tag-release.yml`
     makes the GitHub tag: push the commit "Release vX" to main (releases.md needs "## vX (").
     It tags the commit, starts `build.yml` for the tag and cancels the main build. Push the tag to
     Bitbucket yourself. The user pushes no tags any more.
   - Changes to this file only (notes, no code): commit with `[skip ci]`, no new version.
2b. Production release (rule 2026-12-11): ONLY when the user asks for it.
   - Version: the pre-release number without the suffix (for example `v1.1.0-rc3` -> `v1.1.0`).
   - It concludes all pre-releases since the last production version `v1.0.0`: `v0.3.0-rc4`..`rc8` and all `v1.1.0-rcN`.
   - Add `## v1.1.0 (<date>)` to `releases.md` with ALL concluded changes of those pre-releases,
     grouped by tool. Keep the rc sections below it.
   - A tag without "-" makes a normal (latest) GitHub release. Then the next pre-release is `v1.1.1-rc1`
     (fix) or `v1.2.0-rc1` (new function).
3. No Mac. Claude builds the STM32CubeProgrammer CLI bundles in CI (`cli-bundle.yml`: Linux, macOS
   Apple Silicon, macOS Intel; the Windows bundle is hand-made) from the ST installers that the user downloads. The bundles are in the draft release `stm32cubeprog-cli`.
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
6. Push the "Release vX" commit to main (GitHub and Bitbucket) and the tag to Bitbucket. `tag-release.yml`
   makes the GitHub tag, starts the tag build and cancels the main build of that commit.

## Repo layout
| Folder | What |
|---|---|
| `SnatchPark_Mainboard_Config_Generator/` | PySide6 Config Generator + bash scripts (the fallback tool) |
| `SnatchPark_Mainboard_Flasher/` | PySide6 Flasher (`flasher_core.py`, `firmware_download.py`). The working flasher. |
| `flutter/packages/snatchpark_core/` | Pure Dart core (config + flasher). `lib/flasher_io.dart` = dart:io parts. |
| `flutter/apps/config_generator/` | Flutter Config Generator (Android, Linux, Windows) |
| `flutter/apps/flasher/` | Flutter Flasher (desktop: phase 5; Android: Detect Board, phase 6a; iOS: "not ready") |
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
  - Since `v0.3.0-rc8` the Flutter Flasher desktop packages (Linux, Windows, macOS Apple Silicon,
    macOS Intel, each with the CLI bundle) are in the release as a TEST build (user decision 2026-12-10).
    The Android Flasher package is built but not released (it cannot flash before phase 6a).
- Phase 6a (Android `UsbProgrammer`, Detect Board over ST-LINK/V2 + USB OTG): code done 2026-12-14,
  in `v1.1.0-rc1` (Android Flasher APK = test build). See "Phase 6a status" in `PLAN_Flutter.md`.
  GO 2026-12-14: the user's phone detected a 10 Inch LCD board (ID 0x419, flash 1 MB) with
  ST-LINK V2J46S7 at 4000 kHz, mode Normal.
- Phase 6b (Android Read Sector 1, read only, backup + SHA-256): code done 2026-12-14, in `v1.1.0-rc2`.
  See "Phase 6b status" in `PLAN_Flutter.md`. PASSED 2026-12-15: 4 st-flash reads at 100 kHz = phone SHA-256.

## Releases
- History and notes: `releases.md`. Install notes for all versions: `.github/release_notes.md`.
- Latest: `v2.2.1` production (2026-12-22, user: "Release production version. delete all
  pre-releases"). Concludes v2.2.1-rc1. No code change after rc1. The macOS rerun of rc1
  (attempt 2) again had no free macOS runner: rc1 stays at 7 files.
  Tag by `tag-release.yml` from commit "Release v2.2.1".
  Published 2026-12-22 (run 51001037708): attempt 1 had 8 files (no macOS Intel runner);
  rerun attempt 2 built Flasher-macOS-Intel: 9 files on GitHub and Bitbucket. Bitbucket keeps
  v2.2.1 + v2.2.0 + v2.2.1-rc1 (25 files); v2.0.0 deleted. Bitbucket tag v2.2.1-rc1 deleted.
  GitHub v2.2.1-rc1 release and tag: the user deletes them (403 here), then run "Bitbucket
  Downloads clean-up" -> v2.2.1 + v2.2.0 (no rc left).
  2026-12-22: the user deleted the GitHub v2.2.1-rc1 release and tag. Clean-up run: Bitbucket
  Downloads hold v2.2.1 + v2.2.0 (18 files). Tags on GitHub and Bitbucket: stm32cubeprog-cli,
  v1.0.0, v1.1.0, v1.2.0, v2.0.0, v2.2.0, v2.2.1.
- `v2.2.1-rc1` (2026-12-22, user: "keep 3 latest versions. 2 from production and 1
  from rc"): `bitbucket_keep_latest.sh` keeps `KEEP_PRODUCTION` (2) newest tags without "-"
  plus `KEEP_RC` (1) newest tag with "-" (by created_at, drafts only KEEP_TAG). `RESTORE=1`
  (build.yml and bitbucket-cleanup.yml): missing assets of kept releases (not KEEP_TAG) are
  downloaded with `gh release download -p` and uploaded again. `KEEP_COUNT` is gone.
  Tag by `tag-release.yml` from commit "Release v2.2.1-rc1".
  Published 2026-12-22 (run 50993877760): 7 files; no macOS runner was free, so
  Config_Generator-macOS and Flasher-macOS-Intel are missing (run cancelled by design after the
  publish). Bitbucket: keep v2.2.0 + v2.0.0 + v2.2.1-rc1; restore uploaded the 9 v2.0.0 files.
- `v2.2.0` production (2026-12-21, user: "Release production version. delete all
  pre-releases"). Concludes v2.1.0-rc1 and v2.2.0-rc1. No code change after rc1.
  Tag by `tag-release.yml` from commit "Release v2.2.0".
  Published 2026-12-21: 9 files on GitHub and Bitbucket (run 50799186998). Bitbucket tags
  v2.1.0-rc1 and v2.2.0-rc1 deleted. GitHub v2.1.0-rc1 and v2.2.0-rc1 releases and tags: the
  user deletes them (403 here), then run "Bitbucket Downloads clean-up" -> only v2.2.0
  (the v2.0.0 files were already deleted by the rc builds).
  2026-12-22: the user deleted the GitHub v2.1.0-rc1 and v2.2.0-rc1 releases and tags.
  Clean-up run: Bitbucket Downloads hold only v2.2.0 (9 files). Tags on GitHub and
  Bitbucket: stm32cubeprog-cli, v1.0.0, v1.1.0, v1.2.0, v2.0.0, v2.2.0.
- `v2.2.0-rc1` (2026-12-21, user: "delete local configs not on server and auto
  download at sign in"): core `downloadConfigs(existing:)` deletes `InternalConfig-<ID>.hex`
  of a type whose ID is not in the server list (not when stopped); `DownloadCount.deleted`;
  `EncryptedDirectoryStore.names()` (raw names without `.spf`; `baseName` strips `.spf`).
  Flasher: passes `existing`, log shows the deleted count, `loadConfigs` drops a deleted
  selected config (selects nothing), `_signIn` runs `_checkUpdate` then `_download`.
  Tests: core 160, flasher 13. Python `download_configs` is unchanged (flat, no delete).
  Tag by `tag-release.yml` from commit "Release v2.2.0-rc1".
  Published 2026-12-21: 9 files on GitHub and Bitbucket (run 50787947924).
- `v2.1.0-rc1` (2026-12-21, user: "send only changed fields to server"):
  `ConfigTable.serverBase` (identity map row -> `poleToServer` fields at the last download or
  push; set in `setFromServer`/`markPushed`, cleared by `setCsv`/`removePole`/`clearPoles`).
  `planPush(..., schema, base)`: for a row with a base, a field is sent only when it differs
  from the server AND from the base. Tests: core 160 (new "plan with a base"), config_generator
  14 (widget sync test: other user's IP stays).
  Tag by `tag-release.yml` from commit "Release v2.1.0-rc1".
  Published 2026-12-21: 9 files on GitHub and Bitbucket (run 50782531365).
- `v2.0.0` production (2026-12-21, user: "Release production version. delete all
  pre-releases"). Concludes v2.0.0-rc1. No code change after rc1.
  Tag by `tag-release.yml` from commit "Release v2.0.0".
  Published 2026-12-21: 9 files on GitHub and Bitbucket (run 50763056067). Bitbucket tag
  v2.0.0-rc1 deleted. GitHub v2.0.0-rc1 release and tag: the user deletes them (403 here),
  then run "Bitbucket Downloads clean-up" -> only v2.0.0 (the v2.0.0 build deleted v1.2.0).
  2026-12-21: the user deleted the GitHub v2.0.0-rc1 release and tag. Clean-up run: Bitbucket
  Downloads hold only v2.0.0 (9 files). Tags on GitHub and Bitbucket: stm32cubeprog-cli,
  v1.0.0, v1.1.0, v1.2.0, v2.0.0.
- `v2.0.0-rc1` (2026-12-21, server v3.0.0-rc.1 e099e0f: programs sign in with email;
  program APIs show the display name). Core `ServerSession`: `user` is the email, login body
  `email`, new `displayName` (from `user.display_name`, else `username`) and `name` getter;
  400/401 texts; `looksLikeEmail()`. Apps: Sign In field "Email" (old saved user name not
  filled in), top bar/log show `session.name`, saved `*/sessionUser` = display name, restore
  passes the saved email + display name. Python `sign_in(email, ...)`, `SNATCHPARK_EMAIL`.
  `updated_by` (display name now) is not used by the apps. Tests: core 159, config_generator
  14, flasher 13. Not tested with the real server v3.
  Tag by `tag-release.yml` from commit "Release v2.0.0-rc1".
  Published 2026-12-21: 9 files on GitHub and Bitbucket (run 50760327539).
- `v1.2.0` production (2026-12-21, user: "Release production version. delete all
  pre-releases"). Concludes v1.2.0-rc1 and the tag-release.yml fix. No code change after rc1.
  Tag by `tag-release.yml` from commit "Release v1.2.0".
  Published 2026-12-21: 9 files on GitHub and Bitbucket (run 50749720238). The fixed
  tag-release.yml made only the v1.2.0 tag. Bitbucket: tag v1.2.0-rc1 deleted; Downloads keep
  v1.2.0 + v1.2.0-rc1 until the GitHub rc1 release is deleted (user; this session gets 403),
  then run "Bitbucket Downloads clean-up" -> v1.2.0 + v1.1.0.
  2026-12-21: the user deleted the GitHub v1.2.0-rc1 release and tag. Clean-up run: Bitbucket
  Downloads hold only v1.2.0 (9 files; the v1.1.0 files were deleted by the v1.2.0 build).
  Tags on GitHub and Bitbucket: stm32cubeprog-cli, v1.0.0, v1.1.0, v1.2.0.
- `v1.2.0-rc1` (2026-12-21, user: "add download every 5 seconds"): `TableSync` in
  config_generator `server_sync.dart` has a periodic timer (`downloadEvery`, 5 s, started at
  sign-in, stopped at sign-out/dispose). `poll()`: skips when busy, pending changes (retries a
  failed send), unsent rows or empty IDs; fetch; drops the answer when the table changed during
  the fetch; `ConfigTable.sameAsServer` avoids a redraw when nothing changed. Old sync tests set
  `downloadEvery` to 1 h; new test "download every 5 seconds". Tests: config_generator 13.
  Also in this rc: the Bitbucket clean-up fix (see v1.1.0 below).
  Tag by `tag-release.yml` from commit "Release v1.2.0-rc1".
  Published 2026-12-21: 9 files on GitHub and Bitbucket (run 50744757165).
  Incident 2026-12-21: `tag-release.yml` checked the last 20 commits, so it re-made the deleted
  tags v1.1.0-rc46..rc50 and started their builds. The builds were cancelled at once (nothing
  published). Their tags and empty draft releases are back on GitHub; this session cannot
  delete them (HTTP 403), the user deletes them. Fix (CI only, after rc1, put it in the next
  rc notes): only the commits of the push (`github.event.before..HEAD`; manual run: HEAD).
  2026-12-21: the user deleted the re-made rc46..rc50 tags and drafts. GitHub tags now:
  stm32cubeprog-cli, v1.0.0, v1.1.0, v1.2.0-rc1. Bitbucket tags: the same.
- `v1.1.0` production (2026-12-18, user: "Release production version. delete all
  pre-releases and all draft releases"). Concludes v0.3.0-rc4..rc8 and v1.1.0-rc1..rc50
  (section "## v1.1.0" in `releases.md`). No code change after rc50.
  Tag by `tag-release.yml` from commit "Release v1.1.0".
  After the publish: delete the GitHub pre-releases and drafts (tags stay). Keep the drafts
  `stm32cubeprog-cli` (build.yml downloads the CLI bundle) and `stm32cubeprog-installers`
  (cli-bundle.yml input): deleting them breaks the Flasher build.
  Published 2026-12-18: 9 files on GitHub and Bitbucket (run 50287680764).
  Release deletion from this session: HTTP 403 "not permitted for this session type". The user
  deletes them (command in the chat: all pre-releases, drafts `v0.3.0-rc6` and `ci-windows-relay`).
  Fix after v1.1.0 (CI only, no app change, no tag yet): `bitbucket_keep_latest.sh` kept
  v1.1.0-rc49 files for tag v1.1.0 ("-v1.1.0-" matched "-v1.1.0-rc49-"). Now the rest after
  "-<tag>-" must not start with "rc<digit>".
  2026-12-18 clean-up: the user deleted the GitHub pre-releases and drafts v0.3.0-rc6 and
  ci-windows-relay. All 55 rc tags are deleted on Bitbucket. GitHub rc tags: this session gets
  HTTP 403 (git push --delete and API), so the user deletes them. Bitbucket Downloads holds only
  v1.1.0 (9 files). Kept on purpose: drafts stm32cubeprog-cli and stm32cubeprog-installers
  (the Flasher build needs them). Drafts do not count (except the KEEP_TAG draft), so
  the stm32cubeprog-* drafts are not "newest releases". Put this in the next pre-release notes.
- `v1.1.0-rc50` (2026-12-18, user: "parent folder also renamed follow new version"):
  `renamedFolder(name, version)` (package-name regex, '' = keep), `movedPath`, `baseNameOf` in
  `app_update_io.dart`; `installDesktopUpdate(version:)`; the scripts rename after the copy
  (Windows `ren`, 10 tries, skip if the new name exists; Linux/macOS `mv`) and start the
  program from the new path (`RUN`). The script runs with the temp folder as working folder.
  Config Generator: a saved work folder that is gone falls back to the program folder (rc32
  logic). Test: a real run of the Linux script. Tests: core 158.
  Tag by `tag-release.yml` from commit "Release v1.1.0-rc50".
  Published 2026-12-18: 9 files on GitHub and Bitbucket; Bitbucket keeps rc49 + rc50.
- `v1.1.0-rc49` (2026-12-18): Config Generator AppBar actions order: account
  (user name + Sign In/Out), save folder, Server Settings, Export ZIP. Tests: config_generator 12.
  Tag by `tag-release.yml` from commit "Release v1.1.0-rc49".
  Published 2026-12-18: 9 files on GitHub and Bitbucket; Bitbucket keeps rc48 + rc49.
- `v1.1.0-rc48` (2026-12-18, self-update from the OTA Tools page, server v2.0.0-rc.20):
  core `src/app_update.dart` (`checkAppUpdate`: GET <root>/api/flasher|configs-api/update,
  null when no newer), `app_update_io.dart` (`downloadUpdate` streamed + SHA-256,
  `installDesktopUpdate`: unpack with tar/ditto, script waits for the PID, robocopy / cp -a /
  ditto + xattr, starts the new exe; `packageRoot`). `ServerSession.signedOutBy(error)` (401
  outside send). Apps: `lib/self_update.dart` (same file in both; `updateChecked` once a run;
  dev builds skip), Flasher `_checkUpdate` (start + after Sign In, `FlasherState.session`),
  Config Generator `_checkUpdate` (start + account listener). Android: channel
  "snatchpark/update" (cacheDir, installApk) in both MainActivity, FileProvider
  `${applicationId}.update` + res/xml/update_paths.xml, REQUEST_INSTALL_PACKAGES,
  androidx.core 1.13.1. Not tested on a real PC or phone. Tests: core 157, flasher 13,
  config_generator 12.
  Tag by `tag-release.yml` from commit "Release v1.1.0-rc48".
  Published 2026-12-18: rc46, rc47 and rc48, 9 files each on GitHub and Bitbucket (all
  builds passed, Android included). Bitbucket keeps rc47 + rc48.
- `v1.1.0-rc47` (2026-12-18, user: "internal config mixed with both systems. must
  filtered by system"): `configTypeOf(system)` (flash_map.dart); `downloadConfigs(folderFor:)`
  writes each type to its own FileStore; Flasher `systemConfigDir` = InternalConfigs/<type>,
  `loadConfigs` lists only it, `setSystem` reloads the list (clears a selected downloaded
  config of the other system); the download deletes the old flat files in InternalConfigs.
  The PySide6 Flasher and `tools/download_firmware.py` still write flat files (not changed).
  Tests: core 153, flasher 13.
  Tag by `tag-release.yml` from commit "Release v1.1.0-rc47".
- `v1.1.0-rc46` (2026-12-18): `FlasherState.deleteDownloads()` deletes the whole
  `fwDir` (firmwares + `InternalConfigs`) and makes it again. Called by `signOut()` (main.dart
  asks first, `_signOut`) and by the 401 `onSignedOut` (after the download when `busy`).
  Note: `signIn()` calls `signOut()` first, so a new sign-in over a session also deletes.
  Tests: flasher 13.
  Tag by `tag-release.yml` from commit "Release v1.1.0-rc46".
- `v1.1.0-rc45` (2026-12-18, user chose option B: no automatic list.csv):
  `Store.readListCsv/writeListCsv` removed (io, web, test MemoryStore); `Workspace.load()` reads
  only Config_Files; `generateConfigs` writes only `config-<ID>.txt`; `defaultCsv` and
  `assets/list.csv` removed (pubspec, main.dart, build.yml package copies). `chooseFolder` no
  longer calls `clearPoles` (with the sync it deleted the server configs). `csvName` stays for
  Save CSV and the ZIP. Tests: config_generator 12.
  Tag by `tag-release.yml` from commit "Release v1.1.0-rc45".
  Published 2026-12-18: 9 files on GitHub and Bitbucket; Bitbucket keeps rc44 + rc45.
- `v1.1.0-rc44` (2026-12-18, user: "baylock config use also name SD Card config"):
  `BaylockSystemTab` (main.dart): a one-tab TabBar "SD Card Config" over the Baylock
  `SdCardTab`. Tests: config_generator 13 (the Baylock test window is 1200 px high now).
  Tag by `tag-release.yml` from commit "Release v1.1.0-rc44".
  Published 2026-12-18: 9 files on GitHub and Bitbucket. Clean-up kept rc43 + rc44 (18),
  deleted the 9 rc42 files.
- `v1.1.0-rc43` (2026-12-18, user: "keep 2 latest versions only. including rc and
  production release"): `bitbucket_keep_latest.sh` keeps the `KEEP_COUNT` (default 2) newest
  releases by `created_at`; build.yml skips the clean-up when its tag is not one of them.
  rc42 ran the old keep-1 rule. Tag by `tag-release.yml` from commit "Release v1.1.0-rc43".
  Published 2026-12-18: rc39 (rerun), rc40, rc41 (rerun), rc42 and rc43, 9 files each on GitHub
  and Bitbucket. rc43 clean-up: kept 9, deleted 63 (07:45 UTC); rc42 uploaded at 07:50, so
  Bitbucket Downloads holds rc42 + rc43 (18 files). Not tested with a real OTA account: the
  Config Generator sync (rc40) and the server app sign-in.
- `v1.1.0-rc42` (2026-12-18): `bitbucket_keep_latest.sh` finds the newest release by
  `created_at` (up to 500 releases). rc41 skipped the clean-up: `releases?per_page=1` gave
  v0.3.0-rc6. rc39 and rc41 were published after reruns (Gradle/Maven download errors on the
  Android Flasher job).
  Tag by `tag-release.yml` from commit "Release v1.1.0-rc42".
- `v1.1.0-rc41` (2026-12-18, user: "delete all previous bitbucket downloads. keep
  latest only. including rc and production release"): `.github/scripts/bitbucket_keep_latest.sh`
  (lists Bitbucket Downloads, deletes each name without "-<tag>-"; skips when the tag is not the
  newest GitHub release). build.yml release job: step "Delete the old Bitbucket Downloads files"
  after the upload (sparse checkout of `.github/scripts`). New `bitbucket-cleanup.yml`
  (workflow_dispatch, keeps the newest release). A 401/403 on DELETE means the token needs the
  delete scope (`delete:repository:bitbucket`).
  Tag by `tag-release.yml` from commit "Release v1.1.0-rc41".
- `v1.1.0-rc40` (2026-12-18, user: "no need fetch from server and push to server. use
  sync. download from server. every save and changes from config generator, sync back to
  server"): `TableSync` in `config_generator/lib/server_sync.dart` (one for each table, made and
  disposed by `HomePage`, in `tableSyncs`). `ConfigTable.edits` counts user changes (not
  downloads); `deletedOnServer` holds removed server IDs. Sync = fetch, DELETE removed IDs,
  `planPush` (now skips rows with problems and sends the others), POST/PUT. Download at sign-in
  (send first if changes are pending) and at Sync Now (only when every row was sent). Fetch/Push
  buttons and dialogs removed. Server v2.0.0-rc.13: `ServerSession(app:)`; Flasher `flasher`,
  Config Generator `configs`, Python `flasher`; saved session needs `server/sessionApp` /
  `configs/sessionApp` (rc37/rc38 web sessions are not restored). `ConfigsApi.delete`.
  Tests: core 153, flasher 12, config_generator 13.
  Tag by `tag-release.yml` from commit "Release v1.1.0-rc40".
- `v1.1.0-rc39` (2026-12-18, user: "for config generator, SD card and internal config
  for Gated/ANPR System. baylock config for Baylock System"): `HomePage` TabBar = Gated/ANPR
  System + Baylock System. New `GatedSystemTab` (main.dart) with its own TabBar: SD Card Config +
  Internal Config; its listener calls `ws.reloadConfigFiles()` at Internal Config (the old
  listener used index 1 = Baylock tab, a bug since rc27). Tests: config_generator 12.
  Tag by `tag-release.yml` from commit "Release v1.1.0-rc39".
- `v1.1.0-rc38` (2026-12-18, user: "config generator got pop up when session 401 but
  flasher do not has pop up. for flasher pop up when download button"): `FlasherState.
  signedOutReason` (set by the 401 sign-out, cleared at each download); `_download` shows the
  "Signed out" dialog. Test with a loopback HttpServer (`HttpOverrides.global = null`, because
  flutter_test answers every HTTP request with 400). Tests: flasher 12.
  Tag by `tag-release.yml` from commit "Release v1.1.0-rc38".
  Published 2026-12-18: 9 files on GitHub, 9 OK on Bitbucket Downloads.
- `v1.1.0-rc37` (2026-12-18, user: "The session stays open until you click Sign Out or any
  401 from the server. Closing the program not sign out"): `ServerSession(token:)` and `token`
  getter. Flasher prefs `server/session`, `server/sessionUser`, `server/sessionUrl`
  (`_restoreSession` in the FlasherState constructor; exit no longer signs out). Config Generator
  prefs `configs/session`, `configs/sessionUser`, `configs/sessionUrl`; `account.restore()` in
  `main()`; the AppLifecycleListener is removed. Sign Out and 401 delete the saved token. The
  token is plain text in the app settings (as the remembered password). Tests: core 150,
  flasher 11, config_generator 12.
  Tag by `tag-release.yml` from commit "Release v1.1.0-rc37".
  Published 2026-12-18: rc36 and rc37, 9 files each on GitHub; CI uploaded both to Bitbucket
  Downloads by itself (9 OK each).
- `v1.1.0-rc36` (2026-12-18, user: "there must be login and logout button. logout if
  session gets 401. cannott download if not login"): `ServerSession.send` throws `SignInError`
  without a session and on 401 clears the token and calls `onSignedOut(reason)` (no automatic
  sign-in any more); `signedOutText`. Flasher: `FlasherState.signIn/signOut/signedIn/
  signedInUser`, `downloadFirmwares()` uses the open session, `_signIn` dialog, Sign In/Out in
  the AppBar (icons under 600 px), Download disabled when signed out, exit signs out, Server
  Settings = URL only. Config Generator: `ServerAccount` (`account`) in server_sync.dart,
  `signInDialog`, AppBar Sign In/Out (icons when narrow), Fetch/Push disabled when signed out,
  SnackBar on 401 sign-out (`account.notice`), `AppLifecycleListener` signs out at exit.
  Tests: core 150, flasher 10, config_generator 12.
  Tag by `tag-release.yml` from commit "Release v1.1.0-rc36".
- `v1.1.0-rc35` (2026-12-17): Bitbucket upload step exits at the first 401/403. Test of
  the user's secrets (rerun of rc33 release job 154280944290): HTTP 401 "API token must be used
  with an atlassian registered email" for every file -> the user must set BITBUCKET_USER to the
  Atlassian account email. After that: rerun the release job of the newest tag.
  Tag by `tag-release.yml` from commit "Release v1.1.0-rc35".
  Bitbucket upload WORKS (2026-12-17 12:22, rerun of the rc35 release job after the user set
  BITBUCKET_USER to the Atlassian email): 9 files OK. Every new tag uploads by itself now.
  rc34 and rc35 are published on GitHub. rc33 and rc34 files are not on Bitbucket (their upload
  ran with the old secret); rerun their release job only if the user asks.
- `v1.1.0-rc34` (2026-12-17, user: "server url textbox is empty for flasher but for config
  generator got https://fware.snatchpark.com/mbfirmware"): Flasher `_account` shows
  `s.serverUrl`; `setServer` saves `serverBase(url)` (the sign-in dialog passed '' when no URL was
  saved). rc32 and rc33 published 2026-12-17 (9 files each). Bitbucket upload test: rerun of the
  rc33 release job (secrets BITBUCKET_USER + BITBUCKET_TOKEN added by the user).
  Tag by `tag-release.yml` from commit "Release v1.1.0-rc34".
- `v1.1.0-rc33` (2026-12-17, user: "config and flasher api have been changed. check";
  Mainboard-OTA-Firmware a18008f v2.0.0-rc.12 "one user, one session"): `ServerSession.send` does
  not sign in again on 401 `Signed in elsewhere` (`isSignedInElsewhere`); `firmware_download.dart`
  and `configs_api.dart` show `signedInElsewhereText`. Python `SIGNED_IN_ELSEWHERE`. README texts:
  no password change for a new user, one user per program. Tests: core 150.
  rc31 published 2026-12-17 (9 files). User said (rc32): the folder was
  `SnatchPark_Mainboard_Config_Generator-v0.3.0-rc5` (old program name, fixed in rc32).
  Tag by `tag-release.yml` from commit "Release v1.1.0-rc33".
- `v1.1.0-rc32` (2026-12-17, user: "list.csv still use rc3 directory"): `store_io.dart`
  `isOldWorkFolder(folder, exe)` replaces the check in `createStore`: drop the saved `workFolder`
  if it does not exist (before, `_writable` made a deleted folder again), has a program of any
  version name (`_programNames`, v0.3.0-rc4/rc5 used `SnatchPark_Config_Generator`), or a path
  part matches `SnatchPark_(Mainboard_)?Config_Generator-v\d`. The program folder and its
  subfolders stay OK. Cause not confirmed with the user (version and OS not known). Tests: app 12.
  Tag by `tag-release.yml` from commit "Release v1.1.0-rc32".
- `v1.1.0-rc31` (2026-12-17, user: "flasher and config generator no longer use key. use
  user account. read back flasher and config api"; Mainboard-OTA-Firmware commit 2d2f2d1
  v2.0.0-rc.11): core `server_session.dart`: `ApiTransport` (moved from configs_api.dart),
  `serverRoot()`, `ServerSession` (POST /api/auth/login with `X-SP-Request: 1`, token from
  `Set-Cookie: sp_session=`, Bearer on every call, on 401 sign in again and repeat one time, sign
  out), `SignInError`. `ServerSession` is both `ApiTransport` and `HttpTransport`: the download
  functions and `ConfigsApi` lost their key argument. `ConfigSchema.path` (`gated`/`baylock`),
  `serverFieldsOf(schema)`; `ConfigsApi(http, base:, schema:)`; `planPush(..., schema)`.
  `downloadConfigs` reads `/api/flasher/configs/<type>` for both types. `IoHttpTransport` sends
  any method. Flasher prefs `server/user`, `server/password` (only with Remember), old
  `server/key` removed; Config Generator prefs `configs/url` (server root), `configs/user`,
  `configs/password`, old `configs/key` removed. Fetch/Push on both tabs. Python
  `firmware_download.py` `sign_in`/`sign_out`, both config types; `tools/download_firmware.py`
  env `SNATCHPARK_USER`/`SNATCHPARK_PASSWORD`. Tests: core 149 (new `server_session_test.dart`,
  dart:io loopback test), config_generator 11, flasher 9; Python sign-in checked with a local
  fake server. Not tested against the real server (no account here). Not tested by the user yet.
  Tag by `tag-release.yml` from commit "Release v1.1.0-rc31".
- `v1.1.0-rc30` (2026-12-17, user: "everytime build, check macOS runner availability"):
  build.yml release job publishes without macOS when no macOS runner is free (see "CI and runners").
  Tag by `tag-release.yml` from commit "Release v1.1.0-rc30".
  Published 2026-12-17: rc28 (after rerun of cancelled macOS jobs), rc29 10:40 and rc30, each 9
  files. rc30: macOS runners were free, so the "include" path passed. The "exclude" path (queued
  macOS, publish without it, cancel run) is not seen in CI yet.
- `v1.1.0-rc29` (2026-12-17, user uploaded `config-11.txt` "this is baylock config", chose
  "Separate Baylock tab" and "Same as Gated/ANPR" choices): core `ConfigSchema` (`gatedSchema`,
  `baylockSchema`; optional `schema` param on `Pole.defaults`, `parsePoleCsv`, `checkValue`,
  `checkPole`, `configText`, `poleCsv`). Sample in `tests/fixtures/baylock/config-11.txt`, byte-exact
  test `baylock_config_test.dart`. App: `ConfigTable` in `workspace.dart` (`ws.gated` = list.csv,
  `ws.baylock` = baylock_list.csv), `SdCardTab(ws, table:)`, 3 tabs, server buttons only on Gated.
  `Store.readListCsv/writeListCsv` take a file name. Tests: core 143, app 10. Server Baylock
  (`/baylock`) is not in CONFIGS_API.md yet. Not tested by the user yet.
  Tag by `tag-release.yml` from commit "Release v1.1.0-rc29".
- `v1.1.0-rc28` (2026-12-17, user: "config generator can fetch configs from ota portal. can add, edit
  and push back to ota server" (docs/CONFIGS_API.md of monarsh/Mainboard-OTA-Firmware, commit
  d3e2fe0), then '"Pole ID" column change to "Mainboard ID"' and 'edit Old CSV to use "Mainboard ID"'):
  core `configs_api.dart` (`serverFields`, `ConfigsApi.fetch/push`, `planPush`: add = POST, change =
  PUT with changed fields only, compare without case, rename if the row came from the server and the
  new ID is free, `serverOnly` stays; problems block the push). App `server_sync.dart` (Server
  Settings prefs `configs/url`, `configs/key`; 401 removes the key), `IoApiTransport` in
  `store_io.dart` (web: none), `Workspace.serverOrigin` (identity map). Column "Pole ID" ->
  "Mainboard ID" in core, app, bash script (alias "Pole ID"), list.csv files, fixtures (new case
  `old_pole_id_header`). Tests: core 139, app 9 (FakeServer widget test). End-to-end with the real
  back-end on this machine (MariaDB + moto + `tests/harness.py`, then deleted): fetch 4, change,
  rename, add, second push empty, 409 and 401 messages OK. Not tested by the user yet.
  Tag by `tag-release.yml` from commit "Release v1.1.0-rc28".
- `v1.1.0-rc27` (2026-12-17, user: "i am not an admin for repository bitbucket"): the upload step
  also takes `BITBUCKET_USER` + `BITBUCKET_TOKEN` (personal Atlassian API token, scope
  write:repository:bitbucket, Basic auth). Credential goes to curl by a config file (`-K`), not on
  the command line. Open: user adds the 2 secrets; then rerun the release job of the newest tag.
  Tag by `tag-release.yml` from commit "Release v1.1.0-rc27".
  Published 2026-12-17 09:17 UTC (9 files). rc24 08:44, rc25 08:57 (Android rerun after Maven 429,
  9 files with macOS), rc26 09:09. Tags on GitHub and Bitbucket. No Bitbucket upload yet (no secret).
- `v1.1.0-rc26` (2026-12-17, user: "possible to push successful build to bitbucket?" then "Upload in
  GitHub CI"): `build.yml` job `release`, step "Upload to Bitbucket Downloads" after Publish:
  `gh release download`, then `curl -F files=@...` to api.bitbucket.org downloads with
  `Authorization: Bearer $BITBUCKET_TOKEN` (3 tries per file). No secret: warning, exit 0. The
  session's own Bitbucket credential (git, bitbucket.org) gets 401 on the API, so it cannot upload.
  User must add the GitHub secret `BITBUCKET_TOKEN`; then rerun the release job of the newest tag
  to test. Files are not deleted on Bitbucket (about 0.5 GB per release: watch the storage).
  Tag by `tag-release.yml` from commit "Release v1.1.0-rc26".
- `v1.1.0-rc25` (2026-12-17, user: "add back macos build for config generator and flasher"): the 2
  Flasher macOS matrix entries are on again; new entry `config_generator` / `macos` (macos-15,
  package `-macOS.zip`, universal .app). Config Generator `store_io.dart`: `programPath`/`programFolder`
  (macOS: the folder of the .app); `isOtherProgramFolder` also finds an old .app. Release notes:
  macOS rows for both apps. macOS runners can be slow or cancelled: rerun-failed-jobs.
  Tag by `tag-release.yml` from commit "Release v1.1.0-rc25".
- `v1.1.0-rc24` (2026-12-17, user: "config generator use wrong directory for load and save csv. it
  went to SnatchPark_Mainboard_Config_Generator-v0.3.0-rc5 directory"): causes: prefs `workFolder`
  (saved by Choose Folder in an old version) was kept; the file dialogs had no start folder (Windows
  opens the last used folder). Fix: `isOtherProgramFolder` in `store_io.dart` (saved folder with the
  program file in it, not this program folder -> removed, default = this program folder);
  `Store.dialogFolder` (desktop: work folder) is `initialDirectory` of Load CSV, Save CSV, Add
  config files, Export ZIP. Test "a saved folder of an older version is not used".
  Tag by `tag-release.yml` from commit "Release v1.1.0-rc24".
- `v1.1.0-rc23` (2026-12-16, user: "rename flasher app from SnatchPark_Mainboard_Flasher_Flutter to
  SnatchPark_Mainboard_Flasher"): `PKG_BASE` in `build.yml` and the release notes (sections
  "Flasher (desktop)", "Flasher (Android)"). Program names, app id and store unchanged.
  Tag by `tag-release.yml` from commit "Release v1.1.0-rc23". Tag run 49788483499: all passed.
  Published 2026-12-16 11:53 UTC (pre-release, 6 files, new names). Tag on GitHub and Bitbucket.
- `v1.1.0-rc22` (2026-12-16, user: "increase windows height to make flash selected region button
  visible clearly without scrolling down"): measured with Roboto at 1280 wide: button text bottom
  718 px, so 720 hid it. `windows/runner/main.cpp`: 1280x960 (outer), clamped to the work area
  (SPI_GETWORKAREA / DPI). `linux/runner/my_application.cc`: 1280x920 (content), clamped to the
  monitor work area - 60. Tag by `tag-release.yml` from commit "Release v1.1.0-rc22".
  Tag run 49785572132: all passed. Published 2026-12-16 11:39 UTC (pre-release, 6 files). Tag on
  GitHub and Bitbucket. User check (rc23, Windows, 2026-12-17): window height OK, button visible.
- `v1.1.0-rc21` (2026-12-16, user: "can exclude macos for temporary?"): the 2 macOS entries of
  the `flutter-build` matrix in `build.yml` are commented out (note in the file). To build macOS
  again: remove the "#" and the release notes line "no package in this release".
  Tag by `tag-release.yml` from commit "Release v1.1.0-rc21". Tag run 49776462429: all passed.
  Published 2026-12-16 10:44 UTC (pre-release, 6 files). Tag on GitHub and Bitbucket.
  rc18 published after a rerun (macOS runner). rc19 published 10:47 UTC (12 files). rc20: Android
  jobs failed (Gradle plugin download error), rerun passed, published 10:54 UTC (8 files).
- `v1.1.0-rc20` (2026-12-16, user: "Desktop Flutter Flasher testing 1. ok ... 7. ok"):
  desktop Flasher PASSED, so (decision rc16 "Flasher after a test") the PySide6 Flasher GUI is removed:
  `SnatchPark_Mainboard_Flasher.py`, `.spec`, icons, CI job `flasher` (release needs draft,
  flutter-test, flutter-build), `tools/make_flow_fixture.py` (flow fixture frozen). Kept:
  `flasher_core.py`, `firmware_store.py`, `firmware_download.py`, `tools/` (CLI bundle,
  download_firmware.py). User guide `README.txt` moved to `flutter/apps/flasher/README.txt` and copied
  into every desktop package. Release notes: "Flasher (PySide6)" section replaced by
  "Flasher (Flutter, desktop)". Tag by `tag-release.yml` from commit "Release v1.1.0-rc20".
- `v1.1.0-rc19` (2026-12-16, user: "why windows version got strange characters in log?
  linux version no issue"): cause: Windows STM32_Programmer_CLI writes the bar as byte 0xDB (code
  page 437), decoded as UTF-8 -> "�". Fix: `CliProgrammer.decodeWindowsCli` (flasher_io.dart) and
  `decode_cli` (flasher_core.py) on Windows; `blockCount`/`block_count`: a line of only blocks is a
  bar line (hidden, percent = blocks in the step, max 100). Progress vector has 2 block lines.
  Tag by `tag-release.yml` from commit "Release v1.1.0-rc19".
- `v1.1.0-rc18` (2026-12-16, user: "log area hidden because of window resolution. i need
  to maximise the window or extend window height"): desktop `_wide` in `apps/flasher/lib/main.dart`
  is a `CustomScrollView`; the log sliver height is max(260, rest of the window). Widget test
  "desktop: short window scrolls, the log keeps its height". User asked "why no st-link tests
  button?": answer: Android only (it tests the phone USB ST-LINK code); desktop uses STM32_Programmer_CLI.
  Tag by `tag-release.yml` from commit "Release v1.1.0-rc18".
- `v1.1.0-rc17` (2026-12-16, user: "application firmware has renamed. format like
  Application_GatedANPR. Later upcoming new application firmware Application_Baylock. need handle
  both"): `SYSTEMS`/`systems` (Gated/ANPR -> GatedANPR, Baylock -> Baylock), `file_part`/`filePartFor`,
  `firmware_files(..., system)` (old name = Gated/ANPR; index system empty = Gated/ANPR), "System"
  combo in both Flashers (setting `fw/system`). Fixtures: Gated and Baylock files. Live check with the
  user's flasher key (key not stored anywhere): 24 files, 4 configs (`mb_id`), V8.8.0 GatedANPR
  selected. The user pasted the key in the chat: advise to delete it and make a new one.
  Tag by `tag-release.yml` from commit "Release v1.1.0-rc17".
  Tag run 49761179753: macOS-AppleSilicon cancelled (no runner); rerun: all passed. Published
  2026-12-16 09:35 UTC (pre-release, 12 files). Tag on GitHub and Bitbucket.
- `v1.1.0-rc16` (2026-12-16, user: "since flutter version has completed, remove pyside6
  version. both version config and flasher"; answers: "Flasher after a test", "Keep the scripts"):
  PySide6 Config Generator GUI removed (files and CI job `build`, release notes "Fallback" section).
  Scripts, list.csv and README.txt stay (fixture reference for `tools/make_fixtures.py`).
  DONE in rc20: remove the PySide6 Flasher (`SnatchPark_Mainboard_Flasher`, CI job `flasher`) after the user's
  first real board flash with the desktop Flutter Flasher passes. Note: tools/make_flow_fixture.py and
  make_fixtures.py use the Python `flasher_core.py`: keep the fixtures (or move the Python core to
  tools/) when the Flasher folder goes. Tag by `tag-release.yml` from commit "Release v1.1.0-rc16".
  Tag run 49753644935: macOS-AppleSilicon jobs cancelled 2 times (no runner); third run passed.
  Published 2026-12-16 09:10 UTC (pre-release, 12 files: no Fallback packages). Tag on GitHub and Bitbucket.
- `v1.1.0-rc15` (2026-12-16, user: "download firmwares only 5 newest latest for bootloader,
  update and application", "configs download all"; answers: "5 versions per board", "Delete them"):
  `newestFirmwares` (Dart) / `newest_firmwares` (Python): group = kind + display_type + system, the 5
  highest version numbers (same number: newer upload), all formats of a kept version. After the
  download, index files not kept are deleted (`FileStore.delete`), only with 0 failures and not
  stopped. Configs: all. Tag by `tag-release.yml` from commit "Release v1.1.0-rc15".
  Tag run 49749874702: macOS-Intel cancelled (no runner in 15 min); rerun: all passed. Published
  2026-12-16 08:36 UTC (pre-release, 14 files). Tag on GitHub and Bitbucket.
- `v1.1.0-rc14` (2026-12-16, user: "flasher api has changed. update"): OTA server
  v2.0.0-rc.1 (monarsh/Mainboard-OTA-Firmware commit 8b5c556) renamed pole to mainboard: config list
  field `mb_id` (was `pole_id`; the `?pole_id=` filter gives 400). Both Flashers read `mb_id`, then
  `pole_id` (older server). The Flashers send no config filter. Tag by `tag-release.yml` from commit
  "Release v1.1.0-rc14". Tag run 49745944099: first try flasher android failed (Maven Central
  429); rerun of failed jobs: all passed. Published 2026-12-16 07:58 UTC (pre-release, 14 files). Tag on GitHub and Bitbucket.
- `v1.1.0-rc13` (2026-12-16, user asked if the download follows FLASHER_API.md of
  monarsh/Mainboard-OTA-Firmware): base URL `/mbfirmware` (was `/firmware`, 308 redirect), old saved
  default URL changed (`serverBase` / `server_base`), 502 message. Checked as before: list without
  filter (all kinds, formats, versions), SHA-256 of X-Firmware-SHA256 and of the list, CRC16, configs:
  list + `/hex` per pole (no `/txt`: the SD card file is not used by the Flasher).
  Tag by `tag-release.yml` from commit "Release v1.1.0-rc13".
  Tag run 49742918918: first try config_generator android failed (Maven Central 429); rerun of
  failed jobs: all passed. Published 2026-12-16 07:39 UTC (pre-release, 14 files). Tag on GitHub and Bitbucket.
- `v1.1.0-rc12` (2026-12-16, user: "start phase 7"): Android production APK: release notes
  section "Flasher (Flutter, Android)", no "test build" text, phase comments removed. See "Phase 7
  status" in `PLAN_Flutter.md`. Tag by `tag-release.yml` from commit "Release v1.1.0-rc12".
  Tag run 49739907312: all jobs passed. Published 2026-12-16 07:11:27 UTC (pre-release, 14 files). Tag on GitHub and Bitbucket.
- `v1.1.0-rc11` (2026-12-16, after phase 6d test 6): cable out is found also when Android
  removes the ST-LINK late (device list checked up to 1 s); other USB errors end with "Check the USB
  OTG cable and the ST-LINK." Tag by `tag-release.yml` from commit "Release v1.1.0-rc11".
  Tag run 49734031461: all jobs passed. Published 2026-12-16 06:32 UTC (pre-release, 14 files). Tag on GitHub and Bitbucket.
- `v1.1.0-rc10` (2026-12-16, after phase 6d test 5): SWD status names in the log
  (`StlinkSwdError`), line "The board does not answer on SWD ..." after an SWD error, voltage read up
  to 3 times. Tag by `tag-release.yml` from commit "Release v1.1.0-rc10".
  Tag run 49713539057: all jobs passed. Published 2026-12-16 04:05 UTC (pre-release, 14 files). Tag on GitHub and Bitbucket.
- `v1.1.0-rc9` (2026-12-15, user: "start phase 6d. Add clear log button too"): failure
  recovery (cable out, power off: clear errors, first error kept, clean new run), Under Reset flash
  size fix, Clear Log. See "Phase 6d status" in `PLAN_Flutter.md` (code and test list).
  Tag by `tag-release.yml` from commit "Release v1.1.0-rc9".
  Tag run 49526094495: all 17 jobs passed. Published 2026-12-15 11:27 UTC (pre-release, 14 files). Tag on GitHub and Bitbucket.
- `v1.1.0-rc8` (2026-12-15, user: "need export log to file"): Copy Log and Save Log
  (`Logs/flasher-log-<time>.txt`; Android: then the share menu, package share_plus 13.3.1) in the
  Flasher screen and the ST-LINK Tests page. Tag by `tag-release.yml` from commit "Release v1.1.0-rc8".
  Tag run 49513004612: all jobs passed. Published 2026-12-15 (pre-release, 14 files). Tag on GitHub and Bitbucket.
- `v1.1.0-rc7` (2026-12-15, user: "start phase 6c-2"): Android runs the desktop Flasher
  screen with `UsbProgrammer` (flash regions, erase chip, download, browse). See "Phase 6c-2 status"
  in `PLAN_Flutter.md`. Tag by `tag-release.yml` from commit "Release v1.1.0-rc7".
  Tag run 49494772429: first try 2 jobs failed (config_generator android: Maven Central 429 Too Many
  Requests; macOS-AppleSilicon: no runner). Rerun of failed jobs: all passed. Published 2026-12-15
  (pre-release, 14 files). Tag on GitHub and Bitbucket.
- `v1.1.0-rc6` (2026-12-15, user said "start phase 6c"): phase 6c-1, Android "Erase/Write
  Test" of sector 1 (erase, check 0xFF, write back, check, reset). See "Phase 6c status" in
  `PLAN_Flutter.md`. Tag by `tag-release.yml` from commit "Release v1.1.0-rc6".
  Tag run 49490247614: all jobs passed (push build of the same commit cancelled by tag-release).
  Published 2026-12-15 (pre-release, 14 files). Tag on GitHub and Bitbucket.
- `v1.1.0-rc5` (2026-12-15, user asked; tag by `tag-release.yml` from commit "Release v1.1.0-rc5"): progress bar during erase and flash (both Flashers),
  Flutter Flasher lag fix. Rules: `progress.dart` = `flasher_core.Progress` (vector
  `tests/progress_vector.json`, `tools/make_progress_vector.py`; test `progress_test.dart`). Each CLI
  command (-r, -e, -w, -v; none = connect) is a step. A step ends on a STEP_LINES line or at the next
  CLI run. In a step: CLI percent ("] 45%"), else time (up to 90 %; tau 3 s, 10 s for "-e all").
  Flash args have no `-q` now (fixtures changed). Progress bar lines are not logged. Lag cause: the
  pointycastle GCM GHASH (about 1 MB/s) on the UI thread, at each file check. Fix: own GCM in
  `firmware_store.dart` (4-bit GHASH tables, 64-bit ints; same bytes as pointycastle, tested), a
  plain-bytes cache in `readStoreFile` (path + time + size), a check cache in `FlasherState.checkRow`,
  50 ms redraw throttle while busy, `bar` ValueNotifier for the bar. Not tested with a real CLI on a
  board yet: the real CLI percent format (`] %3d%%`) is from the CLI binary strings.
  Main build of a1cf9fc (run 49476243758): all jobs passed. Tag run 49476261972 (workflow_dispatch):
  all jobs passed. Published 2026-12-15 06:15 UTC (pre-release, 14 files). Tag on GitHub and Bitbucket.
- `v1.1.0-rc4` (2026-12-14): encrypted firmware store in both Flashers, test firmware removed
  from the repo and its history. Main build of 597928f (run 49272882665): all jobs passed, with the
  secret FIRMWARE_STORE_KEY. Tag on commit "Release v1.1.0-rc4" (6fc1ca2), made by `tag-release.yml`
  (first use). Tag run 49445825838 (workflow_dispatch): all jobs passed. Published 2026-12-15 02:31 UTC
  (pre-release, 14 files). Linux PySide6 package: program + README.txt + STM32CubeProgrammer, no FirmwareFiles.
- `v1.1.0-rc3` (2026-12-14): config CRC check of the sector 1 read in both Flashers.
  Main build of 76b923d (run 49264320756): all jobs passed. Tag on commit "Release v1.1.0-rc3" (2a6e77b), on GitHub (user) and Bitbucket.
  Tag run 49266701455: all jobs passed. Published 2026-12-14 (pre-release, 14 files).
  Open: the user decides on a tag workflow (GitHub Actions makes the tag after a "Release vX"
  commit), because this session cannot push tags to GitHub.
- `v1.1.0-rc2` (2026-12-14): phase 6b, Android "Read Sector 1" (read only). Main build of
  fa87dd2 (run 49249636143): all jobs passed (macOS-Intel re-run: GitHub runner capacity). Tag on the
  commit "Release v1.1.0-rc2" (8738c6c), on GitHub (user) and Bitbucket.
  Tag run 49255134654: all jobs passed. Published 2026-12-14 09:43 UTC (pre-release, 14 files).
- `v1.1.0-rc1` (2026-12-14): phase 6a, the Flutter Flasher Android APK (Detect Board only) is
  in the release now. Tag run 49245795565: all jobs passed. Published 2026-12-14 08:48 UTC
  (pre-release, 14 files = 13 + `SnatchPark_Mainboard_Flasher_Flutter-v1.1.0-rc1-Android.apk`).
  The user pushed the GitHub tag.
- `v0.3.0-rc8` (2026-12-10), tag on commit "Release v0.3.0-rc8": Flasher for all platforms
  (PySide6: Linux, Windows, macOS x2; Flutter desktop test build: Linux, Windows, macOS x2).
  Tag run 48508044132: all 17 jobs passed. Published 2026-12-10 08:55 UTC (pre-release, 13 files:
  5 Config Generator, 4 PySide6 Flasher, 4 Flutter Flasher). macOS zips checked: app + STM32CubeProgrammer
  (CLI 2.24.0) + FirmwareFiles. Not tested on a Mac or a real board yet.
- Tag pushes: GitHub refuses tag pushes from any Claude cloud session (HTTP 403 or disconnect, also the
  git tag API). It is a rule of the session's GitHub proxy; a new session does not change it.
  Since 2026-12-15 `.github/workflows/tag-release.yml` makes the tag (user asked for a workaround).
  Before: the user pushed the tags from their PC.
- `v0.3.0-rc7` (2026-12-08): published, 7 files, checked by Claude. Not tested by the user.
- `v0.3.0-rc6`: draft only, never published (Windows Flutter builds failed before fix `5e61efd`).
  The draft release and tag still exist. Ask the user before you delete them.
- Last tested by the user: `v0.3.0-rc5`.

## CI and runners
- Runners (2026-12-10): GitHub-hosted only (repo is public). The self-hosted runners (`RnD-PC ...`)
  are no longer used. `runner-probe.yml` is removed. User decision 2026-12-14: keep the self-hosted runners in the repo settings.
  Do not ask again. No workflow uses them.
- Linux jobs run in an `ubuntu:22.04` container on ubuntu-latest (glibc 2.35 for older Linux PCs).
  Python in the container: `astral-sh/setup-uv` (setup-python needs glibc 2.38). Run pip and
  PyInstaller with `python -m`. Android jobs run without a container.
- macOS runners (user 2026-12-17, since v1.1.0-rc30: "if free then build with macOS. if not free
  then exclude macOS build"): job `release` no longer needs `flutter-build`. It starts with the builds,
  polls the run's jobs (step "Wait for the builds"), waits for macOS jobs in progress, and excludes
  macOS jobs still queued `MACOS_WAIT` (10) minutes after the other builds end. It publishes with a
  marked line on top of the notes (`<!-- macos-excluded -->`), uploads to Bitbucket, then cancels the
  run (step "Stop the queued macOS jobs"), so the run shows "cancelled". A macOS job that starts late
  does not upload on attempt 1. To add macOS later: rerun-failed-jobs (attempt 2 uploads, the release
  job runs again and removes the marked line). A non-macOS failure or a macOS "failure" (not
  "cancelled") keeps the draft.
- macOS jobs: PySide6 Flasher on `macos-15` (Apple Silicon) and `macos-15-intel`. The Flutter Flasher
  macOS app is universal, built twice on `macos-15`, once per CLI bundle.
- macOS CLI bundles made 2026-12-10 by `cli-bundle.yml` (runs 48470927889, 48470930777). The CLI
  needs the Qt frameworks in `bin/`; `make_cli_bundle.sh` copies them. The bundle test (`--version`) passed.
  Not tested on a real Mac.
- Test build of `main` dc39a63 (run 48471295789): all jobs passed except Config Generator Android
  (Maven 429 Too Many Requests, a server limit, not the code). If it happens again: rerun failed jobs.
- Tag builds: job `draft` makes the draft release; builds upload with `gh release upload`; job
  `release` publishes only when all jobs pass.
- Builds without a tag: GitHub artifacts, kept 7 days (no runner folder, no `ci-windows-relay`).
- Android APK: signed with the release key from GitHub secrets (`ANDROID_KEYSTORE_*`). CI checks the
  certificate SHA-256 in `flutter/android_cert_sha256.txt`. The key file is on the user's PC only.

## How to test
- Flutter 3.50.1 (`FLUTTER_VERSION` in `build.yml`).
- `cd flutter/packages/snatchpark_core && dart analyze && dart test` (120 tests; the flow test needs
  python3, Linux or macOS).
- `cd flutter/apps/flasher && flutter test`; `cd flutter/apps/config_generator && flutter test`.
- `python3 tools/make_fixtures.py --check` (CI). After a change in the Python core:
  `python3 tools/make_fixtures.py`, and change the Dart code to match.
- After a change in the PySide6 flash flow or its texts: `python3 tools/make_flow_fixture.py`
  (needs PySide6, runs the PySide6 Flasher offscreen), and change `flash_flow.dart` to match.
- The user's PC has no CMake and no Mac: desktop builds are tested only in CI.

## Open items
0. Bitbucket mirror done 2026-12-08: `main` (165bbd4) and all 7 tags. Keep it in step (rule 6a).
1. rc8 test by Claude (2026-12-14), Linux under Xvfb: all 4 programs start and show v0.3.0-rc8
   (Config Generator, Fallback, PySide6 Flasher, Flutter Flasher). Bundled CLI 2.24.0 runs (Linux).
   Windows zips: content checked only (program names, list.csv, CLI 2.24.0, FirmwareFiles); not run.
   Linux needs libegl1 (all 4) and libgles2 (Flutter): standard on desktop PCs, not in the notes yet.
   Before: rc8 is published and checked by Claude. The user tests rc8 (macOS on a real Mac, Flutter Flasher on a board).
2. Self-hosted runners: the user keeps them (decision 2026-12-14). Do not ask again.
3. Real board flash with the Flutter Flasher (user).
4. Phase 6a: GO (2026-12-14). Optional user tests: mode Under Reset, other phones, ST-LINK clones.
   Phase 6b: code done, in `v1.1.0-rc2`. Phone test 2026-12-14: Read Sector 1 OK, Normal and Under
   Reset give the same SHA-256 (7dfc1a2e...7812c3f, see `PLAN_Flutter.md`). CLI compare: the CLI reads
   on the user's PC are not stable (3 different reads, lost or copied bytes); the phone read has a good
   config CRC. Phase 6b: PASSED 2026-12-15 (4 reads with `st-flash --freq=100k` = phone SHA-256
   7dfc1a2e...7812c3f; indirect evidence of 2026-12-14 was not accepted). Phase 6c-1 (Erase/Write
   Test of sector 1): PASSED 2026-12-15 (user: board starts and works normally), in `v1.1.0-rc6`.
   6c-1 test: Result OK in Normal and Under Reset; SHA-256 after = before (7dfc1a2e...), config CRC
   good, board starts. Phase 6c-2 (flash the regions from the phone): PASSED 2026-12-15, in
   `v1.1.0-rc7`. User test 2026-12-15, Normal: full flash OK on 4 Inch (F407, about 26 s) and 10 Inch (F42x, about 20 s). Both boards
   start (user). Read Sector 1 after: OK on both (config, metadata 7.1.2). Erase Chip + flash again (10 Inch): OK. Board starts after it: OK. Under Reset flash: OK (first UR connect showed Flash size 0 KBytes). Board starts after it: OK. Phase 6d: PASSED 2026-12-16 (code in `v1.1.0-rc9`..`rc11`, test list in `PLAN_Flutter.md`). Test 1: OK. Tests 2 and 3 (UR, flash size fix, Erase Chip + flash, board starts): OK. Full flashes: 2 of 20. Test 4 (cable out, flash again): OK. Test 5 (power off): recovery OK, message fixed in rc10. Test 6 (cable out in Erase Chip): recovery OK, message fixed in rc11. Board starts after tests 4-6. Full flashes OK: 5 of 20. Test 5 with rc11: message OK, board starts. Full flashes OK: 6 of 20. Test 6 with rc11: message OK, board starts. Tests 1-6 PASSED. Full flashes OK: 7 of 20. Test 7 (Clear Log): OK. Tests 1-7 PASSED. 20 of 20 full flashes OK, 0 failed. Phase 7: PASSED 2026-12-16 (rc17 flash OK, board starts). Open: desktop Flutter Flasher real flash (then remove the PySide6 Flasher), production release when the user asks. Cause of the bad PC reads: a loose wire on the ST-LINK (user, 2026-12-15), now fixed.
   Config CRC check of the sector 1 read (both Flashers): done in `v1.1.0-rc3` (user asked 2026-12-14).
   Encrypted firmware store (both Flashers, user decision 2026-12-14: encrypted files in a hidden
   folder, keep Browse): code done for `v1.1.0-rc4`. Details: "Firmware store" in
   `SnatchPark_Mainboard_Flasher/handover.md`. Needs the GitHub secret `FIRMWARE_STORE_KEY` (the user
   adds it; tag builds fail without it). Do not change the secret later: stores of users stop opening
   (they must download again). `SnatchPark_Mainboard_Flasher/FirmwareFiles`
   (12 test firmware files) removed from the repo 2026-12-14 (user); removed from the git history
   too (user decision "full rewrite", 2026-12-14): git filter-repo removed
   `SnatchPark_Mainboard_Flasher/FirmwareFiles` and `HexBinFiles` from all commits. Force-pushed:
   GitHub branches `main`, `runner-probe`, `claude/fervent-ramanujan-rud9vu`; Bitbucket `main` + all
   9 `v*` tags. The user force-pushed the 9 rewritten `v*` tags to GitHub (2026-12-14). Checked: GitHub tags =
   Bitbucket tags; a fresh GitHub mirror has no firmware file in any commit; releases kept their files.
   New main after rewrite: 597928f (old 67c4446). Tag `stm32cubeprog-cli` did not change.
   Old clones must be cloned again. GitHub may show old commits by ID until GitHub Support purges them. Secret `FIRMWARE_STORE_KEY`: added by
   the user 2026-12-14.
   Flow fixture: regenerate with PySide6 in a venv (`QT_QPA_PLATFORM=offscreen python tools/make_flow_fixture.py`). Pass → phase 6c (erase), after the user says go.
5. Ask the user: delete the `v0.3.0-rc6` draft and tag? Merge or delete branch `runner-probe`?
   Delete the draft release `ci-windows-relay` (not used any more)?
