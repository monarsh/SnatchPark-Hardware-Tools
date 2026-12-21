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
  final outputs = <String, List<int>>{};
  @override
  String get location => 'memory';
  @override
  String? get dialogFolder => null;
  @override
  bool get canChooseFolder => false;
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
    final store = MemoryStore();
    final ws = Workspace(store);
    await ws.load();
    ws.gated.setCsv(csv);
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
    final ws = Workspace(MemoryStore());
    await ws.load();
    ws.gated.setCsv(csv);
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
      final ws = Workspace(MemoryStore());
      await ws.load();
      ws.gated.setCsv(csv);
      await tester.pumpWidget(App(ws));
      await tester.pumpAndSettle();
      // Gated/ANPR System: SD Card Config + Internal Config. Baylock System: SD Card Config.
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

  testWidgets('Baylock System tab: SD Card Config, own table, own CSV', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = MemoryStore();
    final ws = Workspace(store);
    await ws.load();
    ws.gated.setCsv(csv);
    await tester.pumpWidget(App(ws));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Baylock System'));
    await tester.pumpAndSettle();
    // The Baylock table is named SD Card Config too; no Internal Config.
    expect(find.text('SD Card Config'), findsOneWidget);
    expect(find.text('Internal Config'), findsNothing);
    expect(
      find.text(
        'No mainboards. Click Add Row or Load CSV, or Sign In to download from the server.',
      ),
      findsWidgets,
    );
    await tester.tap(
      find.descendant(
        of: find.byType(BaylockSystemTab),
        matching: find.text('Add Row'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Baylock Log TCP Port'), findsOneWidget);
    expect(find.text('Begate Domain'), findsNothing);
    ws.baylock.setValue(ws.baylock.poles.single, 'Mainboard ID', '11');
    final r = await ws.generateConfigs(ws.baylock);
    expect(r.done, 1);
    final sample = File('../../../tests/fixtures/baylock/config-11.txt')
        .readAsBytesSync();
    expect(store.outputs['config-11.txt'], sample);
    expect(ws.poles.length, 2); // Gated/ANPR table does not change
  });

  testWidgets('Sign In downloads, each change syncs back', (tester) async {
    downloadEvery = const Duration(
      hours: 1,
    ); // the timed download has its own test
    addTearDown(() => downloadEvery = const Duration(seconds: 5));
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(account.signOut);
    SharedPreferences.setMockInitialValues({
      'configs/user': 'configgen@company.com',
      'configs/password': 'pw',
      'configs/key': 'spc_old',
    });
    final server = FakeServer();
    apiTransportFactory = () => server;
    addTearDown(() => apiTransportFactory = createApiTransport);
    final ws = Workspace(MemoryStore());
    await ws.load();
    ws.gated.setCsv(csv);
    await tester.pumpWidget(App(ws));
    await tester.pumpAndSettle();

    // Not signed in: no Fetch/Push buttons, Sync Now is off, changes stay here.
    expect(find.text('Fetch from Server'), findsNothing);
    expect(find.text('Push to Server'), findsNothing);
    await tester.tap(find.text('Sync Now').first);
    await tester.pumpAndSettle();
    ws.setValue(ws.rowOf('2016')!, 'Language', 'my');
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(server.calls, isEmpty);
    expect(find.textContaining('after Sign In'), findsOneWidget);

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
    expect(
      find.text('Config PC'),
      findsOneWidget,
    ); // display name, not the email
    expect(server.logins.single, {
      'email': 'configgen@company.com',
      'password': 'pw',
      'app': 'configs',
    });
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('configs/key'), isNull); // old key removed
    // Restart: the saved session stays (no new sign-in).
    expect(prefs.getString('configs/session'), 'tok');
    expect(prefs.getString('configs/sessionApp'), 'configs');
    final again = ServerAccount();
    await again.restore();
    expect(again.signedIn, isTrue);
    expect(again.user, 'Config PC'); // display name (server v3.0.0-rc.1)

    // Sign In: the change made while signed out goes first, then both tables download.
    expect(server.configs['2016']!['language'], 'my');
    expect(server.calls, containsAll(['GET /gated', 'GET /baylock']));
    expect(find.text('Mainboard 2006'), findsOneWidget);
    expect(find.text('Mainboard 2016'), findsOneWidget);
    expect(ws.baylock.poles.single.id, '11');
    expect(find.textContaining('Synced'), findsOneWidget);

    // A change: sent after 2 seconds.
    server.calls.clear();
    ws.setValue(ws.rowOf('2006')!, 'Language', 'my');
    await tester.pump(const Duration(seconds: 1));
    expect(server.calls, isEmpty);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(server.calls.where((c) => c != 'GET /gated'), ['PUT /gated/2006']);
    expect(server.configs['2006']!['language'], 'my');

    // Another user changes the IP of 2006 on the server; this user changes the language.
    // Only the language is sent: the other user's IP stays.
    server.calls.clear();
    server.configs['2006']!['ip_address'] = '10.9.9.9';
    ws.setValue(ws.rowOf('2006')!, 'Language', 'en');
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(server.calls, contains('PUT /gated/2006'));
    expect(server.puts.last, {'language': 'en'});
    expect(server.configs['2006']!['ip_address'], '10.9.9.9');
    expect(server.configs['2006']!['language'], 'en');

    // A new row, a removed server row, and a row with a problem.
    final row = ws.gated.addPole();
    ws.setValue(row, 'Mainboard ID', '2100');
    ws.removePole(ws.rowOf('2007')!);
    ws.setValue(ws.gated.addPole(), 'Mainboard ID', '0123');
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(server.calls, containsAll(['POST /gated', 'DELETE /gated/2007']));
    expect(server.configs.keys, containsAll(['2100', '2006']));
    expect(server.configs.containsKey('2007'), isFalse);
    expect(server.configs.containsKey('0123'), isFalse);
    expect(find.text('Details'), findsOneWidget);
    expect(find.textContaining('Rows not sent'), findsOneWidget);
    expect(server.logins.length, 1); // one session for all calls
    expect(server.tokens.toSet(), {'Bearer tok'});

    // Baylock tab: its own type on the server.
    await tester.tap(find.text('Baylock System'));
    await tester.pumpAndSettle();
    expect(ws.baylock.poles.single['Baylock Log TCP Port'], '5240');
    ws.baylock.setValue(
      ws.baylock.poles.single,
      'Baylock Log TCP Port',
      '5241',
    );
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(server.calls, contains('PUT /baylock/11'));

    await tester.tap(find.text('Sign Out'));
    await tester.pumpAndSettle();
    expect(account.signedIn, isFalse);
    expect(server.calls.last, 'POST /mbfirmware/api/auth/logout');
    expect(prefs.getString('configs/session'), isNull);
    expect(find.text('Sign In'), findsOneWidget);
  });

  testWidgets('Sign In asks for the email; an old user name is not shown', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'configs/user': 'configgen'});
    apiTransportFactory = () => FakeServer();
    addTearDown(() => apiTransportFactory = createApiTransport);
    final ws = Workspace(MemoryStore());
    await ws.load();
    await tester.pumpWidget(App(ws));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign In'));
    await tester.pumpAndSettle();
    final email = tester.widget<TextField>(
      find.widgetWithText(TextField, 'Email'),
    );
    expect(email.controller!.text, '');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });

  testWidgets('401: signed out, the sync stops', (tester) async {
    downloadEvery = const Duration(
      hours: 1,
    ); // the timed download has its own test
    addTearDown(() => downloadEvery = const Duration(seconds: 5));
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(account.signOut);
    SharedPreferences.setMockInitialValues({
      'configs/user': 'configgen@company.com',
    });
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
    ws.setValue(ws.rowOf('2006')!, 'Language', 'my');
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(account.signedIn, isFalse);
    expect(prefs.getString('configs/session'), isNull);
    expect(find.textContaining('signed out'), findsWidgets);
    expect(server.logins.length, 1); // no automatic sign-in
    expect(find.text('Sign In'), findsOneWidget);
  });

  testWidgets('download every 5 seconds, local changes first', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(account.signOut);
    SharedPreferences.setMockInitialValues({
      'configs/user': 'configgen@company.com',
      'configs/password': 'pw',
    });
    final server = FakeServer();
    apiTransportFactory = () => server;
    addTearDown(() => apiTransportFactory = createApiTransport);
    final ws = Workspace(MemoryStore());
    await ws.load();
    await tester.pumpWidget(App(ws));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign In'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, 'Sign In'),
      ),
    );
    await tester.pumpAndSettle();
    expect(ws.gated.poles.map((p) => p.id), ['2006', '2007']);

    // No server change: the table stays (same rows, no user edit counted).
    final edits = ws.gated.edits;
    server.calls.clear();
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(server.calls, containsAll(['GET /gated', 'GET /baylock']));
    expect(ws.gated.poles.map((p) => p.id), ['2006', '2007']);
    expect(ws.gated.edits, edits);

    // A change on the server (another user): in the table within 5 seconds.
    server.configs['2008'] = {...server.configs['2006']!, 'mb_id': '2008'};
    server.configs['2006']!['language'] = 'my';
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(ws.gated.poles.map((p) => p.id), ['2006', '2007', '2008']);
    expect(ws.rowOf('2006')!['Language'], 'my');
    expect(find.textContaining('server change'), findsOneWidget);

    // A local change waits to be sent: the timed download does not overwrite it.
    server.calls.clear();
    ws.setValue(ws.rowOf('2007')!, 'Language', 'my');
    await tester.pump(const Duration(seconds: 1));
    expect(server.calls.where((c) => c.startsWith('GET')), isEmpty);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(server.calls, contains('PUT /gated/2007'));
    expect(server.configs['2007']!['language'], 'my');
    expect(ws.rowOf('2007')!['Language'], 'my');

    // Signed out: no more timed downloads.
    await tester.tap(find.text('Sign Out'));
    await tester.pumpAndSettle();
    server.calls.clear();
    await tester.pump(const Duration(seconds: 10));
    expect(server.calls, isEmpty);
  });

  test('a saved web page session (rc37/rc38) is not used', () async {
    SharedPreferences.setMockInitialValues({
      'configs/session': 'tok',
      'configs/sessionUrl': defaultFirmwareUrl,
    });
    apiTransportFactory = () => FakeServer();
    addTearDown(() => apiTransportFactory = createApiTransport);
    final a = ServerAccount();
    await a.restore();
    expect(a.signedIn, isFalse);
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
  final puts = <Map<String, Object?>>[];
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
      return HttpAnswer(
        200,
        {'set-cookie': 'sp_session=tok; Path=/; HttpOnly'},
        Uint8List.fromList(
          utf8.encode('{"user": {"display_name": "Config PC"}}'),
        ),
      );
    }
    tokens.add(headers['Authorization'] ?? '');
    if (expired) return jsonAnswer(401, {'error': 'Not authenticated'});
    if (path.endsWith('/api/auth/logout')) return jsonAnswer(200, {});
    if (method == 'GET' && path == '/baylock') return jsonAnswer(200, baylock);
    if (method == 'GET') return jsonAnswer(200, configs.values.toList());
    if (method == 'DELETE') {
      final id = path.split('/').last;
      configs.remove(id);
      return jsonAnswer(200, {'deleted': id});
    }
    final data = (jsonDecode(utf8.decode(body!)) as Map)
        .cast<String, Object?>();
    if (method == 'PUT' && path.startsWith('/baylock/')) {
      final c = baylock.single..addAll(data.cast<String, String>());
      return jsonAnswer(200, c);
    }
    if (method == 'PUT') {
      puts.add(data);
      final c = configs[path.split('/').last]!..addAll(data);
      return jsonAnswer(200, c);
    }
    configs[data['mb_id'] as String] = data;
    return jsonAnswer(201, data);
  }
}

void defaultCsvTests() {
  test('the tables start empty (no automatic list.csv)', () async {
    final store = MemoryStore();
    final ws = Workspace(store);
    await ws.load();
    expect(ws.poles, isEmpty);
    expect(ws.baylock.poles, isEmpty);
    final r = await ws.generateConfigs();
    expect(r.done, 0);
    expect(store.outputs, isEmpty);
  });
}
