// Progress bar: Dart = Python (tests/progress_vector.json, tools/make_progress_vector.py).
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:snatchpark_core/flasher_io.dart';
import 'package:snatchpark_core/snatchpark_core.dart';
import 'package:test/test.dart';

void main() {
  final events = (jsonDecode(
    File('../../../tests/progress_vector.json').readAsStringSync(),
  ) as List).cast<Map<String, dynamic>>();

  test('progress vector = Python', () {
    final p = RunProgress();
    final t0 = DateTime(2026);
    for (final e in events) {
      final now = t0.add(
        Duration(microseconds: ((e['time'] as num) * 1e6).round()),
      );
      bool? logged;
      switch (e['event']) {
        case 'start':
          p.start(e['arg'] as int, now);
        case 'command':
          p.command((e['arg'] as List).cast<String>(), now);
        case 'line':
          logged = !p.line(e['arg'] as String, now);
        case 'finish':
          p.finish(e['arg'] as bool);
      }
      final at = '${e['event']} at ${e['time']}';
      expect(logged, e['logged'], reason: at);
      expect(p.value(now), closeTo(e['value'] as num, 1e-6), reason: at);
      expect(p.text(now), e['text'], reason: at);
    }
  });

  test('progress bar lines', () {
    expect(progressPercent('[=====     ]  45%'), 45);
    expect(progressPercent('███▒▒ 100%'), 100);
    expect(progressPercent('Erasing 50%'), isNull);
    expect(progressPercent('Device ID   : 0x413'), isNull);
    expect(blockCount('\u2588' * 50), 50);
    expect(blockCount('Read progress:'), isNull);
    expect(blockCount(''), isNull);
    // Windows CLI bytes: 0xDB = block (code page 437).
    final w = CliProgrammer.decodeWindowsCli([0x41, 0xDB, 0xDB, 0x0A]);
    expect(w, 'A\u2588\u2588\n');
    expect(runActions(['-c', 'port=SWD']), ['Connecting']);
    expect(runActions(['-e', 'all']), ['Erasing the full chip']);
  });

  test('flash args have no quiet mode (the CLI shows its percent)', () {
    expect(flashArgs([]), isNot(contains('-q')));
  });
}
