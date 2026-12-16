// Dart flasher core = Python flasher_core (tests/fixtures/flasher/expected.json).
// Make the fixtures again with: python3 tools/make_fixtures.py
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:snatchpark_core/snatchpark_core.dart';
import 'package:test/test.dart';

final dir = '../../../tests/fixtures/flasher';
final expected = jsonDecode(
  File('$dir/expected.json').readAsStringSync(),
) as Map<String, dynamic>;

Uint8List file(String name) => File('$dir/files/$name').readAsBytesSync();

/// Python result: a value, or {"error": message}.
Object? run(Object? Function() fn) {
  try {
    return fn();
  } on FileError catch (e) {
    return {'error': e.message};
  } on AddressError catch (e) {
    return {'error': e.message};
  }
}

String hexOf(List<int> b) =>
    [for (final x in b) x.toRadixString(16).padLeft(2, '0')].join();

List<Object> regionList(List<Region> rs) => [
  for (final r in rs) [r.name, r.start, r.size, r.sectorIndexes],
];

Uint8List pattern(int n, int seed) =>
    Uint8List.fromList([for (var i = 0; i < n; i++) (i * 7 + seed) & 0xFF]);

List<Map<String, dynamic>> cases(String key) =>
    (expected[key] as List).cast<Map<String, dynamic>>();

void main() {
  final regions = {for (final r in defaultRegions) r.name: r};

  test('sectors', () {
    expect([
      for (final s in sectors) [s.index, s.start, s.size],
    ], expected['sectors']);
  });

  test(
    'default regions',
    () => expect(regionList(defaultRegions), expected['default_regions']),
  );

  test('make_regions', () {
    for (final c in cases('make_regions')) {
      final starts = (c['starts'] as Map).cast<String, int>();
      expect(
        run(() => regionList(makeRegions(starts))),
        c['result'],
        reason: '$starts',
      );
    }
  });

  test('parse_address', () {
    for (final c in cases('parse_address')) {
      expect(
        run(() => parseFlashAddress(c['text'])),
        c['result'],
        reason: c['text'],
      );
    }
  });

  test('config_area', () {
    for (final c in cases('config_area')) {
      expect(
        run(() {
          final (s, e) = configArea(c['addr']);
          return [s, e];
        }),
        c['result'],
        reason: '${c['addr']}',
      );
    }
  });

  test('version_from_name', () {
    for (final c in cases('version_from_name')) {
      expect(
        run(() => versionFromName(c['name'])),
        c['result'],
        reason: c['name'],
      );
    }
  });

  test('check_version', () {
    for (final c in cases('check_version')) {
      expect(
        run(() => checkVersion(c['text'])),
        c['result'],
        reason: c['text'],
      );
    }
  });

  test('check_file', () {
    for (final c in cases('check_file')) {
      expect(
        run(() => checkFile(regions[c['region']]!, c['file'], file(c['file']))),
        c['result'],
        reason: '${c['file']} in ${c['region']}',
      );
    }
  });

  test('hex_ranges', () {
    for (final c in cases('hex_ranges')) {
      expect(
        run(
          () => [
            for (final (s, e) in hexRanges(file(c['file']))) [s, e],
          ],
        ),
        c['result'],
        reason: c['file'],
      );
    }
  });

  test('config_blob and config_info', () {
    for (final c in cases('config_blob')) {
      expect(
        run(() {
          final b = configBlob(c['file'], file(c['file']), c['addr']);
          return {'blob': hexOf(b), 'info': configInfo(b)};
        }),
        c['result'],
        reason: '${c['file']} at ${c['addr']}',
      );
    }
  });

  test('app_image and app_metadata', () {
    for (final c in cases('app_metadata')) {
      expect(
        run(() {
          final img = appImage(
            regions[c['region']]!,
            c['file'],
            file(c['file']),
          );
          return {
            'image_sha256': sha256.convert(img).toString(),
            'image_size': img.length,
            'metadata': hexOf(appMetadata(img, c['version'])),
          };
        }),
        c['result'],
        reason: '${c['file']} ${c['region']} ${c['version']}',
      );
    }
  });

  test('build_sector1 and read_metadata', () {
    final olds = {
      'ff': Uint8List(sector1.size)..fillRange(0, sector1.size, 0xFF),
      'pattern': pattern(sector1.size, 11),
    };
    for (final c in cases('sector1')) {
      expect(
        run(() {
          final addr = c['addr'] as int;
          final cfg = c['config'] == null
              ? null
              : configBlob(c['config'], file(c['config']), addr);
          final meta = c['app'] == null
              ? null
              : appMetadata(
                  appImage(regions['Application']!, c['app'], file(c['app'])),
                  c['version'],
                );
          final img = buildSector1(
            olds[c['old']]!,
            config: cfg,
            metadata: meta,
            configAddr: addr,
          );
          return {
            'sha256': sha256.convert(img).toString(),
            'metadata': readMetadata(img),
          };
        }),
        c['result'],
        reason: '$c',
      );
    }
    expect(
      run(() => buildSector1(Uint8List(100)..fillRange(0, 100, 0xFF))),
      expected['build_sector1_bad_size'],
    );
  });

  test('read_metadata with odd version bytes', () {
    final img = Uint8List(sector1.size)..fillRange(0, sector1.size, 0xFF);
    final off = metaAddr - sector1.start;
    img.setRange(off, off + 21, [
      0x34, 0x12, 0x10, 0, 0, 0, //
      ...ascii.encode("it's"),
      0xFF,
      ...ascii.encode('"x'),
      0,
      ...ascii.encode('junk'),
      0,
      0,
      0,
      0,
      0,
    ]);
    expect(readMetadata(img), expected['read_metadata_weird']);
  });

  group('file lists', () {
    final folder = Directory('$dir/folder');
    final names = [
      for (final f in folder.listSync().whereType<File>())
        if (f.uri.pathSegments.last != firmwareIndexName)
          f.uri.pathSegments.last,
    ];
    final index = parseFirmwareIndex(
      File('${folder.path}/$firmwareIndexName').readAsStringSync(),
    );

    test('firmware_files and firmware_file', () {
      for (final c in cases('firmware_files')) {
        final why = '${c['board']} ${c['region']} ${c['ext']} ${c['system']}';
        expect(
          firmwareFiles(
            names,
            index,
            c['region'],
            c['board'],
            c['ext'],
            c['system'],
          ),
          c['result'],
          reason: why,
        );
        expect(
          firmwareFile(
            names,
            index,
            c['region'],
            c['board'],
            c['ext'],
            c['system'],
          ),
          c['first'],
          reason: why,
        );
      }
    });

    test('file_version', () {
      for (final c in cases('file_version')) {
        expect(
          run(() => fileVersion(c['name'], index)),
          c['result'],
          reason: c['name'],
        );
      }
    });

    test('file_device_id', () {
      for (final c in cases('file_device_id')) {
        expect(fileDeviceId(c['name'], index), c['result'], reason: c['name']);
      }
    });
  });

  test('boards', () {
    for (final c in cases('board_for_device')) {
      expect(boardForDevice(c['id']), c['result']);
    }
    expect({
      for (final b in boards.keys) b: boardUsesConfig(b),
    }, expected['board_uses_config']);
  });

  test('CLI arguments', () {
    for (final c in cases('connect_args')) {
      expect(connectArgs(c['mode'], c['freq']), c['result']);
    }
    expect(eraseChipArgs('Under Reset', 950), expected['erase_chip_args']);
    expect(
      readSector1Args('Normal', 4000, 'Backups/sector1.bin'),
      expected['read_sector1_args'],
    );
    final custom = {
      for (final r in makeRegions({
        'Bootloader': 0x08000000,
        'Update': 0x08010000,
        'Application': 0x08080000,
      }))
        r.name: r,
    };
    for (final c in cases('flash_args')) {
      final rmap = c['regions'] == 'default' ? regions : custom;
      final jobs = [
        for (final j in c['jobs'] as List) (rmap[j[0]]!, j[1] as String),
      ];
      final o = c['options'] as Map<String, dynamic>;
      expect(
        flashArgs(
          jobs,
          mode: o['mode'] ?? 'Normal',
          freqKhz: o['freq_khz'] ?? 4000,
          verify: o['verify'] ?? true,
          reset: o['reset'] ?? true,
          sector1File: o['sector1_file'],
        ),
        c['result'],
        reason: '$c',
      );
    }
    for (final c in cases('parse_device_id')) {
      expect(parseDeviceId(c['text']), c['result'], reason: c['text']);
    }
  });
}
