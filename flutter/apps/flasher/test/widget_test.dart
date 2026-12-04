import 'dart:io';
import 'dart:ui' show Size;

import 'package:flasher/flasher_state.dart';
import 'package:flasher/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

  testWidgets('phone screen says flashing is not ready', (tester) async {
    await tester.pumpWidget(const App());
    expect(find.textContaining('not ready yet'), findsOneWidget);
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
  }, testOn: 'linux || mac-os');
}
