/// Download firmware files and internal config HEX files from the SnatchPark OTA server.
/// Same rules as the Python `firmware_download.py`.
///
/// API (see monarsh/Mainboard-OTA-Firmware docs/FLASHER_API.md):
///   GET `<base>/api/flasher/firmwares`            list of all files, newest first
///   GET `<base>/api/flasher/firmwares/<id>/file`  one file (X-Firmware-SHA256 header)
///   GET `<base>/api/flasher/configs/<type>`              mainboard configs (`mb_id`), type
///                                                        `gated` or `baylock`
///   GET `<base>/api/flasher/configs/<type>/<mb_id>/hex`  `InternalConfig-<mb_id>.hex`
/// Sign-in: the transport is a [ServerSession] (user account, Bearer session token).
///
/// Pure Dart: the app gives the HTTP transport and the folder (see [HttpTransport], [FileStore]).
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../crc16.dart';
import '../server_session.dart';
import 'firmware_file.dart';

/// FLASHER_API.md: production base is /mbfirmware. The old path /firmware answers 308 to it.
const defaultFirmwareUrl = 'https://fware.snatchpark.com/mbfirmware';
const oldFirmwareUrl = 'https://fware.snatchpark.com/firmware';

/// The base URL to use: empty gives the default, the old default path is changed to /mbfirmware.
String serverBase(String url) {
  final u = url.trim().replaceFirst(RegExp(r'/+$'), '');
  if (u.isEmpty || u == oldFirmwareUrl) return defaultFirmwareUrl;
  return u;
}

const downloadUserAgent = 'SnatchPark-Mainboard-Flasher';

/// Server data kept in firmware_index.json for each file.
const indexKeys = [
  'id', 'kind', 'version', 'format', 'file_size', 'crc16', 'sha256', //
  'system', 'display_type', 'ota', 'uploaded_at',
];

const httpMessages = <int, String>{
  400: 'bad filter',
  401: signedOutText,
  403:
      'the user must set a new password first (sign in once on the OTA portal)',
  404: 'no firmware with this id, or its file is missing on the server',
  429: 'too many requests. Wait 15 minutes',
  500: 'the file on the server does not match its checksum',
  502: 'the server could not read the file from S3. Try again',
};

class DownloadError implements Exception {
  DownloadError(this.message, [this.status]);
  final String message;
  final int? status;
  @override
  String toString() => message;
}

/// One HTTP answer. Header names are lower case.
class HttpAnswer {
  HttpAnswer(this.status, this.headers, this.body);
  final int status;
  final Map<String, String> headers;
  final Uint8List body;
}

/// HTTP GET. Throw [DownloadError] if the server cannot be reached or does not answer in time
/// (Python: "cannot connect to `<host>:` `<reason>",` "the server did not answer in time").
abstract class HttpTransport {
  Future<HttpAnswer> get(Uri url, Map<String, String> headers);
}

/// A folder. [write] must replace the file in one step (write a temporary file, then rename).
abstract class FileStore {
  Future<Uint8List?> read(String name);
  Future<void> write(String name, List<int> bytes);

  /// Delete the file (no error if it is not there).
  Future<void> delete(String name);
}

typedef Log = void Function(String line);
typedef Progress = void Function(int done, int total);

class DownloadCount {
  const DownloadCount(
    this.downloaded,
    this.same,
    this.failed, {
    this.deleted = 0,
  });
  final int downloaded;
  final int same;
  final int failed;

  /// Local files deleted because the server no longer has them (internal configs).
  final int deleted;
}

String _strip(String base) => base.replaceFirst(RegExp(r'/+$'), '');

Future<HttpAnswer> _get(HttpTransport http, String url) async {
  final a = await http.get(Uri.parse(url), {
    'User-Agent': downloadUserAgent,
    'Accept': 'application/json, application/octet-stream',
  });
  if (a.status >= 400) {
    var detail = '';
    try {
      final j = jsonDecode(utf8.decode(a.body, allowMalformed: true));
      if (j is Map && j['error'] != null) detail = '${j['error']}';
    } catch (_) {}
    final msg = isSignedInElsewhere(a.status, detail)
        ? signedInElsewhereText
        : httpMessages[a.status] ?? 'server error';
    if (msg == signedInElsewhereText) detail = '';
    throw DownloadError(
      'HTTP ${a.status}: $msg${detail.isNotEmpty ? ' ($detail)' : ''}',
      a.status,
    );
  }
  return a;
}

List<Object?> _list(Uint8List body) {
  final Object? items;
  try {
    items = jsonDecode(utf8.decode(body, allowMalformed: true));
  } on FormatException {
    throw DownloadError('the server answer is not JSON');
  }
  if (items is! List) throw DownloadError('the server answer is not a list');
  return items;
}

/// File name only (no folder), with no characters that Windows refuses.
String safeName(Object? name) {
  final n = baseName('$name').replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), '_');
  return n
      .replaceFirst(RegExp(r'^[ .]+'), '')
      .replaceFirst(RegExp(r'[ .]+$'), '');
}

/// Python `int(str(x), 16)` for a CRC header ("0x1A2B" or "1A2B").
int _hexInt(Object v) {
  final t = '$v'.trim();
  return int.parse(t.replaceFirst(RegExp('^0[xX]'), ''), radix: 16);
}

/// Firmware list. [filters]: kind, format, version, system, display_type (empty = not sent).
Future<List<Object?>> listFirmwares(
  HttpTransport http, {
  String base = defaultFirmwareUrl,
  Map<String, String> filters = const {},
}) async {
  final q = {
    for (final e in filters.entries)
      if (e.value.isNotEmpty) e.key: e.value,
  };
  final query = q.isEmpty ? '' : '?${Uri(queryParameters: q).query}';
  return _list(
    (await _get(http, '${_strip(base)}/api/flasher/firmwares$query')).body,
  );
}

Future<List<Object?>> listConfigs(
  HttpTransport http, {
  String base = defaultFirmwareUrl,
  String type = 'gated',
}) async =>
    _list((await _get(http, '${_strip(base)}/api/flasher/configs/$type')).body);

/// Config types on the server (FLASHER_API.md section 5).
const configTypes = ['gated', 'baylock'];

String _sortedJson(Map<String, Object?> index) {
  Object? sort(Object? v) => v is Map
      ? {
          for (final k in (v.keys.map((k) => '$k').toList()..sort()))
            k: sort(v[k]),
        }
      : v;
  return const JsonEncoder.withIndent('  ').convert(sort(index));
}

/// Number of newest versions kept per kind and board (user decision 2026-12-16).
const keepVersions = 5;

List<int> _versionNumbers(String v) {
  final n = [
    for (final m in RegExp(r'\d+').allMatches(v)) int.parse(m.group(0)!),
  ];
  return n.isEmpty ? [0] : n;
}

int _compareNumbers(List<int> a, List<int> b) {
  for (var i = 0; i < a.length && i < b.length; i++) {
    if (a[i] != b[i]) return a[i].compareTo(b[i]);
  }
  return a.length.compareTo(b.length);
}

/// The files of the [keep] newest versions for each kind and board: group = kind, display
/// type and system (Application: Gated/ANPR or Baylock). All formats (.hex, .bin) of a kept
/// version are kept. Newest = highest version number; the same number: the newer upload (the
/// list is newest upload first). An item that is not a firmware entry is kept (it is skipped
/// later with a log line). The order of [items] stays.
List<Object?> newestFirmwares(List<Object?> items, {int keep = keepVersions}) {
  String text(Object? v) => v == null ? '' : '$v'.trim();
  String group(Map m) =>
      '${text(m['kind'])}|${text(m['display_type'])}|${text(m['system'])}';
  final versions =
      <String, List<String>>{}; // group: versions, first seen first
  for (final it in items) {
    if (it is! Map) continue;
    final list = versions.putIfAbsent(group(it), () => []);
    final v = text(it['version']);
    if (!list.contains(v)) list.add(v);
  }
  final kept = <String, Set<String>>{};
  versions.forEach((g, list) {
    final order = [for (var i = 0; i < list.length; i++) i]
      ..sort((a, b) {
        final c = _compareNumbers(
          _versionNumbers(list[b]),
          _versionNumbers(list[a]),
        );
        return c != 0 ? c : a.compareTo(b);
      });
    kept[g] = {for (final i in order.take(keep)) list[i]};
  });
  return [
    for (final it in items)
      if (it is! Map || kept[group(it)]!.contains(text(it['version']))) it,
  ];
}

/// Download the firmware files of the [keepVersions] newest versions per kind and board
/// ([newestFirmwares]) into [folder].
///
/// A file that is already in the folder with the same SHA-256 is not downloaded again.
/// A file with the same name and other data is overwritten. The server data of each file goes
/// into firmware_index.json. When all files are OK (no failure, not stopped), the files in the
/// index that are not kept now are deleted (user decision 2026-12-16).
Future<DownloadCount> downloadAll(
  HttpTransport http,
  FileStore folder, {
  String base = defaultFirmwareUrl,
  Log log = print,
  Progress? progress,
  bool Function()? shouldStop,
}) async {
  final all = await listFirmwares(http, base: base);
  final items = newestFirmwares(all);
  log(
    'Server has ${all.length} firmware file(s). The $keepVersions newest versions per kind '
    'and board: ${items.length} file(s).',
  );
  var stopped = false;
  final keptNames = <String>{};
  final old = await folder.read(firmwareIndexName);
  final index = old == null
      ? <String, Object?>{}
      : parseFirmwareIndex(utf8.decode(old, allowMalformed: true));
  var downloaded = 0, same = 0, failed = 0;
  for (var n = 1; n <= items.length; n++) {
    if (shouldStop != null && shouldStop()) {
      log('Stopped.');
      stopped = true;
      break;
    }
    progress?.call(n - 1, items.length);
    final fw = items[n - 1];
    final m = fw is Map ? fw : const {};
    final name = safeName(m['file_name'] ?? '');
    final fid = m['id'];
    final want = '${m['sha256'] ?? ''}'.toLowerCase();
    if (name.isEmpty || fid == null) {
      log('SKIP  file without a name or id: $fw');
      failed++;
      continue;
    }
    final entry = {for (final k in indexKeys) k: m[k]};
    keptNames.add(name);
    try {
      final have = await folder.read(name);
      if (want.isNotEmpty &&
          have != null &&
          sha256.convert(have).toString() == want) {
        index[name] = entry;
        same++;
        log('SAME  $name (v${m['version']})');
        continue;
      }
      final id = fid is num ? fid.toInt() : int.parse('$fid');
      final a = await _get(
        http,
        '${_strip(base)}/api/flasher/firmwares/$id/file',
      );
      final got = sha256.convert(a.body).toString();
      final head = (a.headers['x-firmware-sha256'] ?? '').toLowerCase();
      if (head.isNotEmpty && got != head) {
        throw DownloadError('SHA-256 does not match X-Firmware-SHA256');
      }
      if (want.isNotEmpty && got != want) {
        throw DownloadError('SHA-256 does not match the file list');
      }
      final h = a.headers['x-firmware-crc16'] ?? '';
      final Object? crc = h.isNotEmpty ? h : m['crc16'];
      if (crc != null &&
          _text(crc).isNotEmpty &&
          _hexInt(crc) != crc16Modbus(a.body)) {
        throw DownloadError('CRC16 does not match');
      }
      await folder.write(name, a.body); // overwrite a file with the same name
      index[name] = entry;
      downloaded++;
      log(
        'OK    $name (v${m['version']}, ${m['kind']}, '
        '${_text(m['display_type']).isEmpty ? '-' : m['display_type']}, ${a.body.length} bytes)',
      );
    } on DownloadError catch (e) {
      failed++;
      log('FAIL  $name: $e');
      if (e.status == 401 || e.status == 403 || e.status == 429) {
        rethrow; // index not saved (as Python)
      }
    } on FileStoreError catch (e) {
      failed++;
      log('FAIL  $name: $e');
    }
  }
  if (failed == 0 && !stopped) {
    // Delete the older files: only the kept versions stay in the store.
    for (final name in index.keys.toList()..sort()) {
      if (keptNames.contains(name)) continue;
      try {
        await folder.delete(name);
        index.remove(name);
        log('DEL   $name (older version)');
      } on FileStoreError catch (e) {
        log('FAIL  delete $name: $e');
      }
    }
  } else if (index.keys.any((n) => !keptNames.contains(n))) {
    log('Older files are not deleted: a download failed or was stopped.');
  }
  await folder.write(firmwareIndexName, utf8.encode(_sortedJson(index)));
  progress?.call(items.length, items.length);
  return DownloadCount(downloaded, same, failed);
}

/// Download the internal config HEX of every mainboard (Mainboard ID `mb_id`) of every type
/// ([configTypes]: Gated/ANPR and Baylock) into [folder] `(InternalConfig-<mb_id>.hex).`
/// Only HEX files (no `config-<ID>.txt).` A file with the same bytes is not written again.
/// [folderFor]: one folder for each type (the Flasher keeps `InternalConfigs/gated` and
/// `InternalConfigs/baylock`, so the list shows only the configs of the selected system).
/// [existing]: the file names now in the folder of a type. With it, a local
/// `InternalConfig-<ID>.hex` whose Mainboard ID the server no longer has is deleted (user
/// 2026-12-21: "delete local configs not on server"). Not when the download was stopped.
Future<DownloadCount> downloadConfigs(
  HttpTransport http,
  FileStore folder, {
  String base = defaultFirmwareUrl,
  Log log = print,
  Progress? progress,
  bool Function()? shouldStop,
  FileStore Function(String type)? folderFor,
  Future<List<String>> Function(String type)? existing,
}) async {
  final items = <(String, Object?)>[];
  final onServer = <String, Set<String>>{};
  for (final type in configTypes) {
    final list = await listConfigs(http, base: base, type: type);
    items.addAll([for (final c in list) (type, c)]);
    onServer[type] = {
      for (final c in list)
        if (c is Map && (c['mb_id'] ?? c['pole_id']) != null)
          '${c['mb_id'] ?? c['pole_id']}'.trim(),
    };
    log('Server has ${list.length} $type internal config(s).');
  }
  var stopped = false;
  var downloaded = 0, same = 0, failed = 0;
  for (var n = 1; n <= items.length; n++) {
    if (shouldStop != null && shouldStop()) {
      log('Stopped.');
      stopped = true;
      break;
    }
    progress?.call(n - 1, items.length);
    final (type, cfg) = items[n - 1];
    // Server v2.0.0+: mb_id (Mainboard ID). Older servers: pole_id.
    final raw = cfg is Map ? (cfg['mb_id'] ?? cfg['pole_id']) : null;
    final mbId = raw == null ? '' : '$raw'.trim();
    if (mbId.isEmpty || safeName(mbId) != mbId) {
      log('SKIP  config without a valid mb_id: $cfg');
      failed++;
      continue;
    }
    final name = 'InternalConfig-$mbId.hex';
    try {
      final a = await _get(
        http,
        '${_strip(base)}/api/flasher/configs/$type/${Uri.encodeComponent(mbId)}/hex',
      );
      final crc = a.headers['x-config-crc16'];
      if (crc != null &&
          crc.isNotEmpty &&
          _hexInt(crc) != crc16Modbus(a.body)) {
        throw DownloadError('CRC16 does not match');
      }
      final store = folderFor == null ? folder : folderFor(type);
      final have = await store.read(name);
      if (have != null && _same(have, a.body)) {
        same++;
        log('SAME  $name');
        continue;
      }
      await store.write(name, a.body);
      downloaded++;
      log('OK    $name (${a.body.length} bytes)');
    } on DownloadError catch (e) {
      failed++;
      log('FAIL  $name: $e');
      if (e.status == 401 || e.status == 403 || e.status == 429) rethrow;
    } on FileStoreError catch (e) {
      failed++;
      log('FAIL  $name: $e');
    }
  }
  var deleted = 0;
  if (existing != null && !stopped) {
    final pattern = RegExp(r'^InternalConfig-(.+)\.hex$');
    for (final type in configTypes) {
      final store = folderFor == null ? folder : folderFor(type);
      for (final name in await existing(type)) {
        final m = pattern.firstMatch(name);
        if (m == null || onServer[type]!.contains(m.group(1))) continue;
        try {
          await store.delete(name);
          deleted++;
          log('DELETE $name ($type: not on the server)');
        } on Object catch (e) {
          log('FAIL  delete $name: $e');
        }
      }
    }
  }
  progress?.call(items.length, items.length);
  return DownloadCount(downloaded, same, failed, deleted: deleted);
}

/// A [FileStore] read or write failed (Python: OSError).
class FileStoreError implements Exception {
  FileStoreError(this.message);
  final String message;
  @override
  String toString() => message;
}

bool _same(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

String _text(Object? v) =>
    (v == null || v == false || v == '' || v == 0) ? '' : '$v';
