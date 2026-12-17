/// App state: the pole list (SD Card tab) and the config files (Internal Config tab).
///
/// Same behavior as the PySide6 tool:
/// - Start: load list.csv and the config-*.txt files in Config_Files.
/// - "Generate Config Files" saves the table to list.csv, then writes `config-<ID>.txt`.
///   The new files also go to the Internal Config list.
/// - Internal "Generate HEX" writes `InternalConfig-<ID>.hex` to Config_Files.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snatchpark_core/snatchpark_core.dart';

import 'store.dart';

class Report {
  Report(this.done, this.messages);

  /// Number of files written.
  final int done;

  /// Warnings and failures, one line each.
  final List<String> messages;
}

class Workspace extends ChangeNotifier {
  Workspace(this.store, {this.defaultCsv});

  final Store store;

  /// Default pole list (app asset). Written to the work folder when it has no list.csv.
  final String? defaultCsv;

  /// SD Card tab rows. Rows with no Mainboard ID stay in the table but get no file.
  final List<Pole> poles = [];

  /// Internal Config tab: config file name -> bytes (in list order).
  final Map<String, List<int>> configFiles = {};

  /// Rows from the OTA server: row -> its Mainboard ID on the server (identity map).
  /// A changed Pole ID of such a row is a rename on the server.
  final Map<Pole, String> serverOrigin = Map.identity();

  /// Notes from the last CSV read (ignored columns).
  List<String> loadNotes = [];

  String address = '0x08004000';

  Future<void> load() async {
    var csv = await store.readListCsv();
    if (csv == null && defaultCsv != null) {
      csv = defaultCsv;
      try {
        await store.writeListCsv(csv!);
      } catch (_) {
        // Folder not writable: the table still shows the default list.
      }
    }
    if (csv != null) _setPoles(csv);
    await reloadConfigFiles();
  }

  void _setPoles(String csv) {
    final list = parsePoleCsv(csv);
    serverOrigin.clear();
    poles
      ..clear()
      ..addAll(list.poles);
    loadNotes = [
      for (final w in [...list.warnings, ...list.skipped]) w.message,
    ];
    notifyListeners();
  }

  /// Load a CSV file (File > Load CSV). The table is replaced.
  void importCsv(List<int> bytes) =>
      _setPoles(utf8.decode(bytes, allowMalformed: true));

  String exportCsv() => poleCsv(poles);

  /// Fetch from Server: the table gets the server configs (in server order).
  void setFromServer(Map<String, Map<String, String>> server) {
    serverOrigin.clear();
    poles.clear();
    for (final e in server.entries) {
      final p = poleFromFields(e.value);
      poles.add(p);
      serverOrigin[p] = e.key;
    }
    loadNotes = [];
    notifyListeners();
  }

  /// After a push: the row has this Mainboard ID on the server now.
  void markPushed(Pole p, String id) {
    serverOrigin[p] = id;
    notifyListeners();
  }

  /// The row of a push item: the row with this Pole ID.
  Pole? rowOf(String id) {
    for (final p in poles) {
      if (trimSpace(p.id) == id) return p;
    }
    return null;
  }

  Pole addPole() {
    final p = Pole.defaults();
    poles.add(p);
    notifyListeners();
    return p;
  }

  Pole duplicatePole(Pole src) {
    final p = Pole(Map.of(src.values))..values['Mainboard ID'] = '';
    poles.insert(poles.indexOf(src) + 1, p);
    notifyListeners();
    return p;
  }

  void removePole(Pole p) {
    poles.remove(p);
    serverOrigin.remove(p);
    notifyListeners();
  }

  void clearPoles() {
    poles.clear();
    serverOrigin.clear();
    notifyListeners();
  }

  void setValue(Pole p, String column, String value) {
    p.values[column] = value;
    notifyListeners();
  }

  /// Problems of one pole: bad values and a duplicate ID.
  List<String> problems(Pole p) {
    final out = [for (final w in checkPole(p)) w.message];
    if (p.id.isNotEmpty && poles.where((x) => x.id == p.id).length > 1) {
      out.add(
        'Mainboard ${p.id}: the ID is used more than one time. The file is overwritten.',
      );
    }
    return out;
  }

  /// SD Card "Generate Config Files".
  Future<Report> generateConfigs() async {
    final messages = <String>[];
    await store.writeListCsv(poleCsv(poles));
    var done = 0;
    final seen = <String>{};
    for (final p in poles) {
      final id = trimSpace(p.id);
      if (id.isEmpty) continue;
      messages.addAll([for (final w in checkPole(p)) w.message]);
      if (!seen.add(id)) {
        messages.add(
          'Mainboard $id: the ID is used more than one time. The file is overwritten.',
        );
      }
      final name = 'config-$id.txt';
      final bytes = ascii.encode(configText(p));
      try {
        await store.writeOutput(name, bytes);
        configFiles[name] = bytes;
        done++;
      } catch (e) {
        messages.add('FAIL $name: $e');
      }
    }
    notifyListeners();
    return Report(done, messages);
  }

  /// Internal tab: add the config-*.txt files in Config_Files (new and changed files).
  /// Files that were deleted from the folder are removed from the list.
  Future<void> reloadConfigFiles() async {
    final out = await store.readOutputs();
    final disk = {
      for (final e in out.entries)
        if (e.key.startsWith('config-') && e.key.endsWith('.txt'))
          e.key: e.value,
    };
    configFiles.removeWhere(
      (name, _) => !disk.containsKey(name) && _fromFolder.contains(name),
    );
    configFiles.addAll(disk);
    _fromFolder
      ..clear()
      ..addAll(disk.keys);
    notifyListeners();
  }

  final Set<String> _fromFolder = {};

  void addConfigFile(String name, List<int> bytes) {
    configFiles[name] = bytes;
    notifyListeners();
  }

  void removeConfigFile(String name) {
    configFiles.remove(name);
    notifyListeners();
  }

  void clearConfigFiles() {
    configFiles.clear();
    notifyListeners();
  }

  /// Internal "Generate HEX" for all files in the list.
  Future<Report> generateHex() async {
    final int base;
    try {
      base = parseHexAddress(address);
    } on FormatException catch (e) {
      return Report(0, [e.message]);
    }
    final messages = <String>[];
    final seen = <String, String>{};
    var done = 0;
    for (final e in configFiles.entries) {
      try {
        final hex = makeInternalHex(e.value, base: base);
        if (seen.containsKey(hex.safeId)) {
          messages.add(
            '${e.key}: ID ${hex.safeId} is also in ${seen[hex.safeId]}. The file is overwritten.',
          );
        }
        seen[hex.safeId] = e.key;
        await store.writeOutput(hex.fileName, ascii.encode(hex.hex));
        done++;
      } on InternalHexError catch (err) {
        messages.add('FAIL ${e.key}: $err');
      } catch (err) {
        messages.add('FAIL ${e.key}: $err');
      }
    }
    return Report(done, messages);
  }

  /// ZIP with list.csv and Config_Files/* (for phones and the web).
  Future<Uint8List> exportZip() async {
    final archive = Archive();
    final csv = utf8.encode(poleCsv(poles));
    archive.addFile(ArchiveFile('list.csv', csv.length, csv));
    final outputs = await store.readOutputs();
    for (final e in outputs.entries) {
      archive.addFile(
        ArchiveFile('$outputFolderName/${e.key}', e.value.length, e.value),
      );
    }
    return Uint8List.fromList(ZipEncoder().encode(archive));
  }

  Future<bool> chooseFolder() async {
    if (!await store.chooseFolder()) return false;
    poles.clear();
    serverOrigin.clear();
    configFiles.clear();
    _fromFolder.clear();
    await load();
    return true;
  }
}
