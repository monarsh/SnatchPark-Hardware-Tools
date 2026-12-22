# Releases — SnatchPark Hardware Tools

Versions follow semantic versioning. A tag with "-" (for example `v0.3.0-rc7`) is a pre-release.
CI copies the section of the tag into the GitHub release notes. A tag without a section fails the build.

## v2.2.1 (2026-12-22)
Production release. It concludes v2.2.1-rc1. No app change.
- Build (Bitbucket Downloads): keeps 3 versions: the 2 newest production releases and the
  newest rc. Files of a kept release that are missing on Bitbucket are uploaded again from its
  GitHub release (build and the manual clean-up workflow).

## v2.2.1-rc1 (2026-12-22)
- Build (Bitbucket Downloads): keeps 3 versions: the 2 newest production releases and the
  newest rc (user: "keep 3 latest versions. 2 from production and 1 from rc"). Was: the 2
  newest releases, rc or production.
- Build: files of a kept release that are missing on Bitbucket are uploaded again from its
  GitHub release (also in the manual "Bitbucket Downloads clean-up" workflow). This brings
  back the v2.0.0 files.
- No app change.

## v2.2.0 (2026-12-21)
Production release. It concludes v2.1.0-rc1 and v2.2.0-rc1.
- Config Generator: the sync sends only the fields you changed since the last download or
  send. A change of another user to another field stays. Both changed the same field: your
  value is sent. CSV rows and new rows with an ID on the server send every field that differs.
- Flasher: Sign In starts "Download Firmwares" by itself (after the self-update check).
- Flasher: each download deletes the local internal configs that are no longer on the server
  (per system folder; not when stopped; a config still on the server stays). A deleted
  selected config is no longer selected.

## v2.2.0-rc1 (2026-12-21)
- Flasher: Sign In starts "Download Firmwares" by itself (user: "auto download at sign in").
  The self-update check runs first.
- Flasher: each download deletes the local internal configs that are no longer on the server
  (user: "delete local configs not on server").
  - Per system folder (gated, baylock). The log has a `DELETE` line for each file and the
    count.
  - A config whose download failed but is still on the server stays.
  - A stopped download deletes nothing.
  - A selected config that was deleted is no longer selected (no other config is selected by
    itself).

## v2.1.0-rc1 (2026-12-21)
- Config Generator: the sync sends only the fields you changed (user: "send only changed
  fields to server").
  - Each server row keeps its server values from the last download or send. The send compares
    your row with them, not with the server row.
  - Example: another user changes the IP on the server, you change the Language. Only the
    Language is sent. The other user's IP stays.
  - Both changed the same field: your value is sent (the last change wins).
  - CSV rows and new rows with a Mainboard ID already on the server still send every field that
    differs from the server.

## v2.0.0 (2026-12-21)
Production release. It concludes v2.0.0-rc1.
Breaking change (MAJOR): the programs need OTA server v3.0.0 or newer.
- Flasher and Config Generator: Sign In asks for the email of the OTA portal user, not the
  user name. An old saved user name is not filled in. The OTA portal user needs an email.
- The top bar and the Flasher log show the display name of the user. A saved session keeps
  it after a restart.
- HTTP 400 (user name sent) and 401 have clear messages.
- Python `download_firmware.py`: `SNATCHPARK_EMAIL`; `sign_in(email, password)`.
- Programs older than v2.0.0-rc1 cannot sign in to server v3. A program with a saved session
  can still update itself; others need one install by hand.

## v2.0.0-rc1 (2026-12-21)
Breaking change (MAJOR): the programs need OTA server v3.0.0 or newer (user: "config and
flasher api have been updated", server v3.0.0-rc.1).
- Flasher and Config Generator: Sign In asks for the **email** of the OTA portal user, not
  the user name. The sign-in sends `{"email", "password", "app"}`.
  - An old saved user name is not filled in. Type the email one time.
  - The OTA portal user needs an email (admin: Users page). Without one, the sign-in fails.
  - HTTP 400 (user name sent) and 401 have clear messages.
- The top bar and the Flasher log show the **display name** of the user (`user.display_name`
  of the sign-in answer), not the email. A saved session keeps it after a restart.
- Python `download_firmware.py`: `SNATCHPARK_EMAIL` (old `SNATCHPARK_USER` still read, must
  be an email). `firmware_download.sign_in(email, password)` sends `email`.
- Before the server deploy: older programs cannot sign in to server v3 (HTTP 400). A program
  with a saved session can still get this update by the self-update; others need one install
  by hand.

## v1.2.0 (2026-12-21)
Production release. It concludes v1.2.0-rc1 and one CI fix made after it.
- Config Generator: the tables download from the OTA server every 5 seconds while signed in.
  Changes from other users and the OTA portal show without Sync Now. The table changes only
  when the server data differs. The download skips while your changes wait to be sent or rows
  were not sent. After a failed send, the next timed download tries the send again. Sign Out
  stops it.
- Build (Bitbucket clean-up): for a production tag, the files of the rc with the same version
  were kept. Fixed. Drafts do not count as newest releases.
- Build (tag workflow, after rc1): only the "Release vX" commits of the new push get a tag. A
  deleted old rc tag is not made again (before, the last 20 commits were checked).

## v1.2.0-rc1 (2026-12-21)
- Config Generator: the tables download from the OTA server every 5 seconds while signed in
  (user: "add download every 5 seconds"). Changes from other users and the OTA portal show
  without Sync Now.
  - The table changes only when the server data differs (no change, no redraw).
  - It skips while your changes wait to be sent (2 seconds after a change) or rows were not
    sent, so a download never overwrites your changes.
  - After a failed send, the next timed download tries the send again.
  - Sign Out stops it.
- Build (Bitbucket clean-up): for a production tag, the files of the rc with the same version
  were kept ("-v1.1.0-" matched "-v1.1.0-rc49-"). Fixed. Drafts do not count as newest releases.

## v1.1.0 (2026-12-18)
Production release. It concludes the pre-releases v0.3.0-rc4 to v0.3.0-rc8 and v1.1.0-rc1 to
v1.1.0-rc50 (v0.3.0-rc6 was not published). The notes of each pre-release are below.

### Flasher (Flutter: Windows, Linux, macOS, Android)
- The Flutter Flasher replaces the PySide6 Flasher (removed in rc20). Real board tests passed on
  Windows and Linux. macOS packages: `-macOS-AppleSilicon` and `-macOS-Intel` (not tested on a Mac).
- Android APK: flashing over an ST-LINK/V2 on USB OTG (phases 6a to 7), Read Sector 1, config CRC
  check, failure recovery when the cable goes out, SWD error names in the log.
- Desktop: each package has STM32_Programmer_CLI. The progress bar moves during the erase and
  the flash. Before the erase, the Flasher checks the config CRC in sector 1 and saves a backup.
- Selections: Board and System (Gated/ANPR or Baylock). The Internal Config list shows only the
  configs of the selected System.
- Download Firmwares (OTA server `https://fware.snatchpark.com/mbfirmware`, flasher API v2.0.0):
  the 5 newest versions of each kind and all internal configs. Files are stored encrypted with a
  key bound to the PC. Older files are deleted.
- Copy Log and Save Log buttons. The window opens higher on Windows and Linux.
- Package files: `SnatchPark_Mainboard_Flasher-<tag>-<platform>`.

### Config Generator (Flutter: Windows, Linux, macOS, Android)
- The Flutter Config Generator replaces the PySide6 version (removed in rc16).
- Tabs by system: Gated/ANPR System (SD Card Config, Internal Config) and Baylock System
  (SD Card Config). The first column is "Mainboard ID".
- Sync with the OTA server (Configs API): Sign In downloads the tables. Each change goes to the
  server 2 seconds later. A removed row is deleted on the server. Sync Now sends and downloads.
- No automatic `list.csv`. Load CSV, Save CSV and Export ZIP stay.
- The save folder (`Config_Files`) is in the program folder (macOS: next to the .app).

### Both programs
- Sign In with an OTA portal user account. One session per user and program. The session stays
  after the program closes. Sign In and Sign Out buttons at the top.
- HTTP 401 opens a "signed out" dialog with the reason. The Flasher deletes all downloaded files
  at each sign-out.
- Self-update at each start (or after Sign In) from the OTA server Tools page. SHA-256 check.
  Desktop: a script installs the new version and renames the program folder to the new version.
  Android: the installer opens the APK.

### Build
- GitHub-hosted runners (public repository). A busy macOS runner does not block the release.
- After each release, CI copies the 9 files to Bitbucket Downloads and keeps the 2 newest versions.

## v1.1.0-rc50 (2026-12-18)
- Config Generator and Flasher self-update: the program folder gets the new version in its name
  (user: "parent folder also renamed follow new version"). For example
  `SnatchPark_Mainboard_Flasher-v1.1.0-rc50-Windows` becomes `...-v1.1.0-rc51-Windows`.
  - Only a folder with the package name is renamed. Other folder names stay.
  - If a folder with the new name is there, or the rename fails, the old name stays.
  - The new version starts from the renamed folder.
  - rc48 and rc49 do not rename: the rename starts with updates made by rc50.

## v1.1.0-rc49 (2026-12-18)
- Config Generator: the user name and the Sign In / Sign Out button are now before the save
  folder button at the top (user: "relocate user name and sign in/out button before save
  folder").

## v1.1.0-rc48 (2026-12-18)
- Config Generator and Flasher: self-update at each start (user: "config generator and flasher
  have self update everytime both run. get new update from OTA Tool page"). OTA server
  v2.0.0-rc.20 app update API.
  - With a saved session the check runs at the start, else after Sign In. Once a run.
  - A dialog offers the newer version. Update downloads it and checks the SHA-256.
  - Windows, Linux, macOS: the program closes. A script copies the new files over the program
    folder (Config_Files, Backups and the downloads stay) and starts the new version.
  - Android: the Android installer opens the APK.
  - The Flasher log shows the result of the check.
  - Install rc48 by hand one time. Later versions come by the self-update.

## v1.1.0-rc47 (2026-12-18)
- Flasher: the Internal Config list shows only the configs of the selected System (user:
  "internal config mixed with both systems. must filtered by system").
  - Download Firmwares keeps the Gated/ANPR and the Baylock configs in two folders:
    InternalConfigs/gated and InternalConfigs/baylock.
  - A change of System changes the list. A downloaded config of the other system is no longer
    selected.
  - The next download deletes the old mixed files (InternalConfigs itself).
- OTA server v2.0.0-rc.20 (app update API, `/api/flasher/update`, `/api/configs-api/update`):
  checked. The self-update comes in a next version.

## v1.1.0-rc46 (2026-12-18)
- Flasher: each sign-out deletes all downloaded files (user: "if sign out flasher, delete all
  existing downloads"; user choice: Sign Out and 401). This means the downloaded firmwares and
  internal configs in the firmware store. Sign Out asks first. A 401 during a download deletes
  the files when the download stops. Files selected with Browse... stay.

## v1.1.0-rc45 (2026-12-18)
- Config Generator: no automatic `list.csv` (user decision: option B). The OTA server holds
  the configs.
  - The tables start empty. Sign In downloads them from the server.
  - Generate Config Files no longer saves `list.csv` or `baylock_list.csv`.
  - Load CSV and Save CSV still import and export a table. The ZIP still has the tables.
  - The packages no longer have a default `list.csv`. Old `list.csv` files in your folders stay;
    the program does not read them. Use Load CSV to send one to the server.
  - A new save folder no longer clears the tables (that cleared the server configs too).

## v1.1.0-rc44 (2026-12-18)
- Config Generator: the Baylock table tab is named SD Card Config too (user: "baylock config use
  also name SD Card config"). Tabs: Gated/ANPR System > SD Card Config, Internal Config.
  Baylock System > SD Card Config.

## v1.1.0-rc43 (2026-12-18)
- Build: Bitbucket Downloads keeps the 2 newest versions, rc or production (user: "keep 2 latest
  versions only. including rc and production release"). The clean-up deletes all other files.
  It runs only when the build's tag is one of the 2 newest GitHub releases.

## v1.1.0-rc42 (2026-12-18)
- Build (Bitbucket clean-up): the newest release is now found by creation time. In rc41 the
  GitHub list order gave v0.3.0-rc6 as the newest, so nothing was deleted.

## v1.1.0-rc41 (2026-12-18)
- Build: Bitbucket Downloads keeps only the newest release (user: "delete all previous
  bitbucket downloads. keep latest only. including rc and production release"). After the
  upload, the release job deletes every file that is not of its tag. It does this only when its
  tag is the newest GitHub release. The new workflow "Bitbucket Downloads clean-up" does the same
  by hand (Actions > Run workflow).

## v1.1.0-rc40 (2026-12-18)
- Config Generator: sync with the OTA server, no Fetch from Server and Push to Server buttons
  (user: "use sync. download from server. every save and changes from config generator, sync
  back to server").
  - Sign In downloads both tables (Gated/ANPR and Baylock) from the server. A saved session
    downloads at the start. Changes made while signed out go first.
  - Each change (edit, Add Row, Duplicate, Remove Selected, Clear All, Load CSV) goes to the
    server 2 seconds later. A removed server row is deleted on the server. Remove Selected and
    Clear All ask first.
  - Rows with problems are not sent; the other rows are. The sync line under the toolbar shows
    the state. Details lists the rows not sent.
  - Sync Now sends the changes, then downloads again.
- Flasher and Config Generator: the sign-in sends the app (server v2.0.0-rc.13: one session per
  user and app). The same user can be signed in on the web page, the Flasher and the Config
  Generator at one time. A saved session of rc37/rc38 is not used: click Sign In again.
- Python Flasher download (`tools/download_firmware.py`): the sign-in sends `"app": "flasher"`.

## v1.1.0-rc39 (2026-12-18)
- Config Generator: tabs by system (user: "SD card and internal config for Gated/ANPR System.
  baylock config for Baylock System").
  - Gated/ANPR System tab: SD Card Config and Internal Config.
  - Baylock System tab: Baylock Config.
- Config Generator: the Internal Config tab reads Config_Files again each time it opens. Since
  rc27 the Baylock tab did this, not the Internal Config tab.

## v1.1.0-rc38 (2026-12-18)
- Flasher: when Download Firmwares gets HTTP 401, a dialog says "signed out" and why (user:
  "config generator got pop up when session 401 but flasher do not has pop up"). Before, only the
  log said it. Then click Sign In and Download Firmwares again.

## v1.1.0-rc37 (2026-12-18)
- Flasher and Config Generator: closing the program does not sign out (user: "The session stays
  open until you click Sign Out or any 401 from the server. Closing the program not sign out").
  The session token is saved in the program settings. The next start is still signed in (same
  server URL). Sign Out or an HTTP 401 deletes the saved token.

## v1.1.0-rc36 (2026-12-18)
- Flasher and Config Generator: Sign In and Sign Out buttons at the top (user: "there must be
  login and logout button. logout if session gets 401. cannott download if not login").
  - Sign In asks for the OTA portal user name and password. The user name shows next to Sign Out.
    The session stays until Sign Out or the program exit (the exit also signs out).
  - Download Firmwares (Flasher) and Fetch from Server / Push to Server (Config Generator) are off
    when not signed in.
  - Any HTTP 401 from the server signs out at once (no automatic sign-in). The Flasher log and a
    Config Generator message say why ("the session ended" or "signed in somewhere else").
  - Server Settings has only the server URL now. A new URL signs out.
  - Phone (narrow) screens: icon buttons for Sign In and Sign Out.

## v1.1.0-rc35 (2026-12-17)
- Build (Bitbucket Downloads upload): stops at the first HTTP 401 or 403 with a clear error (it
  tried each file 3 times before). First test with the user's secrets: HTTP 401 "API token must
  be used with an atlassian registered email": `BITBUCKET_USER` must be the Atlassian account
  email.

## v1.1.0-rc34 (2026-12-17)
- Flasher: the Server URL box in Server Settings was empty (user: "server url textbox is empty
  for flasher"). The sign-in dialog saved an empty URL. Now an empty URL is saved as the default
  `https://fware.snatchpark.com/mbfirmware`, and the box shows the URL in use.

## v1.1.0-rc33 (2026-12-17)
- Flasher and Config Generator: OTA server v2.0.0-rc.12 (one user, one session). When the same
  user signs in somewhere else, the server ends this session with 401 "Signed in elsewhere". The
  programs then stop and show "this user signed in somewhere else (browser or another program)".
  They do not sign in again, so two programs do not sign each other out. Other 401 answers
  ("Not authenticated") still sign in again one time. Python `firmware_download.py`: same message.
- Docs: a new OTA portal user needs no password change. Use one user for each program.

## v1.1.0-rc32 (2026-12-17)
- Config Generator (desktop): list.csv no longer opens in the folder of an old version (user:
  "list.csv still use rc3 directory"). A saved work folder is not used when it is gone (the app
  does not make it again), when it has a program of another version (also the old name
  `SnatchPark_Config_Generator`), or when it is (in) an old release package folder
  (`SnatchPark_Mainboard_Config_Generator-v...`). Then the folder of this version is used. A
  folder you selected elsewhere (for example Documents) stays.

## v1.1.0-rc31 (2026-12-17)
- Flasher and Config Generator: sign in with an OTA portal user account (user name and password).
  The OTA server has no API keys since v2.0.0-rc.11. The old flasher key and Configs API key are
  deleted from the settings.
  - An admin makes one user for each program (OTA portal: Users > Add user, role operator). Sign
    in once in a browser as that user and set a new password.
  - Server Settings: server URL, user name, password, "Remember password". Without a saved
    password, the program asks at each Download, Fetch or Push.
  - Each Download, Fetch or Push signs in, does the calls and signs out. If the session ends
    (401), it signs in again one time. A wrong password is not saved.
- Flasher: Download Firmwares also gets the Baylock internal configs (server paths
  `/api/flasher/configs/gated` and `/api/flasher/configs/baylock`).
- Config Generator: the Baylock Config tab has Fetch from Server and Push to Server (server type
  `baylock`). The server URL is the server root (`https://fware.snatchpark.com/mbfirmware`).
- Python script `tools/download_firmware.py`: `SNATCHPARK_USER` and `SNATCHPARK_PASSWORD` (or a
  password prompt) in place of `SNATCHPARK_FLASHER_KEY`.

## v1.1.0-rc30 (2026-12-17)
- Build: a busy macOS runner no longer blocks the release. The release job waits for the macOS
  jobs that have a runner. A macOS job still queued 10 minutes after the other builds end is left
  out: the release is published without it, and the notes say which macOS packages are missing.
  "Re-run failed jobs" builds them later and adds them to the release.

## v1.1.0-rc29 (2026-12-17)
- Config Generator: new tab "Baylock Config". Baylock mainboard list -> `config-<MainboardID>.txt`
  with Baylock keys (System `baylock`, Baylock Log Domain and Baylock Log TCP Port, no Begate or
  RS485 keys). Defaults and key order are the same as the sample `config-11.txt`
  (`tests/fixtures/baylock/`). Same choices and checks as Gated/ANPR.
- Config Generator: Baylock list is saved in `baylock_list.csv` (Gated/ANPR stays in `list.csv`).
  Export ZIP adds `baylock_list.csv`. The Internal Config tab also converts Baylock config files.
- Fetch from Server and Push to Server are only on the SD Card Config tab (the OTA server has no
  Baylock configs yet).

## v1.1.0-rc28 (2026-12-17)
- Config Generator: OTA server (Configs API). New buttons "Fetch from Server" and "Push to Server",
  and Server Settings (server button at the top: URL and Configs API key `spc_...`).
  - Fetch: the table gets every Gated/ANPR config on the server.
  - Push: compares the table with the server and shows the list first. New Mainboard IDs are
    added; changed rows send only the changed fields; a changed Mainboard ID of a fetched row
    renames the config. Nothing is deleted on the server.
- Config Generator: the first column is "Mainboard ID" (was "Pole ID"). The texts say
  "mainboard". Old CSV files with "Pole ID" still load; Generate Config Files saves list.csv with
  "Mainboard ID". The list.csv files in the repository and the bash script use "Mainboard ID".
- Android: the Config Generator has the Internet permission (for the OTA server).

## v1.1.0-rc27 (2026-12-17)
- Build (Bitbucket Downloads upload): also works with a personal Atlassian API token. Secrets
  `BITBUCKET_USER` (Atlassian account email) and `BITBUCKET_TOKEN` (API token with scope
  `write:repository:bitbucket`). No repository admin needed. `BITBUCKET_TOKEN` alone is still a
  repository access token.

## v1.1.0-rc26 (2026-12-17)
- Build: after the GitHub release is published, CI copies its files to Bitbucket Downloads
  (bitbucket.org/bayzlinkapplication/hardwaretools/downloads). It needs the GitHub secret
  `BITBUCKET_TOKEN` (Bitbucket repository access token, "Repositories: Write"). Without it, CI
  shows a warning and uploads nothing.

## v1.1.0-rc25 (2026-12-17)
- Build: macOS packages are back. Flasher: `-macOS-AppleSilicon` and `-macOS-Intel`. Config
  Generator: new `-macOS.zip` (universal app). Both are not signed by Apple and not tested on a Mac.
- Config Generator (macOS): `list.csv` and `Config_Files` are next to the .app (not inside it).

## v1.1.0-rc24 (2026-12-17)
- Config Generator (Windows, Linux): a work folder saved by an older version (its program folder,
  for example `SnatchPark_Mainboard_Config_Generator-v0.3.0-rc5`) is not used. The program uses its
  own folder. A folder you selected without the program in it (for example in Documents) stays.
- Load CSV, Save CSV, Add config files and Export ZIP open in the work folder.

## v1.1.0-rc23 (2026-12-16)
- Flasher package files are renamed: `SnatchPark_Mainboard_Flasher-<tag>-<platform>` (was
  `SnatchPark_Mainboard_Flasher_Flutter-...`). The program, its settings and the firmware store do
  not change. Android: the new APK installs over the old app.

## v1.1.0-rc22 (2026-12-16)
- Flasher (Flutter, Windows and Linux): the window opens higher (Windows 960, Linux 920, was 720).
  "Flash Selected Regions" and part of the log show without a scroll. On a smaller screen the
  window takes the screen height (no task bar).

## v1.1.0-rc21 (2026-12-16)
- Build: no macOS packages for now. The macOS runners were often not free, so the release waited.
  Windows, Linux and Android packages do not change.

## v1.1.0-rc20 (2026-12-16)
- Flasher (Flutter, desktop): real board tests passed on Windows and Linux (7 of 7). It is now the
  desktop Flasher. Each desktop package has README.txt (user guide).
- Flasher (PySide6): removed. Use the Flutter Flasher (same firmware store, same downloads).
- The Python scripts stay: `tools/download_firmware.py` and the test fixture tools.

## v1.1.0-rc19 (2026-12-16)
- Flasher (Flutter and PySide6, Windows): the log shows no "�" lines. The Windows CLI writes its
  progress bar as code page 437 blocks. The Flasher now reads them and hides the block lines.
- The progress bar moves by the block count on Windows (about 100 blocks = 100 %), as by the
  percent on Linux and macOS.

## v1.1.0-rc18 (2026-12-16)
- Flutter Flasher (desktop): in a short window the page scrolls. The log keeps a height of 260 px
  and stays visible. In a high window the log fills the rest of the window, as before.
- The ST-LINK Tests page stays Android only. The desktop Flasher uses STM32_Programmer_CLI.

## v1.1.0-rc17 (2026-12-16)
- Flasher (PySide6 and Flutter): new selection "System" (Gated/ANPR or Baylock) next to Board. It
  selects the Application file. The Application files have new names, for example
  `V8.8.0_Application_GatedANPR_STM32F427IGT_10InchLCD.hex` and later `..._Application_Baylock_...`.
- Gated/ANPR also uses the old name without a system (`V7.1.2_Application_STM32F427IGT_10InchLCD.hex`).
  A file from the server is selected by its server data (kind, board, system).
- Bootloader and Update files do not change.
- Checked with the OTA server: 24 firmware files and 4 configs downloaded; Gated/ANPR selects
  V8.8.0 for both boards.

## v1.1.0-rc16 (2026-12-16)
- Config Generator: the PySide6 version (the "Fallback" package) is removed. Use the Flutter Config
  Generator (Android, Windows, Linux). The bash and .bat scripts stay in the repository
  (`SnatchPark_Mainboard_Config_Generator`), with no release package.
- The PySide6 Flasher stays until the desktop Flutter Flasher passes a real board flash.

## v1.1.0-rc15 (2026-12-16)
- Flasher (PySide6 and Flutter): Download Firmwares gets only the 5 newest versions of each kind
  (Bootloader, Update, Application) for each board (4 Inch, 10 Inch LCD) and, for Application,
  each system (Gated/ANPR, Baylock). Both formats (.hex, .bin) of a kept version are downloaded.
  Newest = highest version number.
- Older firmware files in the store are deleted after the download, only when all files are OK.
  If a download fails or is stopped, nothing is deleted.
- Internal configs: all are downloaded, as before.

## v1.1.0-rc14 (2026-12-16)
- Flasher (PySide6 and Flutter): follows the new flasher API of the OTA server (v2.0.0, "pole" is now
  "mainboard"). The config list gives the Mainboard ID in `mb_id`. The Flasher reads `mb_id` and
  downloads `InternalConfig-<mb_id>.hex`. With an older server it still reads `pole_id`.
  Without this change, Download Firmwares skipped every config of the new server.

## v1.1.0-rc13 (2026-12-16)
- Flasher (PySide6 and Flutter): the download server is now `https://fware.snatchpark.com/mbfirmware`,
  as in FLASHER_API.md. The old path `/firmware` worked only through a 308 redirect. A saved server
  URL with the old default path changes to the new path.
- HTTP 502 now has a message: "the server could not read the file from S3. Try again".

## v1.1.0-rc12 (2026-12-16)
- Flasher (Flutter, Android): production APK (phase 7). Phase 6d passed on the 4 Inch and 10 Inch
  boards: 20 of 20 full flashes, and the flash after a cable out or a power off.
- The release notes have their own section for the Android Flasher, with the install and use
  steps. The "test build" text is removed for Android. The desktop Flutter Flasher stays a test build.

## v1.1.0-rc11 (2026-12-16)
- Flasher (Flutter, Android): when the USB cable goes out, the app now waits up to 1 s for Android
  to remove the ST-LINK. Then the log says "The ST-LINK USB connection was lost". In the phase 6d
  test, the log said only "USB write failed (-1 of 16 bytes)".
- Other USB errors end with "Check the USB OTG cable and the ST-LINK."

## v1.1.0-rc10 (2026-12-16)
- Flasher (Flutter, Android): an SWD error of the ST-LINK now has its name in the log, for example
  "ST-LINK status 0x16: SWD DP error". After an SWD error the log says: "The board does not answer
  on SWD. The board power can be off, or a wire (SWDIO, SWCLK, GND) is loose." In the phase 6d
  test, the board power went off and the ST-LINK still read a voltage, so the rc9 power message did
  not come. The voltage is now read up to 3 times (200 ms apart).

## v1.1.0-rc9 (2026-12-15)
- Flasher (Flutter, Android): failure recovery for phase 6d. When the USB cable goes out during a
  run, the log says "The ST-LINK USB connection was lost". When the board loses its power, the log
  says "The board has no power now". When this happens after the erase started, the log says that
  the board can be empty now, and to click Detect Board and flash again.
- The first error is the error in the log. Errors of the clean-up steps do not hide it.
- A new run after a failure starts clean: the app drops an old answer of the ST-LINK.
- Under Reset: Detect Board shows the right flash size (it showed "0 KBytes"). After the detect,
  the firmware runs again.
- New button "Clear Log" (desktop and Android, also on the ST-LINK Tests page). It is off while a
  run is busy.

## v1.1.0-rc8 (2026-12-15)
- Flasher (Flutter, desktop and Android): new buttons "Copy Log" and "Save Log" above the log.
  Copy Log puts the full log in the clipboard. Save Log writes the full log to
  `Logs/flasher-log-<time>.txt` in the program folder (Android: the app folder), with the app
  version at the top. On Android, Save Log then opens the share menu (WhatsApp, Drive, e-mail).
- The ST-LINK Tests page (Android) has the same buttons.

## v1.1.0-rc7 (2026-12-15)
- Flasher (Flutter, Android): test APK for phase 6c-2. The phone has the full Flasher screen of the
  desktop: Detect Board, Erase Chip, Download Firmwares, Board and Format, the regions with Browse,
  Internal Config, Verify and Reset, Flash Selected Regions, the progress bar and the log.
- Flashing goes over the ST-LINK/V2 (USB OTG): per region erase, write and verify, then sector 1
  (config and metadata), then reset. All files are read and checked before the first erase.
- Files on the phone: the encrypted firmware store and the sector 1 backups are in the app folder
  (`Android/data/com.snatchpark.flasher/files`).
- The ST-LINK test page (Detect, Read Sector 1, Erase/Write Test) opens with the tool button at the top.
- Phone layout: one card per region, the page scrolls.

## v1.1.0-rc6 (2026-12-15)
- Flasher (Flutter, Android): test APK for phase 6c-1. New button "Erase/Write Test". It reads sector 1
  (0x08004000, 16 KB) 2 times and saves a backup. Then it erases sector 1, checks that it is empty,
  writes the same data back, checks it, and resets the board. The data of the board stays the same.
  If the 2 reads differ, nothing is erased.
- This tests the flash erase and write over the ST-LINK/V2 (unlock, sector erase, word program, error
  flags, lock). Flashing firmware files from the phone comes in phase 6c-2.

## v1.1.0-rc5 (2026-12-15)
- Flasher (PySide6 and Flutter desktop): the progress bar moves during the erase and during the flash.
  Each CLI step (read, erase, write, verify) is one part of the bar. In a step, the bar shows the
  percent of STM32_Programmer_CLI. With no percent (erase), the bar moves by time. The bar does not
  move back.
- A new line under the bar shows the step, the action, the percent and the time, for example
  "Step 3 of 7: Writing 45 % (12 s)". On a failure it ends with "- stopped".
- The flash command has no `-q` (quiet mode) now, so the CLI gives its percent. The log does not show
  the progress bar lines.
- Flasher (Flutter desktop): faster. Decrypting a store file is about 9 times faster (2 MB: 0.27 s, was
  2.2 s). A file is decrypted and checked once, then cached until it changes. The screen redraws at
  most every 50 ms during a run, and the bar redraws without the page.

## v1.1.0-rc4 (2026-12-14)
- Flasher (PySide6 and Flutter desktop): "Download Firmwares" saves the firmware and internal config
  files encrypted (AES-256-GCM) in a hidden folder of the user, not in `FirmwareFiles` next to the
  program. Windows `%LOCALAPPDATA%\SnatchPark\Flasher\FirmwareFiles`, Linux
  `~/.local/share/SnatchPark/Flasher/FirmwareFiles`, macOS `~/Library/Application Support/...`.
- The key is made from a build secret and the ID of the PC: a copied file does not open on another PC.
  Both Flashers use the same store.
- For a flash, the Flasher writes plain copies to a temporary folder for STM32_Programmer_CLI and
  deletes them after the flash.
- "Browse..." still selects any .hex or .bin file. It does not open the hidden folder.
- The packages have no `FirmwareFiles` folder. An old `FirmwareFiles` folder is not used: click
  "Download Firmwares" again, then delete the old folder.
- CI: new workflow `tag-release.yml`. A commit "Release vX" on main gets the tag vX and the tag build
  without a manual tag push.
- Repository: the 12 test firmware files in `SnatchPark_Mainboard_Flasher/FirmwareFiles` are removed.
  `tools/download_firmware.py` downloads into the encrypted store.

## v1.1.0-rc3 (2026-12-14)
- Flasher (PySide6 and Flutter desktop): before the erase, the Flasher checks the config CRC in the
  sector 1 read. A bad CRC or size: it reads again. A good second read is used. The same bad data in
  2 reads is the data on the board: the flash continues with a warning. 2 different bad reads: the
  flash stops and nothing is written. Reason: CLI reads on a user PC lost or copied bytes, and a bad
  read could write a bad config back.
- Flasher (Flutter, Android): Read Sector 1 shows the config check (OK, empty or BAD).

## v1.1.0-rc2 (2026-12-14)
- Flasher (Flutter, Android): test APK for phase 6b. New button "Read Sector 1": reads the 16 KB at
  0x08004000 over the ST-LINK/V2 (read only, nothing is changed). The log shows the SHA-256 and the
  app metadata. The app saves a backup file `sector1-<time>-read.bin` in
  `Android/data/com.snatchpark.flasher/files/backups`. Erase and write are not ready (phases 6c-6d).
- Android "Under Reset": for the read, the app halts the core and releases NRST before it reads.

## v1.1.0-rc1 (2026-12-14)
- Version line: pre-releases continue as `v1.1.0-rcN`, because `v1.0.0` (2026-12-01) is the last
  production release. `v1.1.0` will conclude `v0.3.0-rc4`..`rc8` and the `v1.1.0` pre-releases.
- Flasher (Flutter, Android): first test APK (phase 6a, go/no-go). "Detect Board" over an
  ST-LINK/V2 with a USB OTG cable: ST-LINK firmware version, target voltage, SWD connect,
  MCU device ID and flash size. Read, erase and write are not ready (phases 6b-6d).
- ST-LINK/V2 firmware older than V2J22 is refused (update it with STSW-LINK007).

## v0.3.0-rc8 (2026-12-10)
- Flasher (PySide6): new macOS builds, Apple Silicon and Intel. Each package has the STM32_Programmer_CLI
  for its CPU. The app is not signed by Apple (see "macOS first start" in README.txt). Not tested on a Mac yet.
- Flasher (Flutter, desktop): first release, as a test build, for Linux, Windows, macOS Apple Silicon
  and macOS Intel. Each package has the STM32_Programmer_CLI. Use the PySide6 Flasher for production.
- Flutter Flasher on macOS: `FirmwareFiles`, `STM32CubeProgrammer` and `Backups` are next to the .app.
- CI: all builds run on GitHub-hosted runners (the repo is public).

## v0.3.0-rc7 (2026-12-08)
- Config Generator (Flutter), Linux and Windows: the program file is now
  `SnatchPark_Mainboard_Config_Generator` (was `SnatchPark_Config_Generator`).
- Flutter Flasher desktop (test build only, not in this release): same flash flow as the PySide6
  Flasher, with STM32_Programmer_CLI. Program file `SnatchPark_Mainboard_Flasher`.
- Flasher (PySide6): a CLI error on a correct board now says "STM32_Programmer_CLI reported an error.
  See the log." (was "is not a SnatchPark mainboard MCU").
- CI: the Windows Flutter builds use a short drive path (Visual Studio 18 path limit).
- Replaces `v0.3.0-rc6`, which was not published (its Windows Flutter builds failed).

## v0.3.0-rc6 (2026-12-04) — not published
- Config Generator program file rename. The Windows Flutter builds failed, so the draft stayed.

## v0.3.0-rc5 (2026-12-03)
- Config Generator (Flutter):
  - Android app name: SnatchPark Mainboard Config Generator.
  - Android: select the save folder (for example Documents or Download).
  - The default `list.csv` is written to the folder at the first start. Load CSV still works.
  - Linux and Windows: `list.csv` and `Config_Files` are in the program folder.
  - Selected row: dark blue with white text.
- Flasher (PySide6):
  - `HexBinFiles` is now `FirmwareFiles` (an old folder is renamed at start).
  - "Download Firmwares" is before "Board:". It also downloads the internal config HEX files.
  - Internal Config row: drop-down list of `FirmwareFiles/InternalConfigs`, plus Browse.
  - The release package has an empty `FirmwareFiles`.

## v0.3.0-rc4 (2026-12-03)
- First pre-release with the Flutter Config Generator (Android APK, Linux, Windows).
- The PySide6 Config Generator is now the "Fallback" package.
- All builds run on the self-hosted runners.

## v1.0.0 (2026-12-01)
- Flasher (PySide6): "Download Firmware" from the OTA flasher API (SHA-256 and CRC16 checks),
  `firmware_index.json`, and Server Settings (URL and API key).
