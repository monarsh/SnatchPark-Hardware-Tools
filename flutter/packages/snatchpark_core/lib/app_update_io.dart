/// dart:io parts of the app self-update: download the installer from the OTA server (streamed,
/// SHA-256 checked), then install it.
///
/// Desktop (Windows, Linux, macOS): the package is unpacked with the system tools (`tar`,
/// `ditto`), then a small script waits until the program has ended, copies the new files over
/// the program folder (user files such as Config_Files, Backups and the downloads stay),
/// and starts the new version. Android: the app opens the APK with the package installer (see
/// the apps' MainActivity). Not for the web. Import with
/// `package:snatchpark_core/app_update_io.dart`.
library;

import 'dart:async';
import 'dart:ffi' show Abi;
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'src/app_update.dart';
import 'src/flasher/firmware_download.dart' show HttpAnswer;
import 'src/server_session.dart';

/// The server platform name of this computer, or null (iOS, Fuchsia: no installer).
String? updatePlatform() {
  if (Platform.isWindows) return 'windows';
  if (Platform.isLinux) return 'linux';
  if (Platform.isMacOS) return 'macos';
  if (Platform.isAndroid) return 'android';
  return null;
}

/// The macOS Flasher package: `Apple Silicon` (arm64) or `Intel` (x64).
String macVariant() =>
    Abi.current() == Abi.macosArm64 ? 'Apple Silicon' : 'Intel';

/// The program on disk: the .app on macOS (`X.app/Contents/MacOS/X`), else the executable.
String installedProgram(String exe) {
  final sep = Platform.pathSeparator;
  final i = exe.lastIndexOf('.app${sep}Contents${sep}MacOS$sep');
  return i < 0 ? exe : exe.substring(0, i + 4);
}

/// The folder the update writes to: the folder of the program (macOS: of the .app).
String installFolder(String exe) => File(installedProgram(exe)).parent.path;

/// True when the program folder can be written (else the update cannot be installed there).
bool canInstallTo(String folder) {
  try {
    final f = File('$folder${Platform.pathSeparator}.sp_update_test');
    f.writeAsStringSync('x', flush: true);
    f.deleteSync();
    return true;
  } catch (_) {
    return false;
  }
}

/// Download [u] into [dir] with the Bearer token of [session]. Checks the SHA-256 with the
/// check answer and the X-Tool-SHA256 header. A 401 signs the session out.
Future<File> downloadUpdate(
  ServerSession session,
  AppUpdate u,
  Directory dir, {
  void Function(int got, int total)? progress,
  Duration timeout = const Duration(seconds: 60),
}) async {
  final token = session.token;
  if (token == null) throw AppUpdateError('Not signed in. Click Sign In.');
  await dir.create(recursive: true);
  final name = u.fileName.isEmpty
      ? 'update.bin'
      : u.fileName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
  final file = File('${dir.path}${Platform.pathSeparator}$name');
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    final req = await client.getUrl(u.downloadUrl).timeout(timeout);
    req.headers.set('Authorization', 'Bearer $token');
    req.headers.set('User-Agent', session.userAgent);
    final res = await req.close().timeout(timeout);
    if (res.statusCode != 200) {
      final body = await res
          .fold<List<int>>([], (b, d) => b..addAll(d))
          .timeout(timeout);
      final error = errorText(
        HttpAnswer(res.statusCode, {}, Uint8List.fromList(body)),
      );
      if (res.statusCode == 401) session.signedOutBy(error);
      throw AppUpdateError(
        'download failed: HTTP ${res.statusCode}${error.isEmpty ? '' : ' ($error)'}',
        res.statusCode,
      );
    }
    final total = res.contentLength > 0 ? res.contentLength : u.fileSize;
    final sink = file.openWrite();
    final hashOut = _DigestSink();
    final hasher = sha256.startChunkedConversion(hashOut);
    var got = 0;
    try {
      await for (final chunk in res.timeout(timeout)) {
        sink.add(chunk);
        hasher.add(chunk);
        got += chunk.length;
        progress?.call(got, total);
      }
    } finally {
      await sink.close();
    }
    hasher.close();
    final hash = hashOut.value.toString();
    final header = (res.headers.value('x-tool-sha256') ?? '').toLowerCase();
    for (final want in [u.sha256, header]) {
      if (want.isNotEmpty && want != hash) {
        await file.delete();
        throw AppUpdateError('download failed: the SHA-256 does not match');
      }
    }
    return file;
  } on TimeoutException {
    throw AppUpdateError('download failed: the server did not answer in time');
  } on SocketException catch (e) {
    throw AppUpdateError('download failed: ${e.osError?.message ?? e.message}');
  } on HttpException catch (e) {
    throw AppUpdateError('download failed: ${e.message}');
  } finally {
    client.close(force: true);
  }
}

class _DigestSink implements Sink<Digest> {
  late Digest value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}

/// Desktop: unpack [package] and start the script that installs it when this program ends.
/// The caller then ends the program (`exit(0)`). [exe]: `Platform.resolvedExecutable`.
Future<void> installDesktopUpdate(File package, {required String exe}) async {
  final sep = Platform.pathSeparator;
  final work = Directory(
    '${package.parent.path}${sep}unpacked-${DateTime.now().millisecondsSinceEpoch}',
  );
  await work.create(recursive: true);
  final ProcessResult r;
  if (Platform.isMacOS) {
    r = await Process.run('ditto', ['-x', '-k', package.path, work.path]);
  } else if (Platform.isWindows) {
    // Windows 10 and newer have tar (bsdtar), which also reads .zip files.
    r = await Process.run('tar', ['-xf', package.path, '-C', work.path]);
  } else {
    r = await Process.run('tar', ['-xzf', package.path, '-C', work.path]);
  }
  if (r.exitCode != 0) {
    throw AppUpdateError('cannot unpack ${package.path}: ${r.stderr}');
  }
  final source = packageRoot(work);
  final target = installFolder(exe);
  if (Platform.isWindows) {
    final script = File('${package.parent.path}${sep}install-update.cmd');
    await script.writeAsString(
      windowsScript(pid, source.path, target, exe, work.path),
    );
    await Process.start(
      'cmd.exe',
      ['/c', script.path],
      mode: ProcessStartMode.detached,
      runInShell: false,
    );
  } else {
    final script = File('${package.parent.path}${sep}install-update.sh');
    await script.writeAsString(
      Platform.isMacOS
          ? macScript(
              pid,
              source.path,
              target,
              installedProgram(exe),
              work.path,
            )
          : linuxScript(pid, source.path, target, exe, work.path),
    );
    await Process.start('/bin/sh', [
      script.path,
    ], mode: ProcessStartMode.detached);
  }
}

/// The folder with the program files: the one top folder of the package (for example
/// `SnatchPark_Mainboard_Flasher-v1.1.0-rc47-Windows`), or the unpacked folder itself (the
/// macOS Config Generator zip has the .app at the top).
Directory packageRoot(Directory unpacked) {
  final items = unpacked.listSync();
  if (items.length == 1 &&
      items.single is Directory &&
      !items.single.path.endsWith('.app')) {
    return items.single as Directory;
  }
  return unpacked;
}

String _q(String s) => "'${s.replaceAll("'", "'\\''")}'";

/// Windows: wait for the program to end, copy the files (robocopy keeps the user files),
/// start the new version, delete the unpacked files.
String windowsScript(
  int pid,
  String source,
  String target,
  String exe,
  String work,
) =>
    '''
@echo off
:wait
tasklist /FI "PID eq $pid" 2>nul | find "$pid" >nul
if not errorlevel 1 (
  timeout /t 1 /nobreak >nul
  goto wait
)
robocopy "$source" "$target" /E /R:10 /W:1 /NP /NFL /NDL /NJH /NJS >nul
start "" "$exe"
rmdir /s /q "$work"
''';

/// Linux: the same with cp.
String linuxScript(
  int pid,
  String source,
  String target,
  String exe,
  String work,
) =>
    '''
#!/bin/sh
while kill -0 $pid 2>/dev/null; do sleep 1; done
cp -a ${_q(source)}/. ${_q(target)}/
rm -rf ${_q(work)}
nohup ${_q(exe)} >/dev/null 2>&1 &
''';

/// macOS: each .app is replaced as a whole (ditto); other files are copied over. The
/// quarantine flag is removed (the apps are not signed by Apple).
String macScript(
  int pid,
  String source,
  String target,
  String app,
  String work,
) =>
    '''
#!/bin/sh
while kill -0 $pid 2>/dev/null; do sleep 1; done
cd ${_q(source)} || exit 1
for f in * .[!.]*; do
  [ -e "\$f" ] || continue
  case "\$f" in
    *.app) rm -rf ${_q(target)}/"\$f"; ditto "\$f" ${_q(target)}/"\$f" ;;
    *) ditto "\$f" ${_q(target)}/"\$f" ;;
  esac
done
xattr -dr com.apple.quarantine ${_q(target)} 2>/dev/null
cd /
rm -rf ${_q(work)}
open ${_q(app)}
''';
