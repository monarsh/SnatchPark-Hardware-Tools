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
  @override
  Future<void> delete(String name) async => files.remove(name);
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

  group('5 newest versions per kind and board', () {
    Map<String, Object?> fw(
      int id,
      String kind,
      String v, {
      String display = '10 Inch LCD',
      String system = '',
      String format = 'hex',
    }) {
      final body = utf8.encode('$kind $v $display $system $format');
      return {
        'id': id,
        'kind': kind,
        'version': v,
        'format': format,
        'system': system,
        'display_type': display,
        'file_name':
            '$kind-$v-${display[0]}${system.isEmpty ? '' : '-${system[0]}'}.$format',
        'sha256': sha256.convert(body).toString(),
      };
    }

    test(
      'select: per kind, board and system; all formats of a kept version',
      () {
        final items = <Object?>[
          // Newest upload first; 7 application versions for 10 Inch Gated, .hex and .bin.
          for (final v in [
            '7.1.10',
            '7.1.2',
            '7.1.9',
            '6.0',
            '7.0',
            '7.1.1',
            '7.1.0',
          ])
            for (final f in ['hex', 'bin'])
              fw(0, 'application', v, system: 'Gated/ANPR', format: f),
          for (final v in ['1', '2', '3', '4', '5', '6'])
            fw(0, 'bootloader', v, display: '4 Inch LCD'),
          fw(0, 'application', '1.0', system: 'Baylock'),
          'junk',
        ];
        final got = newestFirmwares(items);
        String key(Object? m) => m is Map
            ? '${m['kind']} ${m['version']} ${m['format']} ${m['system']}'
            : '$m';
        final keys = got.map(key).toList();
        for (final v in ['7.1.10', '7.1.9', '7.1.2', '7.1.1', '7.1.0']) {
          expect(keys, contains('application $v hex Gated/ANPR'), reason: v);
          expect(keys, contains('application $v bin Gated/ANPR'), reason: v);
        }
        expect(
          keys.where((k) => k.contains('7.0 ') || k.contains(' 6.0 ')),
          isEmpty,
        );
        expect(keys.where((k) => k.startsWith('bootloader')).toList(), [
          'bootloader 2 hex ',
          'bootloader 3 hex ',
          'bootloader 4 hex ',
          'bootloader 5 hex ',
          'bootloader 6 hex ',
        ]);
        expect(keys, contains('application 1.0 hex Baylock'));
        expect(keys.last, 'junk');
      },
    );

    FakeServer serverOf(List<Map<String, Object?>> list) {
      final s = FakeServer()..json('/firmware/api/flasher/firmwares', list);
      for (final m in list) {
        final body = utf8.encode(
          '${m['kind']} ${m['version']} ${m['display_type']} ${m['system']} ${m['format']}',
        );
        s.file('/firmware/api/flasher/firmwares/${m['id']}/file', body);
      }
      return s;
    }

    test(
      'download: only the newest 5, older files in the store deleted',
      () async {
        final list = [for (var i = 9; i >= 1; i--) fw(i, 'update', '2.$i')];
        final store = MemoryStore();
        // An older download had 2.1 .. 2.9: put 2.2 in the store and the index.
        final old = fw(2, 'update', '2.2');
        store.files[old['file_name'] as String] = Uint8List.fromList([1]);
        store.files[firmwareIndexName] = Uint8List.fromList(
          utf8.encode(
            jsonEncode({
              old['file_name']: {'version': '2.2'},
            }),
          ),
        );
        final log = <String>[];
        final r = await downloadAll(
          serverOf(list),
          store,
          base: base,
          log: log.add,
        );
        expect([r.downloaded, r.same, r.failed], [5, 0, 0]);
        expect(log.first, contains('9 firmware file(s)'));
        expect(log.first, contains('5 file(s)'));
        expect(store.files.containsKey(old['file_name']), isFalse);
        expect(log, contains('DEL   ${old['file_name']} (older version)'));
        final index =
            jsonDecode(utf8.decode(store.files[firmwareIndexName]!)) as Map;
        expect(index.keys.toSet(), {
          for (var i = 5; i <= 9; i++) 'update-2.$i-1.hex',
        });
      },
    );

    test('download: a failure keeps the older files', () async {
      final list = [for (var i = 6; i >= 1; i--) fw(i, 'update', '2.$i')];
      final s = serverOf(list);
      s.routes.remove('/firmware/api/flasher/firmwares/6/file');
      final store = MemoryStore();
      store.files['update-2.1-1.hex'] = Uint8List.fromList([1]);
      store.files[firmwareIndexName] = Uint8List.fromList(
        utf8.encode(
          jsonEncode({
            'update-2.1-1.hex': {'version': '2.1'},
          }),
        ),
      );
      final log = <String>[];
      final r = await downloadAll(s, store, base: base, log: log.add);
      expect(r.failed, 1);
      expect(store.files.containsKey('update-2.1-1.hex'), isTrue);
      expect(
        log,
        contains(
          'Older files are not deleted: a download failed or was stopped.',
        ),
      );
    });
  });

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
    final r = await downloadAll(s, store, base: base, log: log.add);
    expect([r.downloaded, r.same, r.failed], [1, 0, 4]);
    expect(store.files['app-7.1.2.hex'], app);
    expect(store.files.containsKey('boot_1.hex'), isFalse); // CRC16 wrong
    expect(log, contains('FAIL  boot_1.hex: CRC16 does not match'));
    expect(
      log,
      contains('FAIL  bad.hex: SHA-256 does not match the file list'),
    );
    expect(log.where((l) => l.startsWith('SKIP')).length, 2);
    expect(
      s.keys.every((k) => k.isEmpty),
      isTrue,
    ); // the session adds the token
    final index =
        jsonDecode(utf8.decode(store.files[firmwareIndexName]!)) as Map;
    expect(index.keys, ['app-7.1.2.hex']);
    expect(
      (index['app-7.1.2.hex'] as Map).keys.toList(),
      [...indexKeys]..sort(),
    );
    expect((index['app-7.1.2.hex'] as Map)['version'], '7.1.2');

    final r2 = await downloadAll(s, store, base: base, log: log.add);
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
      downloadAll(s, store, base: base, log: (_) {}),
      throwsA(
        isA<DownloadError>()
            .having((e) => e.status, 'status', 401)
            .having(
              (e) => e.message,
              'message',
              'HTTP 401: $signedOutText (bad key)',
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
      listFirmwares(s, base: base),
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
      listFirmwares(s, base: base),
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
      listFirmwares(s, base: base),
      throwsA(
        isA<DownloadError>().having(
          (e) => e.message,
          'm',
          'HTTP 429: too many requests. Wait 15 minutes',
        ),
      ),
    );
  });

  test('list filters', () async {
    final s = FakeServer()..json('/firmware/api/flasher/firmwares', []);
    await listFirmwares(
      s,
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
        ..json('/firmware/api/flasher/configs/baylock', [
          {'mb_id': '11'},
        ])
        ..file('/firmware/api/flasher/configs/baylock/11/hex', hex)
        ..json('/firmware/api/flasher/configs/gated', [
          {'mb_id': 2016},
          {'pole_id': '2017'},
          {'mb_id': '../x'},
          {'mb_id': null},
          'junk',
        ])
        ..file('/firmware/api/flasher/configs/gated/2016/hex', hex, {
          'x-config-crc16': crcHex(hex),
        })
        ..file('/firmware/api/flasher/configs/gated/2017/hex', hex, {
          'x-config-crc16': '0x0001',
        });
      final store = MemoryStore();
      final log = <String>[];
      final r = await downloadConfigs(s, store, base: base, log: log.add);
      expect([r.downloaded, r.same, r.failed], [2, 0, 4]);
      expect(store.files.keys.toSet(), {
        'InternalConfig-2016.hex',
        'InternalConfig-11.hex',
      });
      expect(log, contains('Server has 1 baylock internal config(s).'));
      expect(s.asked.where((p) => p.endsWith('/txt')), isEmpty);
      expect(
        log,
        contains('FAIL  InternalConfig-2017.hex: CRC16 does not match'),
      );
      final r2 = await downloadConfigs(s, store, base: base, log: log.add);
      expect([r2.downloaded, r2.same], [0, 2]);
      // One folder for each type (the Flasher filters the list by system).
      final byType = {'gated': MemoryStore(), 'baylock': MemoryStore()};
      await downloadConfigs(
        s,
        store,
        base: base,
        log: log.add,
        folderFor: (t) => byType[t]!,
      );
      expect(byType['gated']!.files.keys, ['InternalConfig-2016.hex']);
      expect(byType['baylock']!.files.keys, ['InternalConfig-11.hex']);
      // Configs no longer on the server are deleted (user 2026-12-21). 2017 is on the
      // server (its download failed): it stays. Other files stay.
      byType['gated']!.files
        ..['InternalConfig-2099.hex'] = Uint8List(1)
        ..['InternalConfig-2017.hex'] = Uint8List(1)
        ..['notes.txt'] = Uint8List(1);
      byType['baylock']!.files['InternalConfig-12.hex'] = Uint8List(1);
      final r3 = await downloadConfigs(
        s,
        store,
        base: base,
        log: log.add,
        folderFor: (t) => byType[t]!,
        existing: (t) async => byType[t]!.files.keys.toList(),
      );
      expect(r3.deleted, 2);
      expect(byType['gated']!.files.keys.toSet(), {
        'InternalConfig-2016.hex',
        'InternalConfig-2017.hex',
        'notes.txt',
      });
      expect(byType['baylock']!.files.keys, ['InternalConfig-11.hex']);
      expect(
        log,
        contains('DELETE InternalConfig-2099.hex (gated: not on the server)'),
      );
      // Stopped: nothing is deleted.
      byType['gated']!.files['InternalConfig-2099.hex'] = Uint8List(1);
      final r4 = await downloadConfigs(
        s,
        store,
        base: base,
        log: log.add,
        folderFor: (t) => byType[t]!,
        existing: (t) async => byType[t]!.files.keys.toList(),
        shouldStop: () => true,
      );
      expect(r4.deleted, 0);
      expect(byType['gated']!.files, contains('InternalConfig-2099.hex'));
      expect(configTypeOf('Baylock'), 'baylock');
      expect(configTypeOf('Gated/ANPR'), 'gated');
    },
  );

  test('IoHttpTransport + ServerSession: sign in, configs, sign out', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final seen = <String>[];
    server.listen((req) async {
      final body = await utf8.decoder.bind(req).join();
      seen.add(
        '${req.method} ${req.uri.path} ${req.headers.value('authorization') ?? ''}'
        '${req.headers.value('x-sp-request') == '1' ? ' X-SP' : ''} $body',
      );
      final res = req.response;
      if (req.uri.path.endsWith('/login')) {
        res.headers.add(
          'Set-Cookie',
          'sp_session=T1; Path=/; Expires=Thu, 17 Dec 2026 10:00:00 GMT; HttpOnly',
        );
        res.write('{"user": {}}');
      } else if (req.uri.path.endsWith('/hex')) {
        res.add(utf8.encode(':00000001FF\n'));
      } else if (req.uri.path.contains('/configs/')) {
        res.write(
          req.uri.path.endsWith('baylock') ? '[{"mb_id": "11"}]' : '[]',
        );
      }
      await res.close();
    });
    try {
      final base = 'http://127.0.0.1:${server.port}';
      final session = ServerSession(
        IoHttpTransport(),
        root: base,
        user: 'u',
        password: 'p',
      );
      await session.signIn();
      final store = MemoryStore();
      final r = await downloadConfigs(session, store, base: base, log: (_) {});
      await session.signOut();
      expect([r.downloaded, r.failed], [1, 0]);
      expect(store.files.keys, ['InternalConfig-11.hex']);
      expect(seen, [
        'POST /api/auth/login  X-SP {"email":"u","password":"p"}',
        'GET /api/flasher/configs/gated Bearer T1 ',
        'GET /api/flasher/configs/baylock Bearer T1 ',
        'GET /api/flasher/configs/baylock/11/hex Bearer T1 ',
        'POST /api/auth/logout Bearer T1 ',
      ]);
    } finally {
      await server.close(force: true);
    }
  });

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
