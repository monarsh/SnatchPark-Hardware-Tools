/// State of the desktop Flasher. Same behavior as the PySide6 SnatchPark Mainboard Flasher.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snatchpark_core/flasher_io.dart';
import 'package:snatchpark_core/snatchpark_core.dart';

/// Output lines that close one step of the progress bar.
const stepLines = [
  'Erasing internal memory sector',
  'File download complete',
  'Download verified successfully',
];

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
  FlasherState(this.prefs) {
    appFolder = appDir();
    fwDir = _firmwareDir(appFolder);
    if (!Directory(fwDir).existsSync()) {
      fwDir = _firmwareDir(Directory.current.path);
    }
    backupsDir = '$appFolder${Platform.pathSeparator}Backups';
    cli = findCli(appFolder);
    mode = prefs.getString('mode') ?? 'Normal';
    freq = prefs.getInt('freq') ?? 4000;
    format = prefs.getString('fw/format') ?? 'HEX';
    for (final n in regionNames) {
      rows.add(
        RegionRow(n, prefs.getString('addr/$n') ?? hex8(defaultStarts[n]!)),
      );
    }
    configAddress = prefs.getString('cfg/addr') ?? hex8(defaultConfigAddr);
    updateRegions();
    loadConfigs();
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
  double progress = 0;
  int _steps = 1, _done = 0;
  final logLines = <String>[];
  String status = '';

  /// True when the last flash or erase failed after it started to write.
  /// Then the exit asks before it deletes the Backups folder.
  bool writeFailed = false;
  CliProgrammer? _programmer;

  String get serverUrl => (prefs.getString('server/url') ?? '').trim().isEmpty
      ? defaultFirmwareUrl
      : prefs.getString('server/url')!.trim().replaceFirst(RegExp(r'/+$'), '');
  String get apiKey => prefs.getString('server/key') ?? '';

  Future<void> setServer(String url, String key) async {
    await prefs.setString('server/url', url.trim());
    if (key.isEmpty) {
      await prefs.remove('server/key');
    } else {
      await prefs.setString('server/key', key);
    }
    notifyListeners();
  }

  Connection get connection => Connection(mode, freq);

  void set(void Function() change) {
    change();
    notifyListeners();
  }

  void log(String line) {
    logLines.add(line);
    notifyListeners();
  }

  // ---- Folders ----
  static String _firmwareDir(String base) {
    final sep = Platform.pathSeparator;
    final dir = Directory('$base$sep$firmwareDirName');
    final old = Directory('$base$sep$oldFirmwareDirName');
    if (!dir.existsSync() && old.existsSync()) {
      try {
        old.renameSync(dir.path); // FirmwareFiles was HexBinFiles before v1.1
      } on FileSystemException {
        return old.path;
      }
    }
    return dir.path;
  }

  String get configDir => '$fwDir${Platform.pathSeparator}$configDirName';

  final _indexCache = <String, (DateTime, FirmwareIndex)>{};

  /// firmware_index.json of the folder of a file.
  FirmwareIndex indexFor(String path) {
    final f = File(
      '${File(path).parent.path}${Platform.pathSeparator}$firmwareIndexName',
    );
    try {
      final t = f.lastModifiedSync();
      final c = _indexCache[f.path];
      if (c != null && c.$1 == t) return c.$2;
      final idx = parseFirmwareIndex(f.readAsStringSync());
      _indexCache[f.path] = (t, idx);
      return idx;
    } on FileSystemException {
      return const {};
    }
  }

  static Uint8List? readFile(String path) {
    try {
      final f = File(path);
      return f.existsSync() ? f.readAsBytesSync() : null;
    } on FileSystemException {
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
    final bytes = readFile(path);
    try {
      if (bytes == null) throw FileError('file not found');
      row.check = Check('✅ ${checkFile(row.region!, path, bytes)}', ok: true);
      return true;
    } on FileError catch (e) {
      row.check = Check('❌ $e', ok: false);
      return false;
    }
  }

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

  /// Fill each region with V(version)_(Region)_(Board).(hex|bin) from FirmwareFiles.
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
      final files = firmwareFiles(names, index, row.name, board, ext);
      row.files = [for (final f in files) '$fwDir${Platform.pathSeparator}$f'];
      row.path = row.files.isEmpty ? '' : row.files.first;
      row.enabled = files.isNotEmpty;
      if (files.isNotEmpty) found++;
      checkRow(row);
    }
    status = '$found of ${rows.length} files found for $board ($format)';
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

  void setFormat(String f) {
    format = f;
    prefs.setString('fw/format', f);
    reloadFirmware();
    notifyListeners();
  }

  // ---- Internal Config ----
  void loadConfigs() {
    final dir = Directory(configDir);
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
  CliProgrammer _cli() => _programmer = CliProgrammer(
    cli!,
    backupsDir,
    onCommand: (args) => log('> STM32_Programmer_CLI ${args.join(' ')}'),
    onOutput: _output,
  );

  void _output(String text) {
    for (var line in text.replaceAll('\r', '\n').split('\n')) {
      line = line.trimRight();
      final t = line.trim();
      if (t.isEmpty || t.split('').every((c) => c == '-' || c == '=')) continue;
      logLines.add(line);
      if (stepLines.any(line.contains)) {
        _done = (_done + 1).clamp(0, _steps);
        progress = _done / _steps;
      }
    }
    notifyListeners();
  }

  void _start(int steps) {
    busy = true;
    _steps = steps < 1 ? 1 : steps;
    _done = 0;
    progress = 0;
    logLines.add('');
    notifyListeners();
  }

  void _end(bool ok) {
    busy = false;
    if (ok) progress = 1;
    _programmer = null;
    notifyListeners();
  }

  void _device(DeviceInfo d) => deviceLabel = d.label;

  Future<void> detect() async {
    if (cli == null) return;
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
    if (cli == null) return;
    final per = verify ? 3 : 2;
    _start((plan.jobs.length + (plan.needSector1 ? 1 : 0)) * per);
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
    if (cli == null) return;
    _start(2);
    final ok = await runErase(_cli(), connection, log, onDevice: _device);
    writeFailed = !ok && logLines.contains('FAIL  Erase failed. See the log.');
    status = ok ? 'Chip erased' : 'Erase failed';
    _end(ok);
  }

  Future<void> downloadFirmwares(String key) async {
    busy = true;
    progress = 0;
    logLines
      ..add('')
      ..add(
        'Download firmwares and internal configs from $serverUrl to $fwDir',
      );
    notifyListeners();
    final http = IoHttpTransport();
    void step(int n, int t) {
      progress = t == 0 ? 0 : n / t;
      notifyListeners();
    }

    String? error;
    try {
      final r = await downloadAll(
        http,
        key,
        DirectoryStore(fwDir),
        base: serverUrl,
        log: log,
        progress: step,
      );
      log(
        'Firmwares: ${r.downloaded} new or changed, ${r.same} same, ${r.failed} failed.',
      );
      final c = await downloadConfigs(
        http,
        key,
        DirectoryStore(configDir),
        base: serverUrl,
        log: log,
        progress: step,
      );
      log(
        'Internal configs: ${c.downloaded} new or changed, ${c.same} same, ${c.failed} failed.',
      );
      final failed = r.failed + c.failed;
      if (failed > 0) error = '$failed file(s) failed';
    } on DownloadError catch (e) {
      error = e.message;
      if (e.status == 401) {
        await prefs.remove('server/key'); // wrong or deleted key: ask again
      }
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
    reloadFirmware();
    loadConfigs();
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
