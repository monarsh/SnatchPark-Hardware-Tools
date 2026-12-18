/// App self-update (user 2026-12-18: "config generator and flasher have self update everytime
/// both run. get new update from OTA Tool page"). OTA server v2.0.0-rc.20, FLASHER_API.md and
/// CONFIGS_API.md section 6:
///
/// ```text
///   GET <root>/api/flasher/update?platform=<p>&variant=<v>&current=<version>
///   GET <root>/api/configs-api/update?platform=<p>&current=<version>
///   -> {"update_available": true, "latest": {"id", "version", "file_name", "file_size",
///       "sha256", "download_url"}}
/// ```
///
/// The download (`download_url`, X-Tool-SHA256) is in `app_update_io.dart` (dart:io).
library;

import 'dart:convert';

import 'server_session.dart';

/// The server app of a program: `flasher` or `configs` (the same as the sign-in app).
const updateApps = {'flasher': '/api/flasher', 'configs': '/api/configs-api'};

class AppUpdateError implements Exception {
  AppUpdateError(this.message, [this.status = 0]);
  final String message;
  final int status;
  @override
  String toString() => message;
}

/// One installer on the server.
class AppUpdate {
  AppUpdate({
    required this.id,
    required this.version,
    required this.fileName,
    required this.fileSize,
    required this.sha256,
    required this.downloadUrl,
  });

  final int id;
  final String version;
  final String fileName;
  final int fileSize;
  final String sha256;

  /// Full URL of the file (the server gives a path on the same host).
  final Uri downloadUrl;

  static AppUpdate fromJson(Map<String, Object?> j, String root) => AppUpdate(
    id: (j['id'] as num?)?.toInt() ?? 0,
    version: '${j['version'] ?? ''}',
    fileName: '${j['file_name'] ?? ''}',
    fileSize: (j['file_size'] as num?)?.toInt() ?? 0,
    sha256: '${j['sha256'] ?? ''}'.toLowerCase(),
    downloadUrl: Uri.parse('$root/').resolve('${j['download_url'] ?? ''}'),
  );
}

/// The newest installer for this platform, or null when there is no newer one.
///
/// [current]: the version that runs now (`1.1.0-rc47`). [variant]: macOS Flasher only
/// (`Apple Silicon` or `Intel`).
Future<AppUpdate?> checkAppUpdate(
  ApiTransport session, {
  required String root,
  required String app,
  required String platform,
  required String current,
  String variant = '',
}) async {
  final path = updateApps[app];
  if (path == null) throw ArgumentError('app must be flasher or configs');
  final base = serverRoot(root);
  final url = Uri.parse('$base$path/update').replace(
    queryParameters: {
      'platform': platform,
      if (variant.isNotEmpty) 'variant': variant,
      if (current.isNotEmpty) 'current': current,
    },
  );
  final a = await session.send('GET', url, {'Accept': 'application/json'});
  if (a.status != 200) {
    final error = errorText(a);
    throw AppUpdateError(
      'update check failed: HTTP ${a.status}'
      '${error.isEmpty ? '' : ' ($error)'}',
      a.status,
    );
  }
  final Object? j;
  try {
    j = jsonDecode(utf8.decode(a.body, allowMalformed: true));
  } on FormatException {
    throw AppUpdateError('update check failed: the answer is not JSON');
  }
  if (j is! Map) throw AppUpdateError('update check failed: bad answer');
  final latest = j['latest'];
  if (j['update_available'] != true || latest is! Map) return null;
  return AppUpdate.fromJson(latest.cast<String, Object?>(), base);
}
