/// State of the desktop Flasher. Same behavior as the PySide6 SnatchPark Mainboard Flasher.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snatchpark_core/flasher_io.dart';
import 'package:snatchpark_core/snatchpark_core.dart';

const modes = ['Normal', 'Under Reset', 'Hot Plug'];
const freqs = [4000, 1800, 950, 480, 240];

/// "✅ ..." (good), "❌ ..." (bad) or a grey note.
class Check {
  const Check(this.text, {this.ok, this.note = false});
  static const none = Check('');
  final String text;
  final bool? ok;
  final bool note;
}

class RegionRow {
  RegionRow(this.name, this.address);
  final String name;
  String address;
  Region? region;
  bool enabled = false;

  /// Files in the drop-down list (full paths). Browse... adds a file at the top.
  List<String> files = [];
  String path = '';
  Check check = Check.none;
}

class FlasherState extends ChangeNotifier {
  /// Desktop: STM32_Programmer_CLI. Android: [usb] (ST-LINK/V2 over USB OTG) and [dataDir]
  /// (the app files folder: encrypted store in FirmwareFiles, sector 1 backups in backups).
  FlasherState(this.prefs, {this.usb, String? dataDir}) {
    final sep = Platform.pathSeparator;
    if (usb != null) {
      appFolder = dataDir!;
      fwDir = '$appFolder$sep$firmwareDirName';
      Directory(fwDir).createSync(recursive: true);
      backupsDir = '$appFolder${sep}backups';
    } else {
      appFolder = appDir();
      // Downloaded files: the hidden, encrypted store (same folder as the PySide6 Flasher).
      fwDir = storeDir();
      backupsDir = '$appFolder${sep}Backups';
      cli = findCli(appFolder);
    }
    _restoreSession();
    mode = prefs.getString('mode') ?? 'Normal';
    freq = prefs.getInt('freq') ?? 4000;
    format = prefs.getString('fw/format') ?? 'HEX';
    final sys = prefs.getString('fw/system');
    system = systems.containsKey(sys) ? sys! : defaultSystem;
    for (final n in regionNames) {
      rows.add(
        RegionRow(n, prefs.getString('addr/$n') ?? hex8(defaultStarts[n]!)),
      );
    }
    configAddress = prefs.getString('cfg/addr') ?? hex8(defaultConfigAddr);
    updateRegions();
    loadConfigs();
    if (usb != null) {
      log(
        'ST-LINK/V2 over USB OTG. Connect the ST-LINK, then click Detect Board.',
      );
      status = 'ST-LINK/V2 over USB OTG';
      return;
    }
    log(
      cli == null
          ? 'STM32_Programmer_CLI not found. Put the STM32CubeProgrammer folder next to the program.'
          : 'STM32_Programmer_CLI: $cli',
    );
    status = cli == null
        ? 'STM32_Programmer_CLI not found'
        : 'STM32_Programmer_CLI: $cli';
  }

  final SharedPreferences prefs;

  /// Android: the USB programmer. Null on the desktop.
  final UsbProgrammer? usb;

  /// A programmer is there: the CLI (desktop) or the USB programmer (Android).
  bool get canRun => usb != null || cli != null;
  late final String appFolder;
  late String fwDir;
  late final String backupsDir;
  String? cli;

  // Connection.
  late String mode;
  late int freq;
  String deviceLabel = 'Board: not detected';

  // Firmware.
  String board = boards.keys.first;
  late String format;

  /// Application firmware system: Gated/ANPR or Baylock (selects the Application file).
  late String system;
  bool detected = false;

  // Regions.
  final rows = <RegionRow>[];
  String? regionError;
  String version = '';
  String versionNote = '';

  // Internal Config.
  bool configEnabled = false;
  List<String> configFiles = [];
  String configPath = '';
  late String configAddress;
  String configSize = '';
  Check configCheck = Check.none;

  bool verify = true;
  bool reset = true;

  // Run state.
  bool busy = false;

  /// The progress bar (0..1) and its text, for example "Step 3 of 7: Writing 45 % (12 s)".
  /// A separate listener: the 200 ms timer redraws only the bar, not the page.
  final bar = ValueNotifier<(double, String)>((0, ''));
  double get progress => bar.value.$1;
  String get progressText => bar.value.$2;
  final _run = RunProgress();
  Timer? _tick;
  bool _notifyLater = false;
  final logLines = <String>[];
  String status = '';

  /// True when the last flash or erase failed after it started to write.
  /// Then the exit asks before it deletes the Backups folder.
  bool writeFailed = false;
  CliProgrammer? _programmer;

  String get serverUrl => serverBase(prefs.getString('server/url') ?? '');

  /// OTA portal user account (server v2.0.0-rc.11: no API keys). The password is saved only
  /// when "Remember password" is on.
  String get serverUser => prefs.getString('server/user') ?? '';
  String get serverPassword => prefs.getString('server/password') ?? '';

  /// The signed-in session (Sign In button), null when signed out. Kept until Sign Out, a 401
  /// answer or the exit (user 2026-12-18: "there must be login and logout button. logout if
  /// session gets 401. cannot download if not login").
  ServerSession? _session;
  bool get signedIn => _session?.signedIn ?? false;

  /// The signed-in session (self-update check), or null.
  ServerSession? get session => signedIn ? _session : null;

  /// The display name of the signed-in user (else the email).
  String get signedInUser => signedIn ? _session!.name : '';

  // Saved session: it stays after a restart, until Sign Out or a 401 answer.
  static const _sessionKey = 'server/session';
  static const _sessionUserKey = 'server/sessionUser';
  static const _sessionUrlKey = 'server/sessionUrl';
  static const _sessionAppKey = 'server/sessionApp';

  /// The server app of the session (server v2.0.0-rc.13: one session per user and app).
  static const serverApp = 'flasher';

  void _restoreSession() {
    final token = prefs.getString(_sessionKey) ?? '';
    // A saved session of v1.1.0-rc37/rc38 is a web page session: sign in again.
    if (token.isEmpty ||
        prefs.getString(_sessionUrlKey) != serverUrl ||
        prefs.getString(_sessionAppKey) != serverApp) {
      return;
    }
    _attach(
      ServerSession(
        IoHttpTransport(),
        root: serverUrl,
        user: serverUser,
        displayName: prefs.getString(_sessionUserKey) ?? '',
        password: '',
        userAgent: downloadUserAgent,
        app: serverApp,
        token: token,
      ),
    );
  }

  /// Why the server signed out (401) during the last action; '' if it did not. The page shows
  /// it in a dialog after Download Firmwares.
  String signedOutReason = '';

  void _attach(ServerSession session) {
    session.onSignedOut = (reason) {
      if (!identical(_session, session)) return;
      _session = null;
      _forgetSession();
      signedOutReason = reason;
      log('Signed out: $reason');
      status = 'Signed out';
      // A running download stops at this 401; it deletes the files when it ends.
      if (busy) {
        _deleteAfterDownload = true;
      } else {
        deleteDownloads();
      }
      notifyListeners();
    };
    _session = session;
  }

  void _forgetSession() {
    prefs.remove(_sessionKey);
    prefs.remove(_sessionUserKey);
    prefs.remove(_sessionUrlKey);
    prefs.remove(_sessionAppKey);
  }

  /// Sign In. Returns the error text, or null when signed in.
  Future<String?> signIn(String user, String password) async {
    await signOut();
    final session = ServerSession(
      IoHttpTransport(),
      root: serverUrl,
      user: user,
      password: password,
      userAgent: downloadUserAgent,
      app: serverApp,
    );
    try {
      await session.signIn();
    } on SignInError catch (e) {
      if (e.status == 401) await prefs.remove('server/password');
      log('FAIL  ${e.message}');
      notifyListeners();
      return e.message;
    } on DownloadError catch (e) {
      log('FAIL  Sign-in: ${e.message}');
      notifyListeners();
      return e.message;
    }
    _attach(session);
    await prefs.setString(_sessionKey, session.token!);
    await prefs.setString(_sessionUserKey, session.name);
    await prefs.setString(_sessionUrlKey, serverUrl);
    await prefs.setString(_sessionAppKey, serverApp);
    log('Signed in to $serverUrl as ${session.name}.');
    notifyListeners();
    return null;
  }

  bool _deleteAfterDownload = false;

  /// Delete every downloaded file (firmwares and internal configs in the firmware store).
  /// Each sign-out does this: the Sign Out button and a 401 from the server (user
  /// 2026-12-18: "if sign out flasher, delete all existing downloads"). Files selected with
  /// Browse... stay.
  void deleteDownloads() {
    _deleteAfterDownload = false;
    final dir = Directory(fwDir);
    var n = 0;
    try {
      if (dir.existsSync()) {
        for (final e in dir.listSync(recursive: true)) {
          if (e is File) n++;
        }
        dir.deleteSync(recursive: true);
      }
      dir.createSync(recursive: true);
      log('Signed out: $n downloaded file(s) deleted.');
    } catch (e) {
      log('FAIL  Delete the downloaded files: $e');
    }
    reloadFirmware();
    loadConfigs();
    notifyListeners();
  }

  /// Sign Out (POST /api/auth/logout). The exit does not sign out. Deletes the downloads.
  Future<void> signOut() async {
    final session = _session;
    if (session == null) return;
    _session = null;
    _forgetSession();
    deleteDownloads();
    await session.signOut().timeout(
      const Duration(seconds: 10),
      onTimeout: () {},
    );
    log('Signed out.');
    notifyListeners();
  }

  /// [password] null: not saved (asked at each sign-in).
  Future<void> setServer(String url, String user, String? password) async {
    // An empty URL gives the default (FLASHER_API.md: /mbfirmware).
    await prefs.setString('server/url', serverBase(url));
    await prefs.setString('server/user', user.trim());
    if (password == null || password.isEmpty) {
      await prefs.remove('server/password');
    } else {
      await prefs.setString('server/password', password);
    }
    await prefs.remove(
      'server/key',
    ); // old flasher API key (before v1.1.0-rc31)
    notifyListeners();
  }

  Connection get connection => Connection(mode, freq);

  void set(void Function() change) {
    change();
    notifyListeners();
  }

  void log(String line) {
    logLines.add(line);
    _notifySoon();
  }

  /// Clear Log: empty the log (not while a run is busy: its lines are still coming).
  void clearLog() {
    if (busy) return;
    logLines.clear();
    notifyListeners();
  }

  /// Many log lines come fast: redraw at most every 50 ms (the app stays smooth).
  void _notifySoon() {
    if (!busy) return notifyListeners();
    if (_notifyLater) return;
    _notifyLater = true;
    Timer(const Duration(milliseconds: 50), () {
      _notifyLater = false;
      notifyListeners();
    });
  }

  // ---- Folders ----
  String get configDir => '$fwDir${Platform.pathSeparator}$configDirName';

  /// The internal configs of the selected system: InternalConfigs/gated or /baylock (user
  /// 2026-12-18: "internal config mixed with both systems. must filtered by system").
  String get systemConfigDir =>
      '$configDir${Platform.pathSeparator}${configTypeOf(system)}';

  final _indexCache = <String, (DateTime, FirmwareIndex)>{};

  /// firmware_index.json of the folder of a file (encrypted in the store folder).
  FirmwareIndex indexFor(String path) {
    final base =
        '${File(path).parent.path}${Platform.pathSeparator}$firmwareIndexName';
    var f = File('$base$storeExt');
    if (!f.existsSync()) f = File(base);
    try {
      final t = f.lastModifiedSync();
      final c = _indexCache[f.path];
      if (c != null && c.$1 == t) return c.$2;
      final idx = parseFirmwareIndex(utf8.decode(readStoreFile(f.path)));
      _indexCache[f.path] = (t, idx);
      return idx;
    } on FileSystemException {
      return const {};
    } on StoreError {
      return const {};
    } on FormatException {
      return const {};
    }
  }

  /// File bytes (store files decrypted), or null if missing or not readable.
  static Uint8List? readFile(String path) {
    try {
      return File(path).existsSync() ? readStoreFile(path) : null;
    } on FileSystemException {
      return null;
    } on StoreError {
      return null;
    }
  }

  // ---- Regions ----
  void updateRegions() {
    try {
      final starts = {
        for (final r in rows) r.name: parseFlashAddress(r.address),
      };
      final regions = makeRegions(starts);
      for (var i = 0; i < rows.length; i++) {
        rows[i].region = regions[i];
        rows[i].address = hex8(regions[i].start);
      }
      regionError = null;
    } on AddressError catch (e) {
      for (final r in rows) {
        r.region = null;
      }
      regionError = e.message;
    }
    for (final r in rows) {
      checkRow(r);
      prefs.setString('addr/${r.name}', r.address.trim());
    }
    notifyListeners();
  }

  void defaultSetting() {
    for (final r in rows) {
      r.address = hex8(defaultStarts[r.name]!);
      r.enabled = true;
    }
    configAddress = hex8(defaultConfigAddr);
    configEnabled = false;
    updateRegions();
    checkConfig();
  }

  bool checkRow(RegionRow row) {
    if (row.name == 'Application') _updateVersion(row);
    final path = row.path.trim();
    if (path.isEmpty || row.region == null) {
      row.check = Check.none;
      return false;
    }
    // Same file (time, size) and same region: the result of the last check.
    final stat = File(path).statSync();
    final id =
        '$path|${row.region!.start}|${row.region!.end}|'
        '${stat.modified.microsecondsSinceEpoch}|${stat.size}';
    final hit = _checks[id];
    if (hit != null) {
      row.check = hit;
      return hit.ok == true;
    }
    final bytes = readFile(path);
    try {
      if (bytes == null) throw FileError('file not found');
      row.check = Check('✅ ${checkFile(row.region!, path, bytes)}', ok: true);
    } on FileError catch (e) {
      row.check = Check('❌ $e', ok: false);
    }
    if (bytes != null) {
      if (_checks.length > 64) _checks.clear();
      _checks[id] = row.check;
    }
    return row.check.ok == true;
  }

  final _checks = <String, Check>{};

  void _updateVersion(RegionRow row) {
    final path = row.path.trim();
    try {
      version = path.isEmpty ? '' : fileVersion(path, indexFor(path));
      versionNote = '';
    } on FileError catch (e) {
      version = '';
      versionNote = '❌ $e';
    }
  }

  void selectFile(RegionRow row, String path, {bool fromBrowse = false}) {
    if (fromBrowse && !row.files.contains(path)) {
      row.files = [path, ...row.files];
    }
    row.path = path;
    if (fromBrowse) row.enabled = true;
    checkRow(row);
    notifyListeners();
  }

  /// Fill each region with V(version)_(Region)_(Board).(hex|bin) from the firmware store.
  void loadFirmware() {
    final ext = format.toLowerCase();
    final dir = Directory(fwDir);
    final names = dir.existsSync()
        ? [
            for (final f in dir.listSync().whereType<File>())
              f.uri.pathSegments.last,
          ]
        : <String>[];
    final index = indexFor('$fwDir${Platform.pathSeparator}x');
    var found = 0;
    for (final row in rows) {
      final files = firmwareFiles(names, index, row.name, board, ext, system);
      row.files = [for (final f in files) '$fwDir${Platform.pathSeparator}$f'];
      row.path = row.files.isEmpty ? '' : row.files.first;
      row.enabled = files.isNotEmpty;
      if (files.isNotEmpty) found++;
      checkRow(row);
    }
    status =
        '$found of ${rows.length} files found for $board, $system ($format)';
    notifyListeners();
  }

  void reloadFirmware() {
    if (detected) loadFirmware();
  }

  void setBoard(String b) {
    board = b;
    if (!boardUsesConfig(b)) configEnabled = false;
    reloadFirmware();
    checkConfig();
    notifyListeners();
  }

  void setSystem(String v) {
    system = v;
    prefs.setString('fw/system', v);
    reloadFirmware();
    // A downloaded config of the other system is no longer in the list.
    if (configPath.startsWith(configDir) &&
        !configPath.startsWith(systemConfigDir)) {
      configPath = '';
    }
    loadConfigs();
    notifyListeners();
  }

  void setFormat(String f) {
    format = f;
    prefs.setString('fw/format', f);
    reloadFirmware();
    notifyListeners();
  }

  // ---- Internal Config ----
  void loadConfigs() {
    final dir = Directory(systemConfigDir);
    final files = dir.existsSync()
        ? (dir
              .listSync()
              .whereType<File>()
              .where((f) {
                final s = suffixOf(f.path).toLowerCase();
                return s == '.hex' || s == '.txt';
              })
              .map((f) => f.path)
              .toList()
            ..sort(
              (a, b) =>
                  baseName(a)
                      .toLowerCase()
                      .compareTo(baseName(b).toLowerCase()),
            ))
        : <String>[];
    // A file from Browse... stays in the list and stays selected.
    // A downloaded config that the download deleted (not on the server) is not selected.
    if (configPath.startsWith(configDir) && !File(configPath).existsSync()) {
      configPath = ''; // never another mainboard's config by itself
    }
    if (configPath.isNotEmpty && !files.contains(configPath)) {
      files.insert(0, configPath);
    }
    configFiles = files;
    checkConfig();
  }

  void selectConfig(String path, {bool fromBrowse = false}) {
    if (fromBrowse && !configFiles.contains(path)) {
      configFiles = [path, ...configFiles];
    }
    configPath = path;
    if (path.isNotEmpty) configEnabled = true;
    checkConfig();
  }

  /// Config blob, or null (the check text says why).
  Uint8List? checkConfig() {
    Uint8List? blob;
    if (!boardUsesConfig(board)) {
      configCheck = Check(
        'Not used: $board uses the SD Card config',
        note: true,
      );
    } else {
      try {
        final addr = parseFlashAddress(configAddress);
        final (start, end) = configArea(addr);
        configAddress = hex8(addr);
        configSize = end - start >= 1024
            ? '${(end - start) ~/ 1024} KB'
            : '${end - start} B';
        prefs.setString('cfg/addr', configAddress);
        final path = configPath.trim();
        if (path.isEmpty) {
          configCheck = Check.none;
        } else {
          final bytes = readFile(path);
          if (bytes == null) throw FileError('file not found');
          blob = configBlob(path, bytes, addr);
          configCheck = Check('✅ ${configInfo(blob)}', ok: true);
        }
      } on AddressError catch (e) {
        configSize = '-';
        configCheck = Check('❌ $e', ok: false);
      } on FileError catch (e) {
        configCheck = Check('❌ $e', ok: false);
      }
    }
    notifyListeners();
    return blob;
  }

  // ---- Runs ----
  Programmer _cli() {
    void command(String who, List<String> args) {
      _run.command(args, DateTime.now());
      _showProgress();
      log('> $who ${args.join(' ')}');
    }

    final u = usb;
    if (u != null) {
      // Same arguments, output lines and progress as the CLI (see UsbProgrammer).
      return u
        ..readFile = readFile
        ..onCommand = ((args) => command('ST-LINK (USB):', args))
        ..onOutput = _output;
    }
    return _programmer = CliProgrammer(
      cli!,
      backupsDir,
      onCommand: (args) => command('STM32_Programmer_CLI', args),
      onOutput: _output,
    );
  }

  void _output(String text) {
    for (var line in text.replaceAll('\r', '\n').split('\n')) {
      line = line.trimRight();
      final t = line.trim();
      if (t.isEmpty || t.split('').every((c) => c == '-' || c == '=')) continue;
      // A progress bar line goes to the bar, not to the log.
      if (_run.line(line, DateTime.now())) continue;
      logLines.add(line);
    }
    _showProgress();
    _notifySoon();
  }

  void _showProgress() {
    final now = DateTime.now();
    bar.value = (_run.value(now), _run.text(now));
  }

  void _start(int steps) {
    busy = true;
    _run.start(steps, DateTime.now());
    _showProgress();
    logLines.add('');
    _tick?.cancel();
    _tick = Timer.periodic(
      const Duration(milliseconds: 200),
      (_) => _showProgress(),
    );
    notifyListeners();
  }

  void _end(bool ok) {
    busy = false;
    _tick?.cancel();
    _tick = null;
    _run.finish(ok);
    _showProgress();
    if (!ok) bar.value = (progress, '$progressText - stopped');
    _programmer = null;
    notifyListeners();
  }

  void _device(DeviceInfo d) => deviceLabel = d.label;

  Future<void> detect() async {
    if (!canRun) return;
    _start(1);
    final (dev, b) = await runDetect(_cli(), connection, log);
    _device(dev);
    if (b != null) {
      status = 'Board detected';
      board = b;
      if (!boardUsesConfig(b)) configEnabled = false;
      checkConfig();
      detected = true;
      loadFirmware(); // select the files from FirmwareFiles for this board
      log(status);
    }
    _end(b != null);
  }

  /// "Flash Selected Regions": the checks. Throws [FlowWarning].
  FlashPlan prepare() {
    updateRegions();
    return prepareFlash(
      rows: [
        for (final r in rows)
          if (r.region != null) RegionChoice(r.region!, r.enabled, r.path),
      ],
      board: board,
      configEnabled: configEnabled,
      configPath: configPath,
      configAddress: configAddress,
      readFile: readFile,
      indexFor: indexFor,
      regionError: regionError,
    );
  }

  Future<void> flash(FlashPlan plan) async {
    if (!canRun) return;
    final per = verify ? 3 : 2;
    // Connect or read sector 1, then erase + write (+ verify) per region and for sector 1.
    _start(1 + (plan.jobs.length + (plan.needSector1 ? 1 : 0)) * per);
    final ok = await runFlash(
      _cli(),
      connection,
      plan,
      log,
      indexFor: indexFor,
      verify: verify,
      reset: reset,
      onDevice: _device,
    );
    writeFailed = !ok && logLines.contains('FAIL  Flash failed. See the log.');
    status = ok ? 'Flash complete' : 'Flash failed';
    _end(ok);
  }

  Future<void> eraseChip() async {
    if (!canRun) return;
    _start(2);
    final ok = await runErase(_cli(), connection, log, onDevice: _device);
    writeFailed = !ok && logLines.contains('FAIL  Erase failed. See the log.');
    status = ok ? 'Chip erased' : 'Erase failed';
    _end(ok);
  }

  Future<void> downloadFirmwares() async {
    signedOutReason = '';
    final http = _session;
    if (http == null || !http.signedIn) {
      log('FAIL  Download: not signed in. Click Sign In.');
      status = 'Not signed in';
      notifyListeners();
      return;
    }
    busy = true;
    bar.value = (0, '');
    logLines
      ..add('')
      ..add(
        'Download firmwares and internal configs from $serverUrl to the firmware store',
      );
    notifyListeners();
    void step(int n, int t) => bar.value = (t == 0 ? 0 : n / t, '');

    String? error;
    try {
      final r = await downloadAll(
        http,
        EncryptedDirectoryStore(fwDir),
        base: serverUrl,
        log: log,
        progress: step,
      );
      log(
        'Firmwares: ${r.downloaded} new or changed, ${r.same} same, ${r.failed} failed.',
      );
      // Before v1.1.0-rc47 both systems were in InternalConfigs itself: delete those files.
      final old = Directory(configDir);
      if (old.existsSync()) {
        for (final f in old.listSync().whereType<File>()) {
          f.deleteSync();
        }
      }
      EncryptedDirectoryStore typeStore(String type) =>
          EncryptedDirectoryStore('$configDir${Platform.pathSeparator}$type');
      final c = await downloadConfigs(
        http,
        EncryptedDirectoryStore(configDir),
        folderFor: typeStore,
        existing: (type) =>
            typeStore(type).names(), // delete configs not on the server
        base: serverUrl,
        log: log,
        progress: step,
      );
      log(
        'Internal configs: ${c.downloaded} new or changed, ${c.same} same, '
        '${c.deleted} deleted (not on the server), ${c.failed} failed.',
      );
      final failed = r.failed + c.failed;
      if (failed > 0) error = '$failed file(s) failed';
    } on SignInError catch (e) {
      error = e.message;
    } on DownloadError catch (e) {
      error = e.message;
    } catch (e) {
      error = '$e';
    }
    if (error != null) {
      log('FAIL  Download: $error');
      status = 'Download failed';
    } else {
      status = 'Download complete';
    }
    busy = false;
    if (_deleteAfterDownload) {
      deleteDownloads(); // signed out (401) during the download
    } else {
      reloadFirmware();
      loadConfigs();
    }
    notifyListeners();
  }

  void saveConnection() {
    prefs.setString('mode', mode);
    prefs.setInt('freq', freq);
  }

  /// Exit: stop the CLI. Returns false if the Backups folder must stay (asked by the caller).
  void stop() => _programmer?.kill();

  bool get hasBackups {
    final d = Directory(backupsDir);
    return d.existsSync() && d.listSync().isNotEmpty;
  }

  void removeBackups() {
    final d = Directory(backupsDir);
    if (d.existsSync()) {
      try {
        d.deleteSync(recursive: true);
      } on FileSystemException {
        // In use: it is deleted at the next exit.
      }
    }
  }
}
