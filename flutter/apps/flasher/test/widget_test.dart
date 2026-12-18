import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:flasher/flasher_state.dart';
import 'package:flasher/main.dart';
import 'package:material_ui/material_ui.dart'
    show OutlinedButton, SelectionArea, Offset, Rect;
import 'package:flutter/widgets.dart' show Scrollable;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snatchpark_core/snatchpark_core.dart';

/// Fake STM32_Programmer_CLI (tests/fake_cli). Linux and macOS only.
final fakeCli =
    '${Directory('../../..').absolute.path}/tests/fake_cli/STM32_Programmer_CLI';

Future<FlasherState> newState() async {
  SharedPreferences.setMockInitialValues({});
  return FlasherState(await SharedPreferences.getInstance());
}

void main() {
  testWidgets('desktop screen shows the regions and the buttons', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final s = await newState();
    await tester.pumpWidget(App(state: s));
    expect(find.text(appTitle), findsOneWidget);
    for (final t in [
      'Detect Board',
      'Erase Chip',
      'Download Firmwares',
      'Flash Selected Regions', //
      'Bootloader',
      'Internal Config',
      'Update',
      'Application',
      'Default Setting',
    ]) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    expect(s.rows.map((r) => r.address), [
      '0x08000000',
      '0x08008000',
      '0x08060000',
    ]);
    expect(s.regionError, isNull);
  });

  testWidgets('not signed in: Sign In shows, Download Firmwares is off', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final s = await newState();
    await tester.pumpWidget(App(state: s));
    expect(s.signedIn, isFalse);
    expect(find.text('Sign In'), findsOneWidget);
    expect(find.text('Sign Out'), findsNothing);
    final download = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, 'Download Firmwares'),
    );
    expect(download.onPressed, isNull);
    await tester.tap(find.text('Sign In'));
    await tester.pumpAndSettle();
    expect(find.text('Remember password on this computer'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await s.downloadFirmwares(); // no session: nothing is sent
    expect(s.logLines.last, 'FAIL  Download: not signed in. Click Sign In.');
  });

  test('Download gets 401: signed out, reason for the dialog', () async {
    // flutter_test answers every HTTP request with 400: use the real HttpClient here.
    final overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = overrides);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      req.response.statusCode = 401;
      req.response.write('{"error": "Not authenticated"}');
      await req.response.close();
    });
    addTearDown(() => server.close(force: true));
    final url = 'http://127.0.0.1:${server.port}';
    SharedPreferences.setMockInitialValues({
      'server/url': url,
      'server/session': 'old',
      'server/sessionUser': 'flasher1',
      'server/sessionUrl': url,
      'server/sessionApp': 'flasher',
    });
    final s = FlasherState(await SharedPreferences.getInstance());
    expect(s.signedIn, isTrue);
    await s.downloadFirmwares();
    expect(s.signedIn, isFalse);
    expect(s.signedOutReason, 'the session ended');
    expect(s.prefs.getString('server/session'), isNull);
  });

  test('Sign Out and a 401 delete all downloaded files', () async {
    final overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = overrides);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      req.response.statusCode = req.uri.path.endsWith('/logout') ? 200 : 401;
      req.response.write('{"error": "Signed in elsewhere"}');
      await req.response.close();
    });
    addTearDown(() => server.close(force: true));
    final url = 'http://127.0.0.1:${server.port}';
    final session = {
      'server/url': url,
      'server/session': 'tok',
      'server/sessionUser': 'flasher1',
      'server/sessionUrl': url,
      'server/sessionApp': 'flasher',
    };
    final dir = Directory.systemTemp.createTempSync('fl-');
    addTearDown(() => dir.deleteSync(recursive: true));
    Future<FlasherState> withFiles() async {
      SharedPreferences.setMockInitialValues(session);
      final s = FlasherState(
        await SharedPreferences.getInstance(),
        usb: _FakeUsbFlash(),
        dataDir: dir.path,
      );
      Directory(s.configDir).createSync(recursive: true);
      File('${s.fwDir}/V1.0.0_Application_4InchLCD.hex').writeAsStringSync('x');
      File('${s.configDir}/InternalConfig-1.hex').writeAsStringSync('x');
      return s;
    }

    // Sign Out button.
    var s = await withFiles();
    expect(s.signedIn, isTrue);
    await s.signOut();
    expect(Directory(s.fwDir).listSync(), isEmpty);
    expect(s.logLines, contains('Signed out: 2 downloaded file(s) deleted.'));

    // Internal Config list: only the configs of the selected system.
    s = await withFiles();
    for (final t in ['gated', 'baylock']) {
      Directory('${s.configDir}/$t').createSync(recursive: true);
      File('${s.configDir}/$t/InternalConfig-$t.hex').writeAsStringSync('x');
    }
    s.loadConfigs();
    expect(s.configFiles.map(baseName), ['InternalConfig-gated.hex']);
    s.setSystem('Baylock');
    expect(s.configFiles.map(baseName), ['InternalConfig-baylock.hex']);
    await s.signOut();

    // 401 from the server (here during Download Firmwares).
    s = await withFiles();
    await s.downloadFirmwares();
    expect(s.signedIn, isFalse);
    expect(Directory(s.fwDir).listSync(), isEmpty);
  });

  testWidgets('a saved session stays after a restart', (tester) async {
    SharedPreferences.setMockInitialValues({
      'server/session': 'tok',
      'server/sessionUser': 'flasher1',
      'server/sessionUrl': defaultFirmwareUrl,
      'server/sessionApp': 'flasher',
    });
    final s = FlasherState(await SharedPreferences.getInstance());
    expect(s.signedIn, isTrue);
    expect(s.signedInUser, 'flasher1');
    // A web page session (rc37/rc38, no app): not used.
    SharedPreferences.setMockInitialValues({
      'server/session': 'tok',
      'server/sessionUrl': defaultFirmwareUrl,
    });
    expect(
      FlasherState(await SharedPreferences.getInstance()).signedIn,
      isFalse,
    );
    // Saved for another server URL: not used.
    SharedPreferences.setMockInitialValues({
      'server/session': 'tok',
      'server/sessionUrl': 'http://other',
    });
    expect(
      FlasherState(await SharedPreferences.getInstance()).signedIn,
      isFalse,
    );
  });

  testWidgets('desktop: short window scrolls, the log keeps its height', (
    tester,
  ) async {
    Future<Rect> logRect(Size window) async {
      tester.view.physicalSize = window;
      tester.view.devicePixelRatio = 1;
      final s = await newState();
      await tester.pumpWidget(App(state: s));
      await tester.pump();
      // Scroll to the end (a short window scrolls; a high window does not move).
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -3000));
      await tester.pump();
      return tester.getRect(find.byType(SelectionArea).last);
    }

    addTearDown(tester.view.reset);
    // High window: the log fills the rest of the window, no scroll.
    final big = await logRect(const Size(1400, 1300));
    expect(big.height, greaterThan(minLog + 20));
    // Short window (laptop 1366x768 less the title bar and task bar): the page scrolls and the
    // whole log is visible with its smallest height.
    final small = await logRect(const Size(1366, 600));
    expect(small.height, greaterThanOrEqualTo(minLog - 40));
    expect(small.bottom, lessThanOrEqualTo(600));
    expect(small.top, greaterThanOrEqualTo(0));
  });

  testWidgets('phone screen says flashing is not ready', (tester) async {
    await tester.pumpWidget(const App());
    expect(find.textContaining('not ready yet'), findsOneWidget);
  });

  testWidgets('Android screen: Detect Board shows the board', (tester) async {
    await tester.pumpWidget(App(phone: _FakePhone()));
    expect(find.text('Detect Board'), findsOneWidget);
    await tester.tap(find.text('Detect Board'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Board: STM32F405/407/415/417 (ID 0x413)'),
      findsOneWidget,
    );
    expect(find.textContaining('Result: OK'), findsOneWidget);
    await tester.tap(find.text('Read Sector 1'));
    await tester.pumpAndSettle();
    expect(find.textContaining('App metadata    : CRC 0x'), findsOneWidget);
    expect(find.textContaining('SHA-256         : '), findsOneWidget);
    expect(find.textContaining('Config          : empty'), findsOneWidget);
    expect(find.textContaining('Sector 1 read (16384 bytes)'), findsOneWidget);
    await tester.tap(find.text('Erase/Write Test'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Do not disconnect'), findsOneWidget);
    await tester.tap(find.text('Yes'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Write check     : same'), findsOneWidget);
    expect(
      find.textContaining('written back. The data is the same.'),
      findsOneWidget,
    );
  });

  testWidgets('Android Flasher: phone layout fits, Tests page opens', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final dir = Directory.systemTemp.createTempSync('fl-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final usb = _FakeUsbFlash();
    final s = FlasherState(
      await SharedPreferences.getInstance(),
      usb: usb,
      dataDir: dir.path,
    );
    await tester.pumpWidget(App(state: s, phone: usb));
    expect(s.canRun, isTrue);
    expect(s.fwDir, '${dir.path}/FirmwareFiles');
    for (final t in ['Detect Board', 'Bootloader', 'Internal Config']) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    await tester.scrollUntilVisible(
      find.text('Flash Selected Regions'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Flash Selected Regions'), findsOneWidget);
    // Save Log writes the full log to <app folder>/Logs (Android: then the share menu).
    await tester.scrollUntilVisible(
      find.text('Save Log'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Save Log'));
    await tester.pump();
    await tester.runAsync(() async {
      await tester.tap(find.text('Save Log'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
    final logs = Directory('${dir.path}/Logs').listSync();
    expect(logs, hasLength(1));
    final text = File(logs.single.path).readAsStringSync();
    expect(text, startsWith('SnatchPark Mainboard Flasher'));
    expect(text, contains('ST-LINK/V2 over USB OTG'));
    expect(
      s.logLines.last,
      startsWith('Log saved: ${dir.path}/Logs/flasher-log-'),
    );
    // Clear Log empties the log.
    await tester.tap(find.text('Clear Log'));
    await tester.pump();
    expect(s.logLines, isEmpty);
    await tester.scrollUntilVisible(
      find.byTooltip('ST-LINK Tests'),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byTooltip('ST-LINK Tests'));
    await tester.pumpAndSettle();
    expect(find.text('Erase/Write Test'), findsOneWidget);
  });

  test('Android Flasher: flash runs through the USB programmer', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = Directory.systemTemp.createTempSync('fl-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final usb = _FakeUsbFlash();
    final s = FlasherState(
      await SharedPreferences.getInstance(),
      usb: usb,
      dataDir: dir.path,
    );
    // A Bootloader file chosen with Browse (a plain file).
    final f = File(
      '${dir.path}/V1.0_Bootloader_X.hex',
    )..writeAsStringSync(':020000040800F2\n:0400000001020304F2\n:00000001FF\n');
    s.rows[0]
      ..path = f.path
      ..enabled = true;
    s.rows[1].enabled = false;
    s.rows[2].enabled = false;
    final plan = s.prepare();
    await s.flash(plan);
    expect(s.status, 'Flash complete', reason: s.logLines.join('\n'));
    expect(usb.jobs!.single.$2, f.path);
    expect(usb.fileBytes, f.readAsBytesSync());
    expect(s.progress, 1);
    expect(s.logLines.first, startsWith('ST-LINK/V2 over USB OTG'));
    expect(
      s.logLines.where((l) => l.startsWith('> ST-LINK (USB): ')),
      hasLength(2),
    );
    expect(s.logLines.where((l) => l.contains('%')), isEmpty);
  });

  test('bad address shows the region error', () async {
    final s = await newState();
    s.rows[1].address = '0x08009000';
    s.updateRegions();
    expect(s.regionError, 'Update 0x08009000 is not a sector start');
  });

  test('Detect Board with the fake CLI sets the board', () async {
    final s = await newState();
    s.cli = fakeCli;
    await s.detect();
    expect(
      s.deviceLabel,
      'Board: STM32F405xx/F415xx/F407xx/F417xx (ID 0x413), flash 1 MBytes',
    );
    expect(s.board, '4 Inch LCD Version');
    expect(s.detected, isTrue);
    expect(
      s.logLines,
      contains('Board set to 4 Inch LCD Version from the device ID.'),
    );
    expect(s.progress, 1);
    expect(s.progressText, startsWith('Step 1 of 1: Connecting'));
  }, testOn: 'linux || mac-os');

  test('Erase Chip with the fake CLI: progress to the end, no bar lines in the log', () async {
    final s = await newState();
    s.cli = fakeCli;
    addTearDown(s.removeBackups);
    await s.eraseChip();
    expect(s.status, 'Chip erased');
    expect(s.progress, 1);
    expect(s.progressText, startsWith('Step 2 of 2: Erasing the full chip'));
    expect(s.logLines.where((l) => l.contains('%')), isEmpty);
    expect(s.logLines, contains('Reading data done'));
  }, testOn: 'linux || mac-os');
}

/// USB programmer for the Android Flasher screen: records the flash call, answers like the
/// UsbProgrammer (CLI-style lines through onCommand and onOutput).
class _FakeUsbFlash extends _FakePhone {
  List<(Region, String)>? jobs;
  Uint8List? fileBytes;

  @override
  Future<StepResult> connect(Connection c) async {
    onCommand?.call(connectArgs(c.mode, c.freqKhz));
    return super.connect(c);
  }

  @override
  Future<StepResult> flash(
    Connection c,
    List<(Region, String)> jobs, {
    Uint8List? sector1,
    bool verify = true,
    bool reset = true,
  }) async {
    this.jobs = jobs;
    fileBytes = readFile?.call(jobs.first.$2);
    onCommand?.call(flashArgs(jobs, verify: verify, reset: reset));
    const out =
        'Erasing internal memory sectors [0 0] done\n[====      ]  40%\n'
        'File download complete\nDownload verified successfully\nMCU Reset\n';
    onOutput?.call(out);
    return const StepResult(true, out);
  }
}

/// Android programmer with a fixed Detect answer (the ST-LINK protocol has its own tests in core).
class _FakePhone extends UsbProgrammer {
  _FakePhone() : super(_NoUsb());
  @override
  Future<StepResult> connect(Connection c) async => const StepResult(
    true,
    'Device ID       : 0x413\nDevice name     : STM32F405/407/415/417\n'
    'Flash size      : 1 MBytes\n',
  );

  @override
  Future<StepResult> sector1WriteTest(Connection c) async =>
      const StepResult(true, 'Write check     : same as the backup (5 ms)\n');

  @override
  Future<Sector1Read> readSector1(Connection c, String tag) async {
    final data = Uint8List(16384)..fillRange(0, 16384, 0xFF);
    data.setRange(0x1000, 0x1006, [0x34, 0x12, 0x00, 0x10, 0x00, 0x00]);
    data.setRange(0x1006, 0x100B, 'v1.0'.codeUnits + [0]);
    final step = await connect(c);
    return Sector1Read(step, data, '/files/sector1-read.bin');
  }
}

class _NoUsb implements UsbTransport {
  @override
  Future<void> write(Uint8List data) async {}
  @override
  Future<Uint8List> read(int length) async => Uint8List(length);
}

/// The smallest desktop log height (main.dart).
const minLog = 260.0;
