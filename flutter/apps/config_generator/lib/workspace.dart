/// App state: the pole list (SD Card tab) and the config files (Internal Config tab).
///
/// Same behavior as the PySide6 tool:
/// - Start: the config-*.txt files in Config_Files. The tables start empty; Sign In downloads
///   them from the OTA server.
/// - "Generate Config Files" writes `config-<ID>.txt`.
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

/// One SD card config table (Gated/ANPR or Baylock) and its CSV file.
class ConfigTable extends ChangeNotifier {
  ConfigTable(this.schema, this.csvName);

  final ConfigSchema schema;

  /// The file name of Save CSV and the ZIP: list.csv (Gated/ANPR) or baylock_list.csv.
  final String csvName;

  /// Rows. Rows with no Mainboard ID stay in the table but get no file.
  final List<Pole> poles = [];

  /// Rows from the OTA server: row -> its Mainboard ID on the server (identity map).
  /// A changed Mainboard ID of such a row is a rename on the server.
  final Map<Pole, String> serverOrigin = Map.identity();

  /// The server fields of each server row at its last download or send (identity map). The
  /// sync sends only the fields the user changed since then (see [planPush]).
  final Map<Pole, Map<String, String>> serverBase = Map.identity();

  /// Mainboard IDs of server rows that were removed from the table (Remove Selected, Clear
  /// All). The sync deletes them on the server.
  final Set<String> deletedOnServer = {};

  /// Counts the user changes (not the server downloads). The sync sends the table when it
  /// changes.
  int edits = 0;

  void _edited() {
    edits++;
    notifyListeners();
  }

  /// Notes from the last CSV read (ignored columns).
  List<String> loadNotes = [];

  void setCsv(String csv) {
    final list = parsePoleCsv(csv, schema);
    serverOrigin.clear();
    serverBase.clear();
    poles
      ..clear()
      ..addAll(list.poles);
    loadNotes = [
      for (final w in [...list.warnings, ...list.skipped]) w.message,
    ];
    _edited();
  }

  /// Load a CSV file (Load CSV). The table is replaced.
  void importCsv(List<int> bytes) =>
      setCsv(utf8.decode(bytes, allowMalformed: true));

  String exportCsv() => poleCsv(poles, schema);

  /// Download from the server: the table gets the server configs (in server order).
  void setFromServer(Map<String, Map<String, String>> server) {
    serverOrigin.clear();
    serverBase.clear();
    deletedOnServer.clear();
    poles.clear();
    for (final e in server.entries) {
      final p = poleFromFields(e.value, schema);
      poles.add(p);
      serverOrigin[p] = e.key;
      serverBase[p] = poleToServer(p, schema);
    }
    loadNotes = [];
    notifyListeners();
  }

  /// True when the table has the same rows, in the same order, as [server] (all rows from
  /// the server, same IDs, same values).
  bool sameAsServer(Map<String, Map<String, String>> server) {
    if (poles.length != server.length) return false;
    var i = 0;
    for (final e in server.entries) {
      final p = poles[i++];
      if (serverOrigin[p] != e.key) return false;
      final s = poleFromFields(e.value, schema);
      for (final k in schema.headers) {
        if ((p.values[k] ?? '') != (s.values[k] ?? '')) return false;
      }
    }
    return true;
  }

  /// After a push: the row has this Mainboard ID on the server now.
  void markPushed(Pole p, String id) {
    serverOrigin[p] = id;
    serverBase[p] = poleToServer(p, schema);
    notifyListeners();
  }

  /// The row with this Mainboard ID.
  Pole? rowOf(String id) {
    for (final p in poles) {
      if (trimSpace(p.id) == id) return p;
    }
    return null;
  }

  Pole addPole() {
    final p = Pole.defaults(schema);
    poles.add(p);
    _edited();
    return p;
  }

  Pole duplicatePole(Pole src) {
    final p = Pole(Map.of(src.values))..values['Mainboard ID'] = '';
    poles.insert(poles.indexOf(src) + 1, p);
    _edited();
    return p;
  }

  void removePole(Pole p) {
    poles.remove(p);
    final id = serverOrigin.remove(p);
    serverBase.remove(p);
    if (id != null) deletedOnServer.add(id);
    _edited();
  }

  void clearPoles() {
    poles.clear();
    deletedOnServer.addAll(serverOrigin.values);
    serverOrigin.clear();
    serverBase.clear();
    _edited();
  }

  /// The row is from the server (a removal deletes it there).
  bool isFromServer(Pole p) => serverOrigin.containsKey(p);

  void setValue(Pole p, String column, String value) {
    if (p.values[column] == value) return;
    p.values[column] = value;
    _edited();
  }

  /// Problems of one row: bad values and a duplicate ID.
  List<String> problems(Pole p) {
    final out = [for (final w in checkPole(p, schema)) w.message];
    if (p.id.isNotEmpty && poles.where((x) => x.id == p.id).length > 1) {
      out.add(
        'Mainboard ${p.id}: the ID is used more than one time. The file is overwritten.',
      );
    }
    return out;
  }
}

class Workspace extends ChangeNotifier {
  Workspace(this.store) {
    gated.addListener(notifyListeners);
    baylock.addListener(notifyListeners);
  }

  final Store store;

  /// Gated/ANPR System tab, SD Card Config. File name of Save CSV and the ZIP: list.csv.
  final gated = ConfigTable(gatedSchema, 'list.csv');

  /// Baylock System tab, SD Card Config. File name of Save CSV and the ZIP: baylock_list.csv.
  final baylock = ConfigTable(baylockSchema, 'baylock_list.csv');

  List<ConfigTable> get tables => [gated, baylock];

  /// Gated/ANPR rows (short form for [gated]).
  List<Pole> get poles => gated.poles;
  Map<Pole, String> get serverOrigin => gated.serverOrigin;
  List<String> get loadNotes => gated.loadNotes;
  void importCsv(List<int> bytes) => gated.importCsv(bytes);
  String exportCsv() => gated.exportCsv();
  void setFromServer(Map<String, Map<String, String>> server) =>
      gated.setFromServer(server);
  void markPushed(Pole p, String id) => gated.markPushed(p, id);
  Pole? rowOf(String id) => gated.rowOf(id);
  Pole addPole() => gated.addPole();
  Pole duplicatePole(Pole src) => gated.duplicatePole(src);
  void removePole(Pole p) => gated.removePole(p);
  void clearPoles() => gated.clearPoles();
  void setValue(Pole p, String column, String value) =>
      gated.setValue(p, column, value);
  List<String> problems(Pole p) => gated.problems(p);

  /// Internal Config tab: config file name -> bytes (in list order).
  final Map<String, List<int>> configFiles = {};

  String address = '0x08004000';

  /// At the start: Config_Files of the work folder. The tables start empty: Sign In downloads
  /// them from the OTA server (user 2026-12-18, option B: no automatic list.csv). Load CSV
  /// and Save CSV still import and export a table.
  Future<void> load() async {
    await reloadConfigFiles();
  }

  /// "Generate Config Files" of one tab: writes `config-<ID>.txt` for each row.
  Future<Report> generateConfigs([ConfigTable? table]) async {
    final t = table ?? gated;
    final messages = <String>[];
    var done = 0;
    final seen = <String>{};
    for (final p in t.poles) {
      final id = trimSpace(p.id);
      if (id.isEmpty) continue;
      messages.addAll([for (final w in checkPole(p, t.schema)) w.message]);
      if (!seen.add(id)) {
        messages.add(
          'Mainboard $id: the ID is used more than one time. The file is overwritten.',
        );
      }
      final name = 'config-$id.txt';
      final bytes = ascii.encode(configText(p, t.schema));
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
    for (final t in tables) {
      if (t == baylock && t.poles.isEmpty) continue;
      final csv = utf8.encode(t.exportCsv());
      archive.addFile(ArchiveFile(t.csvName, csv.length, csv));
    }
    final outputs = await store.readOutputs();
    for (final e in outputs.entries) {
      archive.addFile(
        ArchiveFile('$outputFolderName/${e.key}', e.value.length, e.value),
      );
    }
    return Uint8List.fromList(ZipEncoder().encode(archive));
  }

  /// A new work folder: Config_Files is read again. The tables do not change (they sync with
  /// the OTA server).
  Future<bool> chooseFolder() async {
    if (!await store.chooseFolder()) return false;
    configFiles.clear();
    _fromFolder.clear();
    await load();
    return true;
  }
}
