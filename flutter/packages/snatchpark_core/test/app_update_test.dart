// App self-update (OTA server v2.0.0-rc.20, FLASHER_API.md / CONFIGS_API.md section 6).
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:snatchpark_core/app_update_io.dart';
import 'package:snatchpark_core/flasher_io.dart';
import 'package:snatchpark_core/snatchpark_core.dart';
import 'package:test/test.dart';

class FakeUpdateApi implements ApiTransport {
  FakeUpdateApi(this.answer);
  final HttpAnswer answer;
  final urls = <Uri>[];
  @override
  Future<HttpAnswer> send(
    String method,
    Uri url,
    Map<String, String> headers, [
    List<int>? body,
  ]) async {
    urls.add(url);
    return answer;
  }
}

void main() {
  final latest = {
    'id': 31,
    'version': '1.1.0',
    'file_name': 'SnatchPark_Mainboard_Flasher-v1.1.0-Windows.zip',
    'file_size': 5,
    'sha256': 'AB',
    'download_url': '/mbfirmware/api/flasher/update/31/file',
  };

  test('check: query, newer installer, full download URL', () async {
    final api = FakeUpdateApi(
      jsonAnswer(200, {'update_available': true, 'latest': latest}),
    );
    final u = await checkAppUpdate(
      api,
      root: defaultFirmwareUrl,
      app: 'flasher',
      platform: 'macos',
      variant: 'Apple Silicon',
      current: '1.1.0-rc47',
    );
    expect(
      api.urls.single.toString(),
      '$defaultFirmwareUrl/api/flasher/update?platform=macos&variant=Apple+Silicon&current=1.1.0-rc47',
    );
    expect(u!.version, '1.1.0');
    expect(u.sha256, 'ab');
    expect(
      u.downloadUrl.toString(),
      'https://fware.snatchpark.com/mbfirmware/api/flasher/update/31/file',
    );
  });

  test('check: no update, Config Generator path, errors', () async {
    final none = FakeUpdateApi(
      jsonAnswer(200, {'update_available': false, 'latest': latest}),
    );
    expect(
      await checkAppUpdate(
        none,
        root: 'http://x',
        app: 'configs',
        platform: 'android',
        current: '1.1.0',
      ),
      isNull,
    );
    expect(none.urls.single.path, '/api/configs-api/update');
    final bad = FakeUpdateApi(jsonAnswer(400, {'error': 'platform must be'}));
    expect(
      () => checkAppUpdate(
        bad,
        root: 'http://x',
        app: 'configs',
        platform: 'ios',
        current: '1.1.0',
      ),
      throwsA(
        isA<AppUpdateError>().having(
          (e) => e.message,
          'message',
          contains('HTTP 400 (platform must be)'),
        ),
      ),
    );
  });

  test('download: streamed to disk, SHA-256 checked, 401 signs out', () async {
    final body = utf8.encode('hello');
    final good = sha256.convert(body).toString();
    var mode = 'ok';
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final res = req.response;
      if (req.uri.path.endsWith('/login')) {
        res.headers.add('Set-Cookie', 'sp_session=T1; Path=/');
        res.write('{"user": {}}');
      } else if (mode == '401') {
        res.statusCode = 401;
        res.write('{"error": "Signed in elsewhere"}');
      } else {
        expect(req.headers.value('authorization'), 'Bearer T1');
        res.headers.set('X-Tool-SHA256', mode == 'bad' ? 'ff' : good);
        res.add(body);
      }
      await res.close();
    });
    final dir = Directory.systemTemp.createTempSync('upd-');
    addTearDown(() {
      server.close(force: true);
      dir.deleteSync(recursive: true);
    });
    final base = 'http://127.0.0.1:${server.port}';
    final session = ServerSession(
      IoHttpTransport(),
      root: base,
      user: 'u',
      password: 'p',
    );
    await session.signIn();
    final u = AppUpdate.fromJson({
      ...latest,
      'sha256': good,
      'download_url': '/api/flasher/update/31/file',
    }, base);
    final seen = <int>[];
    final f = await downloadUpdate(
      session,
      u,
      dir,
      progress: (got, _) => seen.add(got),
    );
    expect(f.readAsStringSync(), 'hello');
    expect(seen.last, 5);

    mode = 'bad';
    await expectLater(
      downloadUpdate(session, u, dir),
      throwsA(isA<AppUpdateError>()),
    );
    expect(f.existsSync(), isFalse);

    String? reason;
    session.onSignedOut = (r) => reason = r;
    mode = '401';
    await expectLater(
      downloadUpdate(session, u, dir),
      throwsA(isA<AppUpdateError>().having((e) => e.status, 'status', 401)),
    );
    expect(session.signedIn, isFalse);
    expect(reason, signedInElsewhereText);
  });

  test('package root and install scripts', () {
    final dir = Directory.systemTemp.createTempSync('upd-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final top = Directory(
      '${dir.path}/SnatchPark_Mainboard_Flasher-v1.1.0-Linux',
    )..createSync();
    expect(packageRoot(dir).path, top.path);
    final app = Directory('${dir.path}/app2')..createSync();
    Directory('${app.path}/X.app').createSync();
    expect(packageRoot(app).path, app.path); // the .app is at the top
    expect(
      installedProgram('/A/X.app/Contents/MacOS/X'),
      Platform.isWindows ? '/A/X.app/Contents/MacOS/X' : '/A/X.app',
    );
    expect(
      renamedFolder(
        'SnatchPark_Mainboard_Flasher-v1.1.0-rc48-Windows',
        '1.1.0-rc49',
      ),
      'SnatchPark_Mainboard_Flasher-v1.1.0-rc49-Windows',
    );
    expect(
      renamedFolder(
        'SnatchPark_Mainboard_Config_Generator-v1.1.0-rc48-Linux',
        'v1.1.0',
      ),
      'SnatchPark_Mainboard_Config_Generator-v1.1.0-Linux',
    );
    expect(
      renamedFolder(
        'SnatchPark_Mainboard_Flasher-v1.1.0-rc48-macOS-Intel',
        '1.1.0-rc50',
      ),
      'SnatchPark_Mainboard_Flasher-v1.1.0-rc50-macOS-Intel',
    );
    expect(renamedFolder('Applications', '1.1.0-rc49'), ''); // other name: kept
    expect(
      renamedFolder(
        'SnatchPark_Mainboard_Flasher-v1.1.0-rc49-Linux',
        '1.1.0-rc49',
      ),
      '',
    );
    expect(
      renamedFolder('SnatchPark_Mainboard_Flasher-v1.1.0-rc48-Linux', ''),
      '',
    );
    expect(movedPath('/a/F-v1/fl', '/a/F-v1', 'F-v2'), '/a/F-v2/fl');
    final win = windowsScript(
      42,
      r'C:\t\new',
      r'C:\P\SnatchPark_Mainboard_Flasher-v1.1.0-rc48-Windows',
      r'C:\P\SnatchPark_Mainboard_Flasher-v1.1.0-rc48-Windows\fl.exe',
      r'C:\t',
      newName: 'SnatchPark_Mainboard_Flasher-v1.1.0-rc49-Windows',
    );
    expect(
      win,
      contains(
        r'ren "C:\P\SnatchPark_Mainboard_Flasher-v1.1.0-rc48-Windows" "SnatchPark_Mainboard_Flasher-v1.1.0-rc49-Windows"',
      ),
    );
    expect(
      win,
      contains(
        r'set "RUN=C:\P\SnatchPark_Mainboard_Flasher-v1.1.0-rc49-Windows\fl.exe"',
      ),
    );
    final sh = linuxScript(42, '/tmp/new', '/opt/fl', '/opt/fl/fl', '/tmp/w');
    expect(sh, contains('kill -0 42'));
    expect(sh, contains("cp -a '/tmp/new'/. '/opt/fl'/"));
    final cmd = windowsScript(
      42,
      r'C:\t\new',
      r'C:\fl',
      r'C:\fl\fl.exe',
      r'C:\t',
    );
    expect(cmd, contains(r'robocopy "C:\t\new" "C:\fl" /E'));
    expect(cmd, contains(r'set "RUN=C:\fl\fl.exe"'));
    expect(cmd, contains(r'start "" "%RUN%"'));
    expect(cmd, isNot(contains('ren ')));
    final mac = macScript(42, '/t/new', '/Apps', '/Apps/X.app', '/t');
    expect(mac, contains('xattr -dr com.apple.quarantine'));
    expect(mac, contains("RUN='/Apps/X.app'"));
    expect(mac, contains('open "\$RUN"'));
  });

  test(
    'Linux script: copies, renames the folder, starts the new version',
    () async {
      if (!Platform.isLinux) return;
      final root = Directory.systemTemp.createTempSync('upd-');
      addTearDown(() => root.deleteSync(recursive: true));
      final old = Directory(
        '${root.path}/SnatchPark_Mainboard_Flasher-v1.1.0-rc48-Linux',
      )..createSync();
      File('${old.path}/Backups.txt').writeAsStringSync('user file');
      final src = Directory('${root.path}/new')..createSync();
      final marker = '${root.path}/started';
      File('${src.path}/fl')
        ..writeAsStringSync('#!/bin/sh\necho "\$0" > "$marker"\n')
        ..setLastModifiedSync(DateTime.now());
      await Process.run('chmod', ['+x', '${src.path}/fl']);
      final done = await Process.start('true', []);
      await done.exitCode; // a pid that has ended
      final script = File('${root.path}/install.sh')
        ..writeAsStringSync(
          linuxScript(
            done.pid,
            src.path,
            old.path,
            '${old.path}/fl',
            '${root.path}/work',
            newName: renamedFolder(baseNameOf(old.path), '1.1.0-rc49'),
          ),
        );
      final r = await Process.run('/bin/sh', [script.path]);
      expect(r.exitCode, 0, reason: '${r.stderr}');
      final renamed =
          '${root.path}/SnatchPark_Mainboard_Flasher-v1.1.0-rc49-Linux';
      expect(Directory(old.path).existsSync(), isFalse);
      expect(File('$renamed/Backups.txt').readAsStringSync(), 'user file');
      for (var i = 0; i < 50 && !File(marker).existsSync(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      expect(File(marker).readAsStringSync().trim(), '$renamed/fl');
    },
  );
}
