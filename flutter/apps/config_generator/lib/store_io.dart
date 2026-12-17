import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snatchpark_core/snatchpark_core.dart';

import 'store.dart';

const _folderKey = 'workFolder';

ApiTransport? createApiTransport() => IoApiTransport();

/// Configs API over dart:io HttpClient.
class IoApiTransport implements ApiTransport {
  IoApiTransport({this.timeout = const Duration(seconds: 60)});
  final Duration timeout;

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
      throw ConfigsApiError('the server did not answer in time');
    } on SocketException catch (e) {
      throw ConfigsApiError(
        'cannot connect to ${url.authority}: ${e.osError?.message ?? e.message}',
      );
    } on HandshakeException catch (e) {
      throw ConfigsApiError('cannot connect to ${url.authority}: ${e.message}');
    } on HttpException catch (e) {
      throw ConfigsApiError('cannot connect to ${url.authority}: ${e.message}');
    } finally {
      client.close(force: true);
    }
  }
}

bool get _desktop => Platform.isWindows || Platform.isLinux || Platform.isMacOS;

/// The program on disk: the .app on macOS (`X.app/Contents/MacOS/X`), else the executable.
String programPath(String exe) {
  final sep = Platform.pathSeparator;
  final i = exe.lastIndexOf('.app${sep}Contents${sep}MacOS$sep');
  return i < 0 ? exe : exe.substring(0, i + 4);
}

/// The folder of the program (macOS: the folder of the .app).
String programFolder(String exe) => File(programPath(exe)).parent.path;

/// Desktop default: the program folder (list.csv and Config_Files next to the program).
/// If that folder is not writable: Documents/SnatchPark Mainboard Config Generator.
Future<String> _defaultFolder() async {
  if (_desktop) {
    final exeDir = programFolder(Platform.resolvedExecutable);
    if (await _writable(exeDir)) return exeDir;
    return '${(await getApplicationDocumentsDirectory()).path}${Platform.pathSeparator}SnatchPark Mainboard Config Generator';
  }
  return (await getApplicationDocumentsDirectory()).path;
}

/// True if the app can create the folder and write a file in it.
Future<bool> _writable(String folder) async {
  try {
    await Directory(folder).create(recursive: true);
    final f = File('$folder${Platform.pathSeparator}.snatchpark_write_test');
    await f.writeAsString('ok', flush: true);
    await f.delete();
    return true;
  } catch (_) {
    return false;
  }
}

Future<Store> createStore() async {
  final prefs = await SharedPreferences.getInstance();
  var folder = prefs.getString(_folderKey);
  if (folder != null &&
      _desktop &&
      isOtherProgramFolder(folder, Platform.resolvedExecutable)) {
    // A saved folder with the program in it is the folder of another (older) version: use the
    // folder of this version. A folder without the program (for example Documents) stays.
    folder = null;
    await prefs.remove(_folderKey);
  }
  if (folder == null || !await _writable(folder)) {
    folder = await _defaultFolder();
  }
  return IoStore(prefs, folder);
}

/// True if [folder] is not the folder of [exe] but has a program with the same file name.
bool isOtherProgramFolder(String folder, String exe) {
  final exeFile = File(programPath(exe));
  final sep = Platform.pathSeparator;
  String norm(String p) {
    var t = p.replaceAll('\\', '/');
    while (t.length > 1 && t.endsWith('/')) {
      t = t.substring(0, t.length - 1);
    }
    return Platform.isWindows ? t.toLowerCase() : t;
  }

  if (norm(folder) == norm(exeFile.parent.path)) return false;
  final name = exeFile.uri.pathSegments.last;
  final other = '$folder$sep$name';
  return File(other).existsSync() || Directory(other).existsSync();
}

class IoStore implements Store {
  IoStore(this._prefs, this._folder);

  final SharedPreferences _prefs;
  String _folder;

  String _path(String a, [String? b]) =>
      [_folder, a, ?b].join(Platform.pathSeparator);

  Directory get _outDir => Directory(_path(outputFolderName));

  @override
  String get location => _folder;

  @override
  String? get dialogFolder => _desktop ? _folder : null;

  /// Desktop and Android: the user can select the folder for list.csv and Config_Files.
  @override
  bool get canChooseFolder => _desktop || Platform.isAndroid;

  @override
  Future<String?> readListCsv([String name = 'list.csv']) async {
    final f = File(_path(name));
    return await f.exists() ? await f.readAsString() : null;
  }

  @override
  Future<void> writeListCsv(String text, [String name = 'list.csv']) async {
    await Directory(_folder).create(recursive: true);
    await File(_path(name)).writeAsString(text, flush: true);
  }

  @override
  Future<Map<String, List<int>>> readOutputs() async {
    final out = <String, List<int>>{};
    if (!await _outDir.exists()) return out;
    final files =
        await _outDir.list().where((e) => e is File).cast<File>().toList()
          ..sort((a, b) => a.path.compareTo(b.path));
    for (final f in files) {
      try {
        out[f.uri.pathSegments.last] = await f.readAsBytes();
      } catch (_) {
        // Android: a file from another app (or an old install) cannot be read.
      }
    }
    return out;
  }

  @override
  Future<void> writeOutput(String name, List<int> bytes) async {
    await _outDir.create(recursive: true);
    await File(_path(outputFolderName, name)).writeAsBytes(bytes, flush: true);
  }

  @override
  Future<void> deleteOutput(String name) async {
    final f = File(_path(outputFolderName, name));
    if (await f.exists()) await f.delete();
  }

  @override
  Future<bool> chooseFolder() async {
    String? path;
    if (_desktop) {
      final uri = await FilePicker.pickDirectory(
        dialogTitle: 'Work folder (list.csv and Config_Files)',
      );
      if (uri == null || uri.scheme != 'file') return false;
      path = uri.toFilePath();
    } else if (Platform.isAndroid) {
      // Android: a file path (not the content:// URI), so dart:io can write there.
      // Android 11+ lets the app write in Documents and Download.
      // ignore: deprecated_member_use
      path = await FilePicker.getDirectoryPath(
        dialogTitle: 'Save folder (list.csv and Config_Files)',
      );
    }
    if (path == null || path.isEmpty) return false;
    if (!await _writable(path)) {
      throw FileSystemException(
        'The app cannot write in this folder. Select a folder in Documents or Download.',
        path,
      );
    }
    _folder = path;
    await _prefs.setString(_folderKey, _folder);
    return true;
  }
}
