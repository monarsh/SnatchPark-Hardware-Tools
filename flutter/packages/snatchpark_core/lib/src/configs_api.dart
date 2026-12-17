/// Gated/ANPR configs on the SnatchPark OTA server (Configs API).
///
/// API (see monarsh/Mainboard-OTA-Firmware docs/CONFIGS_API.md), base
/// `https://fware.snatchpark.com/mbfirmware/api/configs-api`:
///   GET  `/gated`            every config (JSON list)
///   POST `/gated`            add one config (201; 409 if the Mainboard ID has a config)
///   PUT  `/gated/<mb_id>`    change the fields sent (a new `mb_id` changes the ID)
/// Every request sends "Authorization: Bearer spc_...". Nothing is deleted on the server.
///
/// The server fields are the list.csv columns; the server "Mainboard ID" (`mb_id`) is "Pole ID".
/// Pure Dart: the app gives the HTTP transport ([ApiTransport]).
library;

import 'dart:convert';
import 'dart:typed_data';

import 'flasher/firmware_download.dart' show HttpAnswer;
import 'sdcard_config.dart';

const defaultConfigsUrl =
    'https://fware.snatchpark.com/mbfirmware/api/configs-api';

/// The base URL to use: empty gives the default. No "/" at the end.
String configsBase(String url) {
  final u = url.trim().replaceFirst(RegExp(r'/+$'), '');
  return u.isEmpty ? defaultConfigsUrl : u;
}

/// list.csv column -> server field.
const serverFields = <String, String>{
  'Mainboard ID': 'mb_id',
  'UDP Port Type': 'udp_port_type',
  'Language': 'language',
  'System': 'system',
  'Controller Location': 'controller_location',
  'Controller Image Location': 'controller_image_location',
  'DHCP Enabled': 'dhcp_enabled',
  'IP Address': 'ip_address',
  'Subnet Mask': 'subnet_mask',
  'Default Gateway': 'default_gateway',
  'Primary DNS': 'primary_dns',
  'Begate Domain': 'begate_domain',
  'Controller Domain': 'controller_domain',
  'Controller Image Domain': 'controller_image_domain',
  'Firmware Domain': 'firmware_domain',
  'Gated Log Domain': 'gated_log_domain',
  'Begate TCP Port': 'begate_tcp_port',
  'Controller TCP Port': 'controller_tcp_port',
  'Controller Image TCP Port': 'controller_image_tcp_port',
  'Firmware TCP Port': 'firmware_tcp_port',
  'Gated Log TCP Port': 'gated_log_tcp_port',
};

const _messages = <int, String>{
  400: 'a value is not accepted',
  401: 'Configs API key is wrong or deleted',
  404: 'no config with this Mainboard ID on the server',
  409: 'the Mainboard ID already has a config on the server',
  413: 'the data is too large',
  429: 'too many wrong keys from this address. Wait 15 minutes',
};

class ConfigsApiError implements Exception {
  ConfigsApiError(this.message, [this.status]);
  final String message;
  final int? status;
  @override
  String toString() => message;
}

/// One HTTP request. Throw [ConfigsApiError] if the server cannot be reached.
abstract class ApiTransport {
  Future<HttpAnswer> send(
    String method,
    Uri url,
    Map<String, String> headers, [
    List<int>? body,
  ]);
}

/// A server config (JSON object) as a table row. A field that is not in the answer gets
/// the default value.
Pole poleFromServer(Map<String, Object?> json) => Pole({
  for (final e in serverFields.entries)
    e.key: json[e.value] == null ? configDefaults[e.key]! : '${json[e.value]}',
});

/// The server values of a row: server field -> value (spaces trimmed).
Map<String, String> poleToServer(Pole p) => {
  for (final e in serverFields.entries) e.value: trimSpace(p[e.key]),
};

/// The server keeps domains in lower case and choices as listed: compare without case.
bool _same(String a, String b) => a.toLowerCase() == b.toLowerCase();

/// One change to send.
class PushItem {
  PushItem.add(this.id, this.fields) : oldId = null;
  PushItem.change(this.oldId, this.id, this.fields);

  /// null: a new config (POST). Else the Mainboard ID on the server (PUT).
  final String? oldId;
  final String id;

  /// Server field -> value. Add: all fields. Change: only the changed fields.
  final Map<String, String> fields;

  bool get isAdd => oldId == null;
  bool get isRename => oldId != null && oldId != id;

  String get summary {
    if (isAdd) return 'Add $id';
    final names = fields.keys.where((k) => k != 'mb_id').join(', ');
    final what = isRename ? 'Change $oldId to $id' : 'Change $id';
    return names.isEmpty ? what : '$what ($names)';
  }
}

class PushPlan {
  PushPlan(this.items, this.problems, this.serverOnly);

  final List<PushItem> items;

  /// Rows that block the push (bad values, duplicate IDs).
  final List<String> problems;

  /// Mainboard IDs on the server that are not in the table. They stay on the server.
  final List<String> serverOnly;
}

/// Compare the table with the server configs.
///
/// [server]: Mainboard ID -> server fields (from [ConfigsApi.fetch]).
/// [origin]: the Mainboard ID a row had when it came from the server (a changed Pole ID is a
/// rename on the server, if the new ID is free there).
PushPlan planPush(
  List<Pole> table,
  Map<String, Map<String, String>> server,
  Map<Pole, String> origin,
) {
  final problems = <String>[];
  final items = <PushItem>[];
  final seen = <String>{};
  final used = <String>{};
  for (final p in table) {
    final id = trimSpace(p.id);
    if (id.isEmpty) continue;
    for (final w in checkPole(p)) {
      problems.add(w.message);
    }
    if (!RegExp(r'^[1-9]\d{0,5}$').hasMatch(id)) {
      problems.add(
        'Mainboard $id: the server needs 1 to 6 digits, no leading zero.',
      );
    }
    if (!seen.add(id)) {
      problems.add('Mainboard $id: the ID is used more than one time.');
    }
  }
  if (problems.isNotEmpty) return PushPlan(const [], problems, const []);

  for (final p in table) {
    final id = trimSpace(p.id);
    if (id.isEmpty) continue;
    final mine = poleToServer(p);
    final old = origin[p];
    String? target;
    if (server.containsKey(id)) {
      target = id;
    } else if (old != null &&
        old != id &&
        server.containsKey(old) &&
        !seen.contains(old)) {
      target = old; // renamed in the table, the old ID is no longer used in the table
    }
    if (target == null) {
      items.add(PushItem.add(id, mine));
      continue;
    }
    used.add(target);
    final now = server[target]!;
    final changed = <String, String>{
      for (final e in mine.entries)
        if (e.key != 'mb_id' && !_same(e.value, now[e.key] ?? ''))
          e.key: e.value,
    };
    if (target != id) changed['mb_id'] = id;
    if (changed.isNotEmpty) items.add(PushItem.change(target, id, changed));
  }
  final serverOnly = [
    for (final id in server.keys)
      if (!seen.contains(id) && !used.contains(id)) id,
  ];
  return PushPlan(items, const [], serverOnly);
}

class ConfigsApi {
  ConfigsApi(this.http, this.key, {String base = ''})
    : base = configsBase(base);

  final ApiTransport http;
  final String key;
  final String base;

  Map<String, String> get _headers => {
    'Authorization': 'Bearer $key',
    'Accept': 'application/json',
    'User-Agent': 'SnatchPark-Mainboard-Config-Generator',
  };

  Future<Object?> _call(String method, String path, [Object? body]) async {
    final headers = _headers;
    List<int>? bytes;
    if (body != null) {
      headers['Content-Type'] = 'application/json';
      bytes = utf8.encode(jsonEncode(body));
    }
    final a = await http.send(method, Uri.parse('$base$path'), headers, bytes);
    Object? json;
    try {
      json = jsonDecode(utf8.decode(a.body, allowMalformed: true));
    } on FormatException {
      json = null;
    }
    if (a.status >= 400) {
      final detail = json is Map && json['error'] != null
          ? '${json['error']}'
          : '';
      final msg = _messages[a.status] ?? 'server error';
      throw ConfigsApiError(
        'HTTP ${a.status}: $msg${detail.isNotEmpty ? ' ($detail)' : ''}',
        a.status,
      );
    }
    if (json == null) throw ConfigsApiError('the server answer is not JSON');
    return json;
  }

  /// Every Gated/ANPR config: Mainboard ID -> server fields, in server order.
  Future<Map<String, Map<String, String>>> fetch() async {
    final list = await _call('GET', '/gated');
    if (list is! List) throw ConfigsApiError('the server answer is not a list');
    final out = <String, Map<String, String>>{};
    for (final item in list) {
      if (item is! Map) continue;
      final p = poleFromServer(item.cast<String, Object?>());
      if (p.id.isEmpty) continue;
      out[p.id] = poleToServer(p);
    }
    return out;
  }

  /// Send one change. Returns the server fields after the change.
  Future<Map<String, String>> push(PushItem item) async {
    final Object? json = item.isAdd
        ? await _call('POST', '/gated', item.fields)
        : await _call(
            'PUT',
            '/gated/${Uri.encodeComponent(item.oldId!)}',
            item.fields,
          );
    if (json is! Map) {
      throw ConfigsApiError('the server answer is not a config');
    }
    return poleToServer(poleFromServer(json.cast<String, Object?>()));
  }
}

/// A table row from server fields.
Pole poleFromFields(Map<String, String> fields) => poleFromServer(fields);

/// For tests: an [HttpAnswer] from JSON.
HttpAnswer jsonAnswer(int status, Object? json) => HttpAnswer(
  status,
  const {},
  Uint8List.fromList(utf8.encode(jsonEncode(json))),
);
