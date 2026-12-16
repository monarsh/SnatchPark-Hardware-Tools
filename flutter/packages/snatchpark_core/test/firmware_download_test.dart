// Download rules: same as the Python firmware_download.py (fake server, folder in memory).
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:snatchpark_core/flasher_io.dart';
import 'package:snatchpark_core/snatchpark_core.dart';
import 'package:test/test.dart';

class FakeServer implements HttpTransport {
  final routes = <String, HttpAnswer>{};
  final asked = <String>[];
  final keys = <String>[];

  void json(String path, Object body, [int status = 200]) => routes[path] =
      HttpAnswer(status, {}, Uint8List.fromList(utf8.encode(jsonEncode(body))));

  void file(
    String path,
    List<int> body, [
    Map<String, String> headers = const {},
  ]) => routes[path] = HttpAnswer(200, headers, Uint8List.fromList(body));

  @override
  Future<HttpAnswer> get(Uri url, Map<String, String> headers) async {
    asked.add(url.path + (url.hasQuery ? '?${url.query}' : ''));
    keys.add(headers['Authorization'] ?? '');
    return routes[url.path] ??
        HttpAnswer(
          404,
          {},
          Uint8List.fromList(utf8.encode('{"error": "not found"}')),
        );
  }
}

class MemoryStore implements FileStore {
  final files = <String, Uint8List>{};
  @override
  Future<Uint8List?> read(String name) async => files[name];
  @override
  Future<void> write(String name, List<int> bytes) async =>
      files[name] = Uint8List.fromList(bytes);
}

const base = 'https://example.test/firmware/';
String crcHex(List<int> b) =>
    '0x${crc16Modbus(b).toRadixString(16).toUpperCase().padLeft(4, '0')}';

void main() {
  test(
    'server base: FLASHER_API.md path /mbfirmware, old default path changed',
    () {
      expect(defaultFirmwareUrl, 'https://fware.snatchpark.com/mbfirmware');
      expect(serverBase(''), defaultFirmwareUrl);
      expect(
        serverBase('https://fware.snatchpark.com/firmware/'),
        defaultFirmwareUrl,
      );
      expect(serverBase('http://127.0.0.1:8080/'), 'http://127.0.0.1:8080');
      expect(httpMessages[502], contains('S3'));
    },
  );

  final app = utf8.encode('application bytes');
  final boot = utf8.encode('bootloader bytes');

  FakeServer server() {
    final s = FakeServer();
    s.json('/firmware/api/flasher/firmwares', [
      {
        'id': 2,
        'kind': 'application',
        'version': '7.1.2',
        'file_name': 'app-7.1.2.hex',
        'sha256': sha256.convert(app).toString(),
        'crc16': crcHex(app),
        'display_type': '4 Inch LCD',
        'release_notes': 'not kept',
      },
      {
        'id': 1,
        'kind': 'bootloader',
        'version': '3.0',
        'file_name': '../boot:1.hex',
      },
      {'id': 3, 'kind': 'update', 'file_name': 'bad.hex', 'sha256': 'ff' * 32},
      {'id': null, 'file_name': 'noid.hex'},
      {'id': 4, 'file_name': null},
    ]);
    s.file('/firmware/api/flasher/firmwares/2/file', app, {
      'x-firmware-sha256': sha256.convert(app).toString(),
    });
    s.file('/firmware/api/flasher/firmwares/1/file', boot, {
      'x-firmware-crc16': '0x0000',
    });
    s.file('/firmware/api/flasher/firmwares/3/file', boot);
    return s;
  }

  test('safe_name', () {
    expect(safeName('a/b/c.hex'), 'c.hex');
    expect(safeName(r'a\b.hex'), 'b.hex');
    expect(safeName(' .x<y>.hex. '), 'x_y_.hex');
    expect(safeName('..'), '');
    expect(safeName(''), '');
  });

  test('download_all: OK, checks, SKIP, then SAME', () async {
    final s = server();
    final store = MemoryStore();
    final log = <String>[];
    final r = await downloadAll(s, 'spf_k', store, base: base, log: log.add);
    expect([r.downloaded, r.same, r.failed], [1, 0, 4]);
    expect(store.files['app-7.1.2.hex'], app);
    expect(store.files.containsKey('boot_1.hex'), isFalse); // CRC16 wrong
    expect(log, contains('FAIL  boot_1.hex: CRC16 does not match'));
    expect(
      log,
      contains('FAIL  bad.hex: SHA-256 does not match the file list'),
    );
    expect(log.where((l) => l.startsWith('SKIP')).length, 2);
    expect(s.keys.every((k) => k == 'Bearer spf_k'), isTrue);
    final index =
        jsonDecode(utf8.decode(store.files[firmwareIndexName]!)) as Map;
    expect(index.keys, ['app-7.1.2.hex']);
    expect(
      (index['app-7.1.2.hex'] as Map).keys.toList(),
      [...indexKeys]..sort(),
    );
    expect((index['app-7.1.2.hex'] as Map)['version'], '7.1.2');

    final r2 = await downloadAll(s, 'spf_k', store, base: base, log: log.add);
    expect([r2.downloaded, r2.same], [0, 1]);
    expect(log, contains('SAME  app-7.1.2.hex (v7.1.2)'));
  });

  test('download_all: 401 stops and does not save the index', () async {
    final s = FakeServer()
      ..json('/firmware/api/flasher/firmwares', [
        {'id': 1, 'file_name': 'a.hex'},
      ])
      ..json('/firmware/api/flasher/firmwares/1/file', {
        'error': 'bad key',
      }, 401);
    final store = MemoryStore();
    await expectLater(
      downloadAll(s, 'k', store, base: base, log: (_) {}),
      throwsA(
        isA<DownloadError>()
            .having((e) => e.status, 'status', 401)
            .having(
              (e) => e.message,
              'message',
              'HTTP 401: API key is wrong or deleted (bad key)',
            ),
      ),
    );
    expect(store.files, isEmpty);
  });

  test('list errors', () async {
    final s = FakeServer()
      ..routes['/firmware/api/flasher/firmwares'] = HttpAnswer(
        200,
        {},
        Uint8List.fromList(utf8.encode('nope')),
      );
    await expectLater(
      listFirmwares(s, 'k', base: base),
      throwsA(
        isA<DownloadError>().having(
          (e) => e.message,
          'm',
          'the server answer is not JSON',
        ),
      ),
    );
    s.json('/firmware/api/flasher/firmwares', {'a': 1});
    await expectLater(
      listFirmwares(s, 'k', base: base),
      throwsA(
        isA<DownloadError>().having(
          (e) => e.message,
          'm',
          'the server answer is not a list',
        ),
      ),
    );
    s.json('/firmware/api/flasher/firmwares', [], 429);
    await expectLater(
      listFirmwares(s, 'k', base: base),
      throwsA(
        isA<DownloadError>().having(
          (e) => e.message,
          'm',
          'HTTP 429: too many wrong keys from this address. Wait 15 minutes',
        ),
      ),
    );
  });

  test('list filters', () async {
    final s = FakeServer()..json('/firmware/api/flasher/firmwares', []);
    await listFirmwares(
      s,
      'k',
      base: base,
      filters: {
        'kind': 'bootloader',
        'format': '',
        'display_type': '4 Inch LCD',
      },
    );
    expect(
      s.asked.last,
      '/firmware/api/flasher/firmwares?kind=bootloader&display_type=4+Inch+LCD',
    );
  });

  test(
    'download_configs: mb_id (old server: pole_id), HEX only, CRC, SAME, SKIP',
    () async {
      final hex = utf8.encode(':020000040800F2\n:00000001FF\n');
      final s = FakeServer()
        ..json('/firmware/api/flasher/configs', [
          {'mb_id': 2016},
          {'pole_id': '2017'},
          {'mb_id': '../x'},
          {'mb_id': null},
          'junk',
        ])
        ..file('/firmware/api/flasher/configs/2016/hex', hex, {
          'x-config-crc16': crcHex(hex),
        })
        ..file('/firmware/api/flasher/configs/2017/hex', hex, {
          'x-config-crc16': '0x0001',
        });
      final store = MemoryStore();
      final log = <String>[];
      final r = await downloadConfigs(s, 'k', store, base: base, log: log.add);
      expect([r.downloaded, r.same, r.failed], [1, 0, 4]);
      expect(store.files.keys, ['InternalConfig-2016.hex']);
      expect(s.asked.where((p) => p.endsWith('/txt')), isEmpty);
      expect(
        log,
        contains('FAIL  InternalConfig-2017.hex: CRC16 does not match'),
      );
      final r2 = await downloadConfigs(s, 'k', store, base: base, log: log.add);
      expect([r2.downloaded, r2.same], [0, 1]);
    },
  );

  test('DirectoryStore writes and reads', () async {
    final tmp = await Directory.systemTemp.createTemp('fw');
    try {
      final store = DirectoryStore('${tmp.path}/FirmwareFiles');
      expect(await store.read('a.hex'), isNull);
      await store.write('a.hex', [1, 2, 3]);
      await store.write('a.hex', [4]);
      expect(await store.read('a.hex'), [4]);
      expect(
        File('${tmp.path}/FirmwareFiles/a.hex.part').existsSync(),
        isFalse,
      );
    } finally {
      await tmp.delete(recursive: true);
    }
  });
}
