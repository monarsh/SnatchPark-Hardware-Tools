import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'store.dart';

const _folderKey = 'workFolder';

bool get _desktop => Platform.isWindows || Platform.isLinux || Platform.isMacOS;

Future<Store> createStore() async {
  final prefs = await SharedPreferences.getInstance();
  String folder;
  if (_desktop) {
    folder =
        prefs.getString(_folderKey) ??
        '${(await getApplicationDocumentsDirectory()).path}${Platform.pathSeparator}SnatchPark Config Generator';
  } else {
    folder = (await getApplicationDocumentsDirectory()).path;
  }
  return IoStore(prefs, folder);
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
  bool get canChooseFolder => _desktop;

  @override
  Future<String?> readListCsv() async {
    final f = File(_path('list.csv'));
    return await f.exists() ? await f.readAsString() : null;
  }

  @override
  Future<void> writeListCsv(String text) async {
    await Directory(_folder).create(recursive: true);
    await File(_path('list.csv')).writeAsString(text, flush: true);
  }

  @override
  Future<Map<String, List<int>>> readOutputs() async {
    final out = <String, List<int>>{};
    if (!await _outDir.exists()) return out;
    final files =
        await _outDir.list().where((e) => e is File).cast<File>().toList()
          ..sort((a, b) => a.path.compareTo(b.path));
    for (final f in files) {
      out[f.uri.pathSegments.last] = await f.readAsBytes();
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
    if (!_desktop) return false;
    final uri = await FilePicker.pickDirectory(
      dialogTitle: 'Work folder (list.csv and Config_Files)',
    );
    if (uri == null || uri.scheme != 'file') return false;
    _folder = uri.toFilePath();
    await _prefs.setString(_folderKey, _folder);
    return true;
  }
}
