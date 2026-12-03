import 'dart:convert';

import 'package:configgenerator/main.dart';
import 'package:configgenerator/store.dart';
import 'package:configgenerator/workspace.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Store in memory for the tests.
class MemoryStore implements Store {
  String? csv;
  final outputs = <String, List<int>>{};
  @override
  String get location => 'memory';
  @override
  bool get canChooseFolder => false;
  @override
  Future<String?> readListCsv() async => csv;
  @override
  Future<void> writeListCsv(String text) async => csv = text;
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

const csv = 'Pole ID,System\r\n2016,anpr\r\n2018,gated\r\n';

void main() {
  defaultCsvTests();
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
      expect(find.text('SD Card Config'), findsOneWidget);
      expect(find.text('Pole 2016'), findsOneWidget);
      await tester.tap(find.text('Pole 2018'));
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
