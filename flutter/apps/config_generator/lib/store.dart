/// Where the app keeps list.csv and the Config_Files folder.
///
/// Desktop: a work folder (default Documents/SnatchPark Config Generator, user can change it).
///   The layout is the same as the PySide6 tool: list.csv + Config_Files/.
/// Android, iOS: the app documents folder (iOS shows it in the Files app).
/// Web: browser memory. list.csv is kept in the browser storage. Use Export ZIP to save files.
library;

import 'store_io.dart' if (dart.library.js_interop) 'store_web.dart' as impl;

const outputFolderName = 'Config_Files';

abstract class Store {
  /// Text for the UI, for example the folder path.
  String get location;

  /// True on desktop: the user can select another work folder.
  bool get canChooseFolder;

  Future<String?> readListCsv();
  Future<void> writeListCsv(String text);

  /// All files in Config_Files: name -> bytes.
  Future<Map<String, List<int>>> readOutputs();
  Future<void> writeOutput(String name, List<int> bytes);
  Future<void> deleteOutput(String name);

  /// Select another work folder. Returns false if the user cancels.
  Future<bool> chooseFolder();
}

Future<Store> createStore() => impl.createStore();
