/// Where the app keeps list.csv and the Config_Files folder.
///
/// Desktop: the program folder (if not writable: Documents/SnatchPark Mainboard Config Generator).
///   The user can select another folder. Layout as the PySide6 tool: list.csv + Config_Files/.
/// Android: the app documents folder, or a folder the user selects (Documents, Download).
/// iOS: the app documents folder (shown in the Files app).
/// At the first start, the default list.csv (app asset) is written to the folder.
/// Web: browser memory. list.csv is kept in the browser storage. Use Export ZIP to save files.
library;

import 'package:snatchpark_core/snatchpark_core.dart' show ApiTransport;

import 'store_io.dart' if (dart.library.js_interop) 'store_web.dart' as impl;

const outputFolderName = 'Config_Files';

abstract class Store {
  /// Text for the UI, for example the folder path.
  String get location;

  /// Desktop: the start folder of the Load and Save dialogs (the work folder). Other: null.
  String? get dialogFolder;

  /// True on desktop: the user can select another work folder.
  bool get canChooseFolder;

  /// A table CSV in the work folder: list.csv (default) or baylock_list.csv.
  Future<String?> readListCsv([String name = 'list.csv']);
  Future<void> writeListCsv(String text, [String name = 'list.csv']);

  /// All files in Config_Files: name -> bytes.
  Future<Map<String, List<int>>> readOutputs();
  Future<void> writeOutput(String name, List<int> bytes);
  Future<void> deleteOutput(String name);

  /// Select another work folder. Returns false if the user cancels.
  Future<bool> chooseFolder();
}

Future<Store> createStore() => impl.createStore();

/// HTTP for the Configs API (OTA server). null: not on this platform (web).
ApiTransport? createApiTransport() => impl.createApiTransport();
