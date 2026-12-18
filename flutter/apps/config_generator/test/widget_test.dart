import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:configgenerator/main.dart';
import 'package:configgenerator/server_sync.dart';
import 'package:configgenerator/store.dart';
import 'package:configgenerator/store_io.dart'
    show isOldWorkFolder, isOtherProgramFolder, programFolder;
import 'package:configgenerator/workspace.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snatchpark_core/snatchpark_core.dart';

/// Store in memory for the tests.
class MemoryStore implements Store {
  String? csv;
  final outputs = <String, List<int>>{};
  @override
  String get location => 'memory';
  @override
  String? get dialogFolder => null;
  @override
  bool get canChooseFolder => false;
  @override
  Future<String?> readListCsv([String name = 'list.csv']) async =>
      name == 'list.csv' ? csv : other[name];
  @override
  Future<void> writeListCsv(String text, [String name = 'list.csv']) async =>
      name == 'list.csv' ? csv = text : other[name] = text;
  final other = <String, String>{};
  @override
  Future<Map<String, List<int>>> readOutputs() async => Map.of(outputs);
  @override
  Future<void> writeOutput(String name, List<int> bytes) async =>
      outputs[name] = bytes;
  @override
  Future<void> deleteOutput(String name) async => outputs.remove(name);
  @override
  Future<bool> chooseFolder() async => false;
}

const csv = 'Mainboard ID,System\r\n2016,anpr\r\n2018,gated\r\n';

void main() {
  defaultCsvTests();
  test('a saved folder of an older version is not used', () {
    final root = Directory.systemTemp.createTempSync('cg');
    addTearDown(() => root.deleteSync(recursive: true));
    final sep = Platform.pathSeparator;
    final old = Directory('${root.path}${sep}Gen-v0.3.0-rc5')..createSync();
    final now = Directory('${root.path}${sep}Gen-v1.1.0-rc24')..createSync();
    final docs = Directory('${root.path}${sep}Documents')..createSync();
    const name = 'SnatchPark_Mainboard_Config_Generator';
    File('${old.path}$sep$name').writeAsStringSync('x');
    File('${now.path}$sep$name').writeAsStringSync('x');
    final exe = '${now.path}$sep$name';
    expect(isOtherProgramFolder(old.path, exe), isTrue);
    expect(isOtherProgramFolder(now.path, exe), isFalse);
    expect(isOtherProgramFolder('${now.path}$sep', exe), isFalse);
    expect(isOtherProgramFolder(docs.path, exe), isFalse);
  });
  test('old work folders: gone, old program name, old package folder', () {
    final root = Directory.systemTemp.createTempSync('cg');
    addTearDown(() => root.deleteSync(recursive: true));
    final sep = Platform.pathSeparator;
    Directory mk(String n) => Directory('${root.path}$sep$n')..createSync();
    const name = 'SnatchPark_Mainboard_Config_Generator';
    final now = mk('SnatchPark_Mainboard_Config_Generator-v1.1.0-rc32-Windows');
    File('${now.path}$sep$name').writeAsStringSync('x');
    final exe = '${now.path}$sep$name';
    // v0.3.0-rc5: other program name.
    final rc5 = mk('Gen-v0.3.0-rc5');
    File('${rc5.path}${sep}SnatchPark_Config_Generator.exe')
        .writeAsStringSync('x');
    // Old package folder without the program (only list.csv left).
    final rc3 = mk('SnatchPark_Mainboard_Config_Generator-v1.1.0-rc3-Windows');
    final docs = mk('Documents');
    expect(isOldWorkFolder(rc5.path, exe), isTrue);
    expect(isOldWorkFolder(rc3.path, exe), isTrue);
    expect(isOldWorkFolder('${rc3.path}${sep}Config', exe), isTrue); // gone
    expect(isOldWorkFolder('${root.path}${sep}deleted', exe), isTrue);
    expect(isOldWorkFolder(docs.path, exe), isFalse);
    expect(isOldWorkFolder(now.path, exe), isFalse);
    expect(isOldWorkFolder('${now.path}${sep}lists', exe), isFalse);
  });

  test('macOS: the program folder is the folder of the .app', () {
    final root = Directory.systemTemp.createTempSync('cg');
    addTearDown(() => root.deleteSync(recursive: true));
    final sep = Platform.pathSeparator;
    const app = 'SnatchPark Mainboard Config Generator.app';
    String exeIn(String dir) => [
      dir,
      app,
      'Contents',
      'MacOS',
      'SnatchPark Mainboard Config Generator',
    ].join(sep);
    final old = '${root.path}${sep}old';
    final now = '${root.path}${sep}new';
    for (final d in [old, now]) {
      Directory(File(exeIn(d)).parent.path).createSync(recursive: true);
    }
    expect(programFolder(exeIn(now)), now);
    expect(isOtherProgramFolder(old, exeIn(now)), isTrue);
    expect(isOtherProgramFolder(now, exeIn(now)), isFalse);
  });
  test('generate config files, then HEX', () async {
    final store = MemoryStore()..csv = csv;
    final ws = Workspace(store);
    await ws.load();
    expect(ws.poles.length, 2);
    final r = await ws.generateConfigs();
    expect(r.done, 2);
    expect(
      store.outputs.keys,
      containsAll(['config-2016.txt', 'config-2018.txt']),
    );
    expect(
      ascii.decode(store.outputs['config-2018.txt']!),
      contains('SYSTEM=gated\r\n'),
    );
    expect(ws.configFiles.length, 2);
    final h = await ws.generateHex();
    expect(h.done, 2);
    expect(
      store.outputs.keys,
      containsAll(['InternalConfig-2016.hex', 'InternalConfig-2018.hex']),
    );
    expect((await ws.exportZip()).length, greaterThan(100));
  });

  test('bad address is refused', () async {
    final ws = Workspace(MemoryStore()..csv = csv);
    await ws.load();
    await ws.generateConfigs();
    ws.address = 'xyz';
    final r = await ws.generateHex();
    expect(r.done, 0);
    expect(r.messages.single, contains('not a hex address'));
  });

  for (final size in [const Size(1400, 900), const Size(400, 800)]) {
    testWidgets('app shows tabs and poles at ${size.width.toInt()} px', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final ws = Workspace(MemoryStore()..csv = csv);
      await ws.load();
      await tester.pumpWidget(App(ws));
      await tester.pumpAndSettle();
      // Gated/ANPR System: SD Card Config + Internal Config. Baylock System: Baylock Config.
      expect(find.text('Gated/ANPR System'), findsOneWidget);
      expect(find.text('Baylock System'), findsOneWidget);
      expect(find.text('SD Card Config'), findsOneWidget);
      expect(find.text('Internal Config'), findsOneWidget);
      expect(find.text('Mainboard 2016'), findsOneWidget);
      await tester.tap(find.text('Mainboard 2018'));
      await tester.pumpAndSettle();
      // The editor shows the selected pole.
      expect(
        find.byWidgetPredicate(
          (w) => w is TextField && w.controller?.text == '2018',
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Baylock Config tab: own table, own CSV, file as the sample', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = MemoryStore()..csv = csv;
    final ws = Workspace(store);
    await ws.load();
    await tester.pumpWidget(App(ws));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Baylock System'));
    await tester.pumpAndSettle();
    expect(
      find.text('No mainboards. Click Add Row, Load CSV or Fetch from Server.'),
      findsWidgets,
    );
    await tester.tap(find.text('Add Row').last);
    await tester.pumpAndSettle();
    expect(find.text('Baylock Log TCP Port'), findsOneWidget);
    expect(find.text('Begate Domain'), findsNothing);
    ws.baylock.setValue(ws.baylock.poles.single, 'Mainboard ID', '11');
    final r = await ws.generateConfigs(ws.baylock);
    expect(r.done, 1);
    final sample = File('../../../tests/fixtures/baylock/config-11.txt')
        .readAsBytesSync();
    expect(store.outputs['config-11.txt'], sample);
    expect(store.other['baylock_list.csv'], startsWith('Mainboard ID,'));
    expect(ws.poles.length, 2); // Gated/ANPR table does not change
  });

  testWidgets('Sign In, Fetch from Server and Push to Server', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(account.signOut);
    SharedPreferences.setMockInitialValues({
      'configs/user': 'configgen',
      'configs/password': 'pw',
      'configs/key': 'spc_old',
    });
    final server = FakeServer();
    apiTransportFactory = () => server;
    addTearDown(() => apiTransportFactory = createApiTransport);
    final ws = Workspace(MemoryStore());
    await ws.load();
    await tester.pumpWidget(App(ws));
    await tester.pumpAndSettle();

    // Not signed in: Fetch is off.
    final fetch = find.text('Fetch from Server').first;
    await tester.tap(fetch);
    await tester.pumpAndSettle();
    expect(server.calls, isEmpty);

    await tester.tap(find.text('Sign In'));
    await tester.pumpAndSettle();
    expect(find.text('Remember password on this device'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, 'Sign In'),
      ),
    );
    await tester.pumpAndSettle();
    expect(account.signedIn, isTrue);
    expect(find.text('Sign Out'), findsOneWidget);
    expect(server.logins.single, {'username': 'configgen', 'password': 'pw'});
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('configs/key'), isNull); // old key removed
    // Restart: the saved session stays (no new sign-in).
    expect(prefs.getString('configs/session'), 'tok');
    final again = ServerAccount();
    await again.restore();
    expect(again.signedIn, isTrue);
    expect(again.user, 'configgen');

    await tester.tap(fetch);
    await tester.pumpAndSettle();
    expect(find.text('Mainboard 2006'), findsOneWidget);
    expect(find.text('Mainboard 2007'), findsOneWidget);

    ws.setValue(ws.rowOf('2006')!, 'Language', 'my');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Push to Server'));
    await tester.pumpAndSettle();
    expect(find.text('Change 2006 (language)'), findsOneWidget);
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    expect(find.text('1 of 1 change(s) sent.'), findsOneWidget);
    expect(server.configs['2006']!['language'], 'my');
    expect(server.calls.where((c) => c.startsWith('PUT')), ['PUT /gated/2006']);
    expect(server.logins.length, 1); // one session for all calls
    expect(server.tokens.toSet(), {'Bearer tok'});
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    // Baylock tab: its own type on the server.
    await tester.tap(find.text('Baylock System'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fetch from Server').last);
    await tester.pumpAndSettle();
    expect(server.calls, contains('GET /baylock'));
    expect(ws.baylock.poles.single.id, '11');
    expect(ws.baylock.poles.single['Baylock Log TCP Port'], '5240');

    await tester.tap(find.text('Sign Out'));
    await tester.pumpAndSettle();
    expect(account.signedIn, isFalse);
    expect(server.calls.last, 'POST /mbfirmware/api/auth/logout');
    expect(prefs.getString('configs/session'), isNull);
    expect(find.text('Sign In'), findsOneWidget);
  });

  testWidgets('401: signed out, Fetch is off again', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(account.signOut);
    SharedPreferences.setMockInitialValues({'configs/user': 'configgen'});
    final server = FakeServer();
    apiTransportFactory = () => server;
    addTearDown(() => apiTransportFactory = createApiTransport);
    final ws = Workspace(MemoryStore());
    await ws.load();
    await tester.pumpWidget(App(ws));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign In'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Password'), 'pw');
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, 'Sign In'),
      ),
    );
    await tester.pumpAndSettle();
    expect(account.signedIn, isTrue);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('configs/password'), isNull); // not remembered

    server.expired = true;
    await tester.tap(find.text('Fetch from Server').first);
    await tester.pumpAndSettle();
    expect(account.signedIn, isFalse);
    expect(prefs.getString('configs/session'), isNull);
    expect(find.textContaining('signed out'), findsWidgets);
    expect(server.logins.length, 1); // no automatic sign-in
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Sign In'), findsOneWidget);
  });
}

/// Fake OTA server (Configs API) in memory.
class FakeServer implements ApiTransport {
  final configs = <String, Map<String, Object?>>{
    for (final id in ['2006', '2007'])
      id: {
        for (final e in serverFields.entries) e.value: configDefaults[e.key],
        'mb_id': id,
      },
  };
  final baylock = [
    {'mb_id': '11', 'system': 'baylock'},
  ];
  final calls = <String>[];
  final tokens = <String>[];
  final logins = <Object?>[];
  bool expired = false;

  @override
  Future<HttpAnswer> send(
    String method,
    Uri url,
    Map<String, String> headers, [
    List<int>? body,
  ]) async {
    final path = url.path.replaceFirst('/mbfirmware/api/configs-api', '');
    calls.add('$method $path');
    if (path.endsWith('/api/auth/login')) {
      expect(headers['X-SP-Request'], '1');
      logins.add(jsonDecode(utf8.decode(body!)));
      return HttpAnswer(200, {
        'set-cookie': 'sp_session=tok; Path=/; HttpOnly',
      }, Uint8List.fromList(utf8.encode('{"user": {}}')));
    }
    tokens.add(headers['Authorization'] ?? '');
    if (expired) return jsonAnswer(401, {'error': 'Not authenticated'});
    if (path.endsWith('/api/auth/logout')) return jsonAnswer(200, {});
    if (method == 'GET' && path == '/baylock') return jsonAnswer(200, baylock);
    if (method == 'GET') return jsonAnswer(200, configs.values.toList());
    final data = (jsonDecode(utf8.decode(body!)) as Map)
        .cast<String, Object?>();
    if (method == 'PUT') {
      final c = configs[path.split('/').last]!..addAll(data);
      return jsonAnswer(200, c);
    }
    configs[data['mb_id'] as String] = data;
    return jsonAnswer(201, data);
  }
}

void defaultCsvTests() {
  test('default list.csv is written when the folder has none', () async {
    final store = MemoryStore();
    final ws = Workspace(store, defaultCsv: 'Pole ID,System\n2016,anpr\n');
    await ws.load();
    expect(ws.poles.length, 1);
    expect(store.csv, isNotNull);
  });

  test('an existing list.csv is kept', () async {
    final store = MemoryStore()..csv = 'Pole ID\n1\n2\n';
    final ws = Workspace(store, defaultCsv: 'Pole ID\n9\n');
    await ws.load();
    expect(ws.poles.length, 2);
  });
}
