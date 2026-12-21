// Encrypted firmware store: Dart = Python (tests/store_vector.json, tools/make_store_vector.py).
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'dart:math';

import 'package:pointycastle/export.dart'
    show AEADParameters, AESEngine, GCMBlockCipher, KeyParameter;
import 'package:snatchpark_core/flasher_io.dart';
import 'package:snatchpark_core/snatchpark_core.dart';
import 'package:test/test.dart';

Uint8List _hex(String h) => Uint8List.fromList([
  for (var i = 0; i < h.length; i += 2)
    int.parse(h.substring(i, i + 2), radix: 16),
]);

void main() {
  final vector = (jsonDecode(
    File('../../../tests/store_vector.json').readAsStringSync(),
  ) as List).cast<Map<String, dynamic>>();

  for (final v in vector) {
    test('vector ${v['name']}: key, encrypt and decrypt = Python', () {
      final key = makeStoreKey(v['secret'], v['machine_id']);
      expect(key, _hex(v['key']));
      final blob = storeEncrypt(
        v['name'],
        _hex(v['data']),
        key,
        nonce: _hex(v['nonce']),
      );
      expect(blob, _hex(v['blob']));
      expect(storeDecrypt(v['name'], _hex(v['blob']), key), _hex(v['data']));
    });
  }

  test('other name or key does not open', () {
    final v = vector[1];
    final key = makeStoreKey(v['secret'], v['machine_id']);
    expect(
      () => storeDecrypt('other.hex', _hex(v['blob']), key),
      throwsA(isA<StoreError>()),
    );
    expect(
      () => storeDecrypt(v['name'], _hex(v['blob']), makeStoreKey('x', '')),
      throwsA(isA<StoreError>()),
    );
    expect(
      () => storeDecrypt(v['name'], [1, 2, 3], key),
      throwsA(isA<StoreError>()),
    );
  });

  test('store file names: .spf is not part of the name', () {
    expect(
      baseName('/a/V7.1.2_Application_X.hex.spf'),
      'V7.1.2_Application_X.hex',
    );
    expect(suffixOf('/a/V7.1.2_Application_X.hex.spf'), '.hex');
    expect(fileVersion('/a/V7.1.2_Application_X.hex.spf', const {}), '7.1.2');
    expect(isStoreFile('x.hex.SPF'), isTrue);
    expect(
      firmwareFiles(
        [
          'V1.0.0_Bootloader_STM32F407ZGT_4InchLCD.hex.spf',
          'V2.0.0_Bootloader_STM32F407ZGT_4InchLCD.hex.spf',
          'firmware_index.json.spf',
        ],
        const {},
        'Bootloader',
        '4 Inch LCD Version',
        'hex',
      ),
      [
        'V2.0.0_Bootloader_STM32F407ZGT_4InchLCD.hex.spf',
        'V1.0.0_Bootloader_STM32F407ZGT_4InchLCD.hex.spf',
      ],
    );
  });

  test('encrypted folder, read file, plain copies for the CLI', () async {
    final dir = Directory.systemTemp.createTempSync('store');
    addTearDown(() => dir.deleteSync(recursive: true));
    final key = makeStoreKey('t', 'm');
    final s = EncryptedDirectoryStore(dir.path, key: key);
    await s.write('V1.0_Bootloader_X.hex', [1, 2, 3]);
    expect(await s.read('V1.0_Bootloader_X.hex'), [1, 2, 3]);
    expect(await s.read('missing.hex'), isNull);
    File('${dir.path}/other.txt').writeAsStringSync('x');
    expect(await s.names(), ['V1.0_Bootloader_X.hex']); // only .spf files, no .spf
    expect(await EncryptedDirectoryStore('${dir.path}/none').names(), isEmpty);
    final f = '${dir.path}/V1.0_Bootloader_X.hex.spf';
    expect(File(f).existsSync(), isTrue);
    expect(File(f).readAsBytesSync().length, 4 + 12 + 3 + 16);
    expect(readStoreFile(f, key: key), [1, 2, 3]);
    final region = makeRegions(defaultStarts).first;
    final (tmp, jobs) = plainJobs([
      (region, f),
      (region, '/plain.hex'),
    ], key: key);
    expect(jobs[1].$2, '/plain.hex');
    expect(baseName(jobs[0].$2), 'V1.0_Bootloader_X.hex');
    expect(File(jobs[0].$2).readAsBytesSync(), [1, 2, 3]);
    tmp!.deleteSync(recursive: true);
  });
  test('own GCM = pointycastle GCM, all lengths 0-70 and 4097', () {
    final r = Random(7);
    final key = makeStoreKey('dev', 'id');
    for (final len in [...List.generate(71, (i) => i), 4097]) {
      final data = Uint8List.fromList(
        List.generate(len, (_) => r.nextInt(256)),
      );
      final nonce = List.generate(12, (_) => r.nextInt(256));
      final blob = storeEncrypt('f.hex', data, key, nonce: nonce);
      final ref =
          (GCMBlockCipher(AESEngine())..init(
                true,
                AEADParameters(
                  KeyParameter(key),
                  128,
                  Uint8List.fromList(nonce),
                  Uint8List.fromList(ascii.encode('SPF1f.hex')),
                ),
              ))
              .process(data);
      expect(blob.sublist(16), ref, reason: 'length $len');
      expect(storeDecrypt('f.hex', blob, key), data);
    }
  });

  test('changed ciphertext or tag does not open', () {
    final key = makeStoreKey('dev', 'id');
    final blob = storeEncrypt('f.hex', List.filled(100, 5), key);
    for (final i in [20, blob.length - 1]) {
      final bad = Uint8List.fromList(blob)..[i] ^= 1;
      expect(() => storeDecrypt('f.hex', bad, key), throwsA(isA<StoreError>()));
    }
  });

  test('readStoreFile cache: a changed file is decrypted again', () {
    final key = makeStoreKey('dev', 'id');
    final d = Directory.systemTemp.createTempSync('spfc-');
    final f = File('${d.path}/a.hex.spf');
    f.writeAsBytesSync(storeEncrypt('a.hex', [1, 2], key));
    expect(readStoreFile(f.path, key: key), [1, 2]);
    expect(readStoreFile(f.path, key: key), [1, 2]);
    f.writeAsBytesSync(storeEncrypt('a.hex', [3, 4, 5], key));
    expect(readStoreFile(f.path, key: key), [3, 4, 5]);
    d.deleteSync(recursive: true);
  });
}
