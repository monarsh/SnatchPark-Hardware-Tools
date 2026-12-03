// Dart output must be the same bytes as the Python/bash output (tests/fixtures).
// Make the fixtures again with: python3 tools/make_fixtures.py
import 'dart:convert';
import 'dart:io';

import 'package:snatchpark_core/snatchpark_core.dart';
import 'package:test/test.dart';

final fixtures = Directory('../../../tests/fixtures');

/// Git does not store empty folders, so a missing expected/ means "no output files".
Map<String, List<int>> expectedFiles(Directory d) => {
  if (d.existsSync())
    for (final f in d.listSync().whereType<File>())
      f.uri.pathSegments.last: f.readAsBytesSync(),
};

/// Same as the SD script with -x: config files, then the Internal HEX of each new file.
Map<String, List<int>> sdOutput(String csv) {
  final out = <String, List<int>>{};
  for (final pole in parsePoleCsv(csv).poles) {
    final bytes = ascii.encode(configText(pole));
    out[configFileName(pole)] = bytes;
    final hex = makeInternalHex(bytes);
    out[hex.fileName] = ascii.encode(hex.hex);
  }
  return out;
}

Map<String, List<int>> internalOutput(Directory input, int base) {
  final out = <String, List<int>>{};
  final files = input.listSync().whereType<File>().toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  for (final f in files) {
    try {
      final hex = makeInternalHex(f.readAsBytesSync(), base: base);
      out[hex.fileName] = ascii.encode(hex.hex);
    } on InternalHexError {
      // Refused: no output file (the script prints FAIL).
    }
  }
  return out;
}

void expectSame(Map<String, List<int>> have, Map<String, List<int>> want) {
  expect(have.keys.toSet(), want.keys.toSet(), reason: 'file names');
  for (final name in want.keys) {
    expect(have[name], want[name], reason: name);
  }
}

void main() {
  test('fixtures folder exists', () => expect(fixtures.existsSync(), isTrue));

  group('SD Card config', () {
    final dirs =
        Directory('${fixtures.path}/config')
            .listSync()
            .whereType<Directory>()
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));
    for (final d in dirs) {
      test(d.uri.pathSegments[d.uri.pathSegments.length - 2], () {
        final csv = File('${d.path}/input.csv').readAsStringSync();
        expectSame(
          sdOutput(csv),
          expectedFiles(Directory('${d.path}/expected')),
        );
      });
    }
  });

  group('Internal HEX', () {
    final dirs =
        Directory('${fixtures.path}/internal')
            .listSync()
            .whereType<Directory>()
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));
    for (final d in dirs) {
      test(d.uri.pathSegments[d.uri.pathSegments.length - 2], () {
        final base = parseHexAddress(
          File('${d.path}/address.txt').readAsStringSync(),
        );
        expectSame(
          internalOutput(Directory('${d.path}/input'), base),
          expectedFiles(Directory('${d.path}/expected')),
        );
      });
    }
  });
}
