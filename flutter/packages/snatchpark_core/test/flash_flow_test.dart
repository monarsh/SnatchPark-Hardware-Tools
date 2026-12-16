// Dart flash flow + CliProgrammer = PySide6 Flasher (tests/fixtures/flasher_flow, fake CLI).
// The fixture was made by tools/make_flow_fixture.py (PySide6 Flasher, removed in v1.1.0-rc20). It is frozen.
@TestOn('linux || mac-os')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:snatchpark_core/flasher_io.dart';
import 'package:snatchpark_core/snatchpark_core.dart';
import 'package:test/test.dart';

final root = Directory('../../..').absolute.path;
final flowDir = '$root/tests/fixtures/flasher_flow';
final fakeCli = '$root/tests/fake_cli/STM32_Programmer_CLI';
final scenarios = (jsonDecode(
  File('$flowDir/scenarios.json').readAsStringSync(),
) as List).cast<Map<String, dynamic>>();
final expected = jsonDecode(
  File('$flowDir/expected.json').readAsStringSync(),
) as Map<String, dynamic>;

const logPrefixes = [
  'OK',
  'FAIL',
  'WARN',
  'Sector 1 backup',
  'App metadata',
  'Internal config',
  'Board set to', //
  '      If sector 1',
];

void main() {
  final files = Directory('$flowDir/files').resolveSymbolicLinksSync();
  late Directory backups;

  setUp(() => backups = Directory.systemTemp.createTempSync('backups'));
  tearDown(() => backups.deleteSync(recursive: true));

  String generic(String text) {
    var t = text.replaceAll('$files/', 'files/');
    return t.replaceAllMapped(
      RegExp(
        '${RegExp.escape(backups.path)}/sector1-\\d{8}-\\d{6}-\\d{3}-(read2|read|write|before-erase)\\.bin',
      ),
      (m) => '<backups>/${m[1]}.bin',
    );
  }

  for (final sc in scenarios) {
    test(sc['name'], () async {
      final log = File('${backups.path}/../${sc['name']}-$pid.jsonl');
      if (log.existsSync()) log.deleteSync();
      final fail = sc['fail'];
      final p = CliProgrammer(
        fakeCli,
        backups.path,
        environment: {
          'FAKE_CLI_LOG': log.path,
          'FAKE_CLI_DEVICE': sc['device'] ?? '0x413',
          'FAKE_CLI_FAIL': fail == true
              ? '1'
              : (fail == 'write' ? 'write' : '0'),
          'FAKE_CLI_READ': sc['read'] ?? 'good',
        },
      );
      final c = Connection(sc['mode'] ?? 'Normal', sc['freq'] ?? 4000);
      final lines = <String>[];
      void addLog(String l) {
        if (logPrefixes.any(l.startsWith)) lines.add(generic(l));
      }

      final messages = <String>[];
      final starts = {
        for (final n in regionNames)
          n: parseFlashAddress(
            (sc['starts'] as Map?)?[n] ?? hex8(defaultStarts[n]!),
          ),
      };
      Uint8List? read(String path) {
        final f = File(path);
        return f.existsSync() ? f.readAsBytesSync() : null;
      }

      FirmwareIndex noIndex(String _) => const {};
      switch (sc['action']) {
        case 'detect':
          await runDetect(p, c, addLog);
        case 'erase':
          await runErase(p, c, addLog);
        case 'flash':
          final regions = makeRegions(starts);
          final chosen = (sc['files'] as Map?) ?? {};
          try {
            final plan = prepareFlash(
              rows: [
                for (final r in regions)
                  RegionChoice(
                    r,
                    chosen[r.name] != null,
                    chosen[r.name] == null ? '' : '$files/${chosen[r.name]}',
                  ),
              ],
              board: sc['board'] ?? '4 Inch LCD Version',
              configEnabled: sc['config'] != null,
              configPath: sc['config'] == null ? '' : '$files/${sc['config']}',
              configAddress: sc['config_addr'] ?? '0x08004004',
              readFile: read,
              indexFor: noIndex,
            );
            await runFlash(
              p,
              c,
              plan,
              addLog,
              indexFor: noIndex,
              verify: sc['verify'] ?? true,
              reset: sc['reset'] ?? true,
            );
          } on FlowWarning catch (w) {
            messages.add('$w');
          }
      }
      final calls = <Map<String, Object?>>[];
      if (log.existsSync()) {
        for (final l in log.readAsLinesSync()) {
          final j = jsonDecode(l) as Map<String, dynamic>;
          calls.add({
            'args': [
              for (final a in j['args'] as List)
                (a as String).contains('/') ? generic(a) : a,
            ],
            'writes': {
              for (final e in (j['writes'] as Map).entries)
                generic(e.key as String): e.value,
            },
          });
        }
        log.deleteSync();
      }
      final want = expected[sc['name']] as Map<String, dynamic>;
      expect(messages, want['messages'], reason: 'message box text');
      expect(calls, want['calls'], reason: 'CLI calls and written bytes');
      expect(lines, want['log'], reason: 'log lines');
    });
  }
}
