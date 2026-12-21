/// dart:io parts for the flasher download: HTTP with HttpClient and a folder on disk.
/// Not for the web. Import with `package:snatchpark_core/flasher_io.dart`.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'src/flasher/cli_args.dart';
import 'src/flasher/firmware_download.dart';
import 'src/flasher/flash_flow.dart';
import 'src/flasher/flash_map.dart';
import 'src/flasher/firmware_file.dart';
import 'src/flasher/firmware_store.dart';
import 'src/server_session.dart';

/// HTTP over dart:io HttpClient: GET for the downloads, any method for the sign-in
/// ([ServerSession] uses it as its [ApiTransport]).
class IoHttpTransport implements HttpTransport, ApiTransport {
  IoHttpTransport({this.timeout = const Duration(seconds: 120)});
  final Duration timeout;

  @override
  Future<HttpAnswer> get(Uri url, Map<String, String> headers) =>
      send('GET', url, headers);

  @override
  Future<HttpAnswer> send(
    String method,
    Uri url,
    Map<String, String> headers, [
    List<int>? body,
  ]) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await client.openUrl(method, url).timeout(timeout);
      headers.forEach(req.headers.set);
      if (body != null) {
        req.contentLength = body.length;
        req.add(body);
      }
      final res = await req.close().timeout(timeout);
      final bytes = await res
          .fold<BytesBuilder>(BytesBuilder(copy: false), (b, d) => b..add(d))
          .timeout(timeout);
      final h = <String, String>{};
      res.headers.forEach((k, v) => h[k.toLowerCase()] = v.join(','));
      return HttpAnswer(res.statusCode, h, bytes.takeBytes());
    } on TimeoutException {
      throw DownloadError('the server did not answer in time');
    } on SocketException catch (e) {
      throw DownloadError(
        'cannot connect to ${url.authority}: ${e.osError?.message ?? e.message}',
      );
    } on HandshakeException catch (e) {
      throw DownloadError('cannot connect to ${url.authority}: ${e.message}');
    } on HttpException catch (e) {
      throw DownloadError('cannot connect to ${url.authority}: ${e.message}');
    } finally {
      client.close(force: true);
    }
  }
}

/// A folder on disk. The folder is made when the first file is written.
class DirectoryStore implements FileStore {
  DirectoryStore(this.path);
  final String path;

  File _file(String name) => File('$path${Platform.pathSeparator}$name');

  @override
  Future<Uint8List?> read(String name) async {
    final f = _file(name);
    try {
      return await f.exists() ? await f.readAsBytes() : null;
    } on FileSystemException catch (e) {
      throw FileStoreError('${e.message}: ${e.path}');
    }
  }

  @override
  Future<void> write(String name, List<int> bytes) async {
    try {
      await Directory(path).create(recursive: true);
      final tmp = _file('$name.part');
      await tmp.writeAsBytes(bytes, flush: true);
      await tmp.rename(_file(name).path);
    } on FileSystemException catch (e) {
      throw FileStoreError('${e.message}: ${e.path}');
    }
  }

  @override
  Future<void> delete(String name) async {
    try {
      final f = _file(name);
      if (await f.exists()) await f.delete();
    } on FileSystemException catch (e) {
      throw FileStoreError('${e.message}: ${e.path}');
    }
  }
}

/// Program folder: the folder of the executable, or the folder that holds the macOS .app.
String appDir() =>
    appDirFor(Platform.resolvedExecutable, macOS: Platform.isMacOS);

/// Program folder for [exe]. For a macOS .app (`X.app/Contents/MacOS/X`) it is the folder that
/// holds the .app, as in the PySide6 Flasher: FirmwareFiles, STM32CubeProgrammer and Backups are
/// next to the .app, not in it.
String appDirFor(String exe, {required bool macOS}) {
  final bin = File(exe).parent.path;
  if (macOS) {
    final parts = bin.split('/');
    final n = parts.length;
    if (n >= 4 &&
        parts[n - 1] == 'MacOS' &&
        parts[n - 2] == 'Contents' &&
        parts[n - 3].endsWith('.app')) {
      return parts.sublist(0, n - 3).join('/');
    }
  }
  return bin;
}

String get cliExeName =>
    Platform.isWindows ? 'STM32_Programmer_CLI.exe' : 'STM32_Programmer_CLI';

/// Find STM32_Programmer_CLI. Order as the PySide6 Flasher: $STM32_PROGRAMMER_CLI, the bundled
/// copy (`<app>/STM32CubeProgrammer/bin`), PATH, the default install folder.
String? findCli(String appFolder, {Map<String, String>? environment}) {
  final env = environment ?? Platform.environment;
  final sep = Platform.pathSeparator;
  final exe = cliExeName;
  final candidates = <String>[
    if ((env['STM32_PROGRAMMER_CLI'] ?? '').isNotEmpty)
      env['STM32_PROGRAMMER_CLI']!,
    '$appFolder${sep}STM32CubeProgrammer${sep}bin$sep$exe',
    for (final d in (env['PATH'] ?? '').split(Platform.isWindows ? ';' : ':'))
      if (d.isNotEmpty) '$d$sep$exe',
  ];
  if (Platform.isWindows) {
    for (final base in [
      env['ProgramFiles'] ?? r'C:\Program Files',
      env['ProgramFiles(x86)'] ?? r'C:\Program Files (x86)',
    ]) {
      candidates.add(
        '$base\\STMicroelectronics\\STM32Cube\\STM32CubeProgrammer\\bin\\$exe',
      );
    }
  } else if (Platform.isMacOS) {
    candidates.add(
      '/Applications/STMicroelectronics/STM32Cube/STM32CubeProgrammer/'
      'STM32CubeProgrammer.app/Contents/MacOs/bin/$exe',
    );
  } else {
    candidates.add(
      '${env['HOME'] ?? ''}/STMicroelectronics/STM32Cube/STM32CubeProgrammer/bin/$exe',
    );
  }
  for (final c in candidates) {
    if (File(c).existsSync()) return c;
  }
  return null;
}

final _ansi = RegExp(r'\x1b\[[0-9;]*[A-Za-z]');
final _errorLine = RegExp(r'^\s*Error:', multiLine: true);

/// Programmer that runs STM32_Programmer_CLI (desktop). Same arguments as the PySide6 Flasher.
class CliProgrammer implements Programmer {
  CliProgrammer(
    this.cli,
    this.backupsDir, {
    this.onCommand,
    this.onOutput,
    this.environment,
  });

  final String cli;

  /// Folder for the sector 1 copies (sector1-<time>-read.bin, -write.bin, -before-erase.bin).
  final String backupsDir;

  /// Called with the arguments of each CLI run (for the log).
  final void Function(List<String> args)? onCommand;

  /// Called with each piece of CLI output (ANSI codes removed).
  final void Function(String text)? onOutput;

  /// Extra environment for the CLI (tests).
  final Map<String, String>? environment;

  String _stamp = '';
  Process? _running;

  /// Stop the running CLI (app exit).
  void kill() => _running?.kill();

  static String _timeStamp() {
    final t = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t.year}${two(t.month)}${two(t.day)}-${two(t.hour)}${two(t.minute)}${two(t.second)}-'
        '${t.millisecond.toString().padLeft(3, '0')}';
  }

  String _backup(String tag) =>
      '$backupsDir${Platform.pathSeparator}sector1-$_stamp-$tag.bin';

  /// The Windows CLI writes its bar in code page 437 (0xDB = block), not UTF-8.
  static String decodeWindowsCli(List<int> b) => String.fromCharCodes([
    for (final c in b) c < 0x80 ? c : (cp437Blocks[c] ?? c),
  ]);

  /// Code page 437 bytes of the block characters.
  static const cp437Blocks = {
    0xDB: 0x2588,
    0xB2: 0x2593,
    0xB1: 0x2592,
    0xB0: 0x2591,
    0xFE: 0x25A0,
    0xDC: 0x2584,
    0xDF: 0x2580,
  };

  Future<StepResult> run(List<String> args) async {
    onCommand?.call(args);
    final out = StringBuffer();
    try {
      final p = await Process.start(cli, args, environment: environment);
      _running = p;
      final done = <Future<void>>[
        for (final stream in [p.stdout, p.stderr])
          (Platform.isWindows
                  ? stream.map(decodeWindowsCli)
                  : stream.transform(const Utf8Decoder(allowMalformed: true)))
              .forEach((t) {
                final clean = t.replaceAll(_ansi, '');
                out.write(clean);
                onOutput?.call(clean);
              }),
      ];
      final code = await p.exitCode;
      await Future.wait(done);
      final text = out.toString();
      return StepResult(code == 0 && !_errorLine.hasMatch(text), text);
    } on ProcessException catch (e) {
      onOutput?.call('FAIL  Cannot start $cli: ${e.message}\n');
      return StepResult(false, out.toString());
    } finally {
      _running = null;
    }
  }

  @override
  Future<StepResult> connect(Connection c) =>
      run(connectArgs(c.mode, c.freqKhz));

  @override
  Future<Sector1Read> readSector1(Connection c, String tag) async {
    await Directory(backupsDir).create(recursive: true);
    _stamp = _timeStamp();
    final path = _backup(tag);
    final r = await run(readSector1Args(c.mode, c.freqKhz, path));
    Uint8List? data;
    try {
      if (r.ok) data = await File(path).readAsBytes();
    } on FileSystemException {
      data = null;
    }
    return Sector1Read(r, data, path);
  }

  @override
  Future<StepResult> eraseAll(Connection c) =>
      run(eraseChipArgs(c.mode, c.freqKhz));

  @override
  Future<StepResult> flash(
    Connection c,
    List<(Region, String)> jobs, {
    Uint8List? sector1,
    bool verify = true,
    bool reset = true,
  }) async {
    String? s1;
    if (sector1 != null) {
      s1 = _backup('write');
      await File(s1).writeAsBytes(sector1, flush: true);
    }
    // Store files are encrypted: the CLI gets plain copies in a temporary folder, deleted after.
    final Directory? tmp;
    final List<(Region, String)> plain;
    try {
      (tmp, plain) = plainJobs(jobs);
    } on StoreError catch (e) {
      return StepResult(false, 'Error: $e\n');
    } on FileSystemException catch (e) {
      return StepResult(false, 'Error: ${e.message}: ${e.path}\n');
    }
    try {
      return await run(
        flashArgs(
          plain,
          mode: c.mode,
          freqKhz: c.freqKhz,
          verify: verify,
          reset: reset,
          sector1File: s1,
        ),
      );
    } finally {
      try {
        tmp?.deleteSync(recursive: true);
      } on FileSystemException {
        // a file still in use: the OS cleans the temp folder later
      }
    }
  }
}

// ---- Encrypted firmware store (same as the PySide6 Flasher, firmware_store.py) ----

/// ID of this PC (lower case), or "" if not found. Windows MachineGuid, Linux /etc/machine-id,
/// macOS IOPlatformUUID. Same text as the PySide6 Flasher.
String machineId() {
  String run(String exe, List<String> args) {
    try {
      final r = Process.runSync(exe, args);
      return r.exitCode == 0 ? '${r.stdout}' : '';
    } on ProcessException {
      return '';
    }
  }

  if (Platform.isWindows) {
    final m = RegExp(r'MachineGuid\s+REG_SZ\s+(\S+)').firstMatch(
      run('reg', [
        'query',
        r'HKLM\SOFTWARE\Microsoft\Cryptography',
        '/v',
        'MachineGuid',
        '/reg:64',
      ]),
    );
    return m == null ? '' : m[1]!.trim().toLowerCase();
  }
  if (Platform.isMacOS) {
    final m = RegExp(r'"IOPlatformUUID"\s*=\s*"([^"]+)"')
        .firstMatch(run('ioreg', ['-rd1', '-c', 'IOPlatformExpertDevice']));
    return m == null ? '' : m[1]!.trim().toLowerCase();
  }
  for (final p in ['/etc/machine-id', '/var/lib/dbus/machine-id']) {
    try {
      final v = File(p).readAsStringSync().trim().toLowerCase();
      if (v.isNotEmpty) return v;
    } on FileSystemException {
      // next
    }
  }
  return '';
}

Uint8List? _storeKey;

/// Machine ID from the app (Android: ANDROID_ID). Set it before the first store access.
String? storeMachineId;

/// Key of the store on this PC (or phone).
Uint8List get storeKey =>
    _storeKey ??= makeStoreKey(storeSecret, storeMachineId ?? machineId());

/// The hidden folder of the encrypted firmware files (made if needed). Same as the PySide6 Flasher:
/// Windows %LOCALAPPDATA%, Linux $XDG_DATA_HOME or ~/.local/share, macOS ~/Library/Application
/// Support; then SnatchPark/Flasher/FirmwareFiles.
String storeDir({Map<String, String>? environment}) {
  final env = environment ?? Platform.environment;
  final sep = Platform.pathSeparator;
  final home = env['HOME'] ?? env['USERPROFILE'] ?? '.';
  final String base;
  if (Platform.isWindows) {
    base = (env['LOCALAPPDATA'] ?? '').isNotEmpty
        ? env['LOCALAPPDATA']!
        : '$home${sep}AppData${sep}Local';
  } else if (Platform.isMacOS) {
    base = '$home/Library/Application Support';
  } else {
    base = (env['XDG_DATA_HOME'] ?? '').isNotEmpty
        ? env['XDG_DATA_HOME']!
        : '$home/.local/share';
  }
  final d = Directory('$base${sep}SnatchPark${sep}Flasher$sep$firmwareDirName');
  d.createSync(recursive: true);
  return d.path;
}

/// Bytes of a file: decrypted if it is a store file (.spf), else as it is.
/// [FileSystemException] if missing, [StoreError] if a store file does not open.
/// Store files are decrypted once: the plain bytes stay in a cache until the file changes
/// (time or size). Do not change the returned bytes.
Uint8List readStoreFile(String path, {List<int>? key}) {
  if (!isStoreFile(path)) return File(path).readAsBytesSync();
  final f = File(path);
  final stat = f.statSync();
  if (stat.type == FileSystemEntityType.notFound) {
    throw FileSystemException('Cannot open file', path);
  }
  final k = key ?? storeKey;
  final id =
      '$path|${stat.modified.microsecondsSinceEpoch}|${stat.size}|${k.join(',')}';
  final hit = _plainCache.remove(path);
  if (hit != null && hit.$1 == id) {
    _plainCache[path] = hit; // most recent last
    return hit.$2;
  }
  final plain = storeDecrypt(baseName(path), f.readAsBytesSync(), k);
  _plainCache[path] = (id, plain);
  while (_plainCache.length > _plainCacheSize) {
    _plainCache.remove(_plainCache.keys.first);
  }
  return plain;
}

const _plainCacheSize = 16;
final _plainCache = <String, (String, Uint8List)>{};

/// (temp folder, jobs) for the CLI: each store file is decrypted into a new temporary folder
/// with its plain name. Other files stay. The caller deletes the folder.
(Directory?, List<(Region, String)>) plainJobs(
  List<(Region, String)> jobs, {
  List<int>? key,
}) {
  Directory? tmp;
  final out = <(Region, String)>[];
  try {
    for (final (region, path) in jobs) {
      if (!isStoreFile(path)) {
        out.add((region, path));
        continue;
      }
      tmp ??= Directory.systemTemp.createTempSync('spf-');
      final plain = '${tmp.path}${Platform.pathSeparator}${baseName(path)}';
      File(plain).writeAsBytesSync(readStoreFile(path, key: key), flush: true);
      out.add((region, plain));
    }
  } catch (_) {
    tmp?.deleteSync(recursive: true);
    rethrow;
  }
  return (tmp, out);
}

/// [FileStore] that writes and reads `<name>.spf` (encrypted) in a folder. For the downloads.
class EncryptedDirectoryStore implements FileStore {
  EncryptedDirectoryStore(String path, {this.key})
    : _dir = DirectoryStore(path);
  final DirectoryStore _dir;

  /// Key for tests. Null: the key of this PC.
  final List<int>? key;

  @override
  Future<Uint8List?> read(String name) async {
    final b = await _dir.read('$name$storeExt');
    if (b == null) return null;
    try {
      return storeDecrypt(name, b, key ?? storeKey);
    } on StoreError {
      return null; // not readable: download again
    }
  }

  @override
  Future<void> write(String name, List<int> bytes) =>
      _dir.write('$name$storeExt', storeEncrypt(name, bytes, key ?? storeKey));

  @override
  Future<void> delete(String name) => _dir.delete('$name$storeExt');

  /// The names of the files in the folder (without `.spf`).
  Future<List<String>> names() async {
    final d = Directory(_dir.path);
    if (!d.existsSync()) return [];
    final out = <String>[];
    for (final f in d.listSync().whereType<File>()) {
      final n = f.uri.pathSegments.last; // baseName() would remove .spf
      if (n.endsWith(storeExt)) {
        out.add(n.substring(0, n.length - storeExt.length));
      }
    }
    return out;
  }
}
