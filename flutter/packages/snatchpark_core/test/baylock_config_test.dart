// Baylock config: the user's sample file (tests/fixtures/baylock/config-11.txt, 2026-12-17).
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:snatchpark_core/snatchpark_core.dart';
import 'package:test/test.dart';

void main() {
  final sample = File('../../../tests/fixtures/baylock/config-11.txt')
      .readAsStringSync();

  test('defaults with ID 11 give the sample file byte by byte', () {
    final p = Pole.defaults(baylockSchema)..values['Mainboard ID'] = '11';
    expect(configText(p, baylockSchema), sample);
    expect(checkPole(p, baylockSchema), isEmpty);
  });

  test('baylock_list.csv round trip, Gated-only columns are ignored', () {
    final p = Pole.defaults(baylockSchema)
      ..values['Mainboard ID'] = '12'
      ..values['Controller TCP Port'] = '8801';
    final csv = poleCsv([p], baylockSchema);
    expect(csv.split('\r\n').first, baylockSchema.headers.join(','));
    final back = parsePoleCsv(csv, baylockSchema).poles.single;
    expect(configText(back, baylockSchema), configText(p, baylockSchema));
    final gatedCsv = parsePoleCsv(
      'Mainboard ID,Begate Domain\r\n13,x\r\n',
      baylockSchema,
    );
    expect(gatedCsv.warnings.single.message, contains('Begate Domain'));
    expect(gatedCsv.poles.single['System'], 'baylock');
  });

  test('checks: System is only baylock, ports and IPs as Gated/ANPR', () {
    final p = Pole.defaults(baylockSchema)
      ..values['Mainboard ID'] = '14'
      ..values['System'] = 'anpr'
      ..values['Baylock Log TCP Port'] = '70000';
    final w = checkPole(p, baylockSchema).map((e) => e.message).join('\n');
    expect(w, contains('System'));
    expect(w, contains('Baylock Log TCP Port'));
  });

  test('internal HEX is made from a Baylock config file', () {
    final hex = makeInternalHex(ascii.encode(sample));
    expect(hex.fileName, 'InternalConfig-11.hex');
  });
}
