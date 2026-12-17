import 'package:shared_preferences/shared_preferences.dart';

import 'package:snatchpark_core/snatchpark_core.dart' show ApiTransport;

import 'store.dart';

/// Web: no Configs API (the browser blocks requests to the OTA server).
ApiTransport? createApiTransport() => null;

const _csvKey = 'listCsv';

Future<Store> createStore() async =>
    WebStore(await SharedPreferences.getInstance());

class WebStore implements Store {
  WebStore(this._prefs);

  final SharedPreferences _prefs;
  final _outputs = <String, List<int>>{};

  @override
  String? get dialogFolder => null;

  @override
  String get location => 'Browser (use Export ZIP to save the files)';

  @override
  bool get canChooseFolder => false;

  @override
  Future<String?> readListCsv([String name = 'list.csv']) async =>
      _prefs.getString(_key(name));

  @override
  Future<void> writeListCsv(String text, [String name = 'list.csv']) =>
      _prefs.setString(_key(name), text);

  String _key(String name) => name == 'list.csv' ? _csvKey : 'csv/$name';

  @override
  Future<Map<String, List<int>>> readOutputs() async => Map.of(_outputs);

  @override
  Future<void> writeOutput(String name, List<int> bytes) async =>
      _outputs[name] = List.of(bytes);

  @override
  Future<void> deleteOutput(String name) async => _outputs.remove(name);

  @override
  Future<bool> chooseFolder() async => false;
}
