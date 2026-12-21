/// Gated/ANPR and Baylock configs on the SnatchPark OTA server (Configs API).
///
/// API (see monarsh/Mainboard-OTA-Firmware docs/CONFIGS_API.md), base
/// `<root>/api/configs-api`, `<type>` = `gated` or `baylock` ([ConfigSchema.path]):
///   GET  `/<type>`            every config (JSON list)
///   POST `/<type>`            add one config (201; 409 if the Mainboard ID has a config)
///   PUT  `/<type>/<mb_id>`    change the fields sent (a new `mb_id` changes the ID)
/// Sign-in: the transport is a [ServerSession] (user account, app `configs`).
///
/// The server fields are the CSV columns in snake case; "Mainboard ID" is `mb_id`.
/// Pure Dart: the app gives the HTTP transport ([ApiTransport]).
library;

import 'dart:convert';
import 'dart:typed_data';

import 'flasher/firmware_download.dart' show HttpAnswer;
import 'sdcard_config.dart';
import 'server_session.dart';

/// The Configs API base of a server root or URL ([serverRoot]).
String configsBase(String url) => '${serverRoot(url)}/api/configs-api';

/// Server field of a CSV column: snake case, "Mainboard ID" is `mb_id`.
String serverField(String column) => column == 'Mainboard ID'
    ? 'mb_id'
    : column.toLowerCase().replaceAll(' ', '_');

/// CSV column -> server field, in column order.
Map<String, String> serverFieldsOf(ConfigSchema schema) => {
  for (final h in schema.headers) h: serverField(h),
};

/// list.csv (Gated/ANPR) column -> server field.
final serverFields = serverFieldsOf(gatedSchema);

const _messages = <int, String>{
  400: 'a value is not accepted',
  401: signedOutText,
  403:
      'the user must set a new password first (sign in once on the OTA portal)',
  404: 'no config with this Mainboard ID on the server',
  409: 'the Mainboard ID already has a config on the server',
  413: 'the data is too large',
  429: 'too many requests. Wait 15 minutes',
};

class ConfigsApiError implements Exception {
  ConfigsApiError(this.message, [this.status]);
  final String message;
  final int? status;
  @override
  String toString() => message;
}

/// A server config (JSON object) as a table row. A field that is not in the answer gets
/// the default value.
Pole poleFromServer(
  Map<String, Object?> json, [
  ConfigSchema schema = gatedSchema,
]) => Pole({
  for (final e in serverFieldsOf(schema).entries)
    e.key: json[e.value] == null ? schema.defaults[e.key]! : '${json[e.value]}',
});

/// The server values of a row: server field -> value (spaces trimmed).
Map<String, String> poleToServer(
  Pole p, [
  ConfigSchema schema = gatedSchema,
]) => {
  for (final e in serverFieldsOf(schema).entries) e.value: trimSpace(p[e.key]),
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
/// [base]: the server fields of a row at its last download or send ([poleToServer] form).
/// For a row with a base, only the fields the user changed since then are sent, so a change
/// of another user to another field stays (user 2026-12-21: "send only changed fields to
/// server"). A row without a base (new row, CSV row) sends every field that differs.
PushPlan planPush(
  List<Pole> table,
  Map<String, Map<String, String>> server,
  Map<Pole, String> origin, [
  ConfigSchema schema = gatedSchema,
  Map<Pole, Map<String, String>> base = const {},
]) {
  final problems = <String>[];
  final items = <PushItem>[];
  final seen = <String>{};
  final used = <String>{};
  for (final p in table) {
    final id = trimSpace(p.id);
    if (id.isEmpty) continue;
    for (final w in checkPole(p, schema)) {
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
  // Rows with problems are not sent (the other rows are). A duplicate ID skips all its rows.
  final bad = <Pole>{};
  final count = <String, int>{};
  for (final p in table) {
    final id = trimSpace(p.id);
    count[id] = (count[id] ?? 0) + 1;
  }
  for (final p in table) {
    final id = trimSpace(p.id);
    if (id.isEmpty) continue;
    if (count[id]! > 1 ||
        checkPole(p, schema).isNotEmpty ||
        !RegExp(r'^[1-9]\d{0,5}$').hasMatch(id)) {
      bad.add(p);
    }
  }

  for (final p in table) {
    final id = trimSpace(p.id);
    if (id.isEmpty || bad.contains(p)) continue;
    final mine = poleToServer(p, schema);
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
    final was = base[p];
    final changed = <String, String>{
      for (final e in mine.entries)
        if (e.key != 'mb_id' &&
            !_same(e.value, now[e.key] ?? '') &&
            (was == null || !_same(e.value, was[e.key] ?? '')))
          e.key: e.value,
    };
    if (target != id) changed['mb_id'] = id;
    if (changed.isNotEmpty) items.add(PushItem.change(target, id, changed));
  }
  final serverOnly = [
    for (final id in server.keys)
      if (!seen.contains(id) && !used.contains(id)) id,
  ];
  return PushPlan(items, problems, serverOnly);
}

class ConfigsApi {
  /// [http]: a [ServerSession] (it signs in). [base]: the server root or the Configs API URL.
  ConfigsApi(this.http, {String base = '', this.schema = gatedSchema})
    : base = configsBase(base);

  final ApiTransport http;
  final String base;
  final ConfigSchema schema;

  Map<String, String> get _headers => {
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
      var detail = json is Map && json['error'] != null
          ? '${json['error']}'
          : '';
      var msg = _messages[a.status] ?? 'server error';
      if (isSignedInElsewhere(a.status, detail)) {
        msg = signedInElsewhereText;
        detail = '';
      }
      throw ConfigsApiError(
        'HTTP ${a.status}: $msg${detail.isNotEmpty ? ' ($detail)' : ''}',
        a.status,
      );
    }
    if (json == null) throw ConfigsApiError('the server answer is not JSON');
    return json;
  }

  /// Every config of the [schema] type: Mainboard ID -> server fields, in server order.
  Future<Map<String, Map<String, String>>> fetch() async {
    final list = await _call('GET', '/${schema.path}');
    if (list is! List) throw ConfigsApiError('the server answer is not a list');
    final out = <String, Map<String, String>>{};
    for (final item in list) {
      if (item is! Map) continue;
      final p = poleFromServer(item.cast<String, Object?>(), schema);
      if (p.id.isEmpty) continue;
      out[p.id] = poleToServer(p, schema);
    }
    return out;
  }

  /// DELETE one config. A config that is not on the server (404) is OK.
  Future<void> delete(String id) async {
    try {
      await _call('DELETE', '/${schema.path}/${Uri.encodeComponent(id)}');
    } on ConfigsApiError catch (e) {
      if (e.status != 404) rethrow;
    }
  }

  /// Send one change. Returns the server fields after the change.
  Future<Map<String, String>> push(PushItem item) async {
    final Object? json = item.isAdd
        ? await _call('POST', '/${schema.path}', item.fields)
        : await _call(
            'PUT',
            '/${schema.path}/${Uri.encodeComponent(item.oldId!)}',
            item.fields,
          );
    if (json is! Map) {
      throw ConfigsApiError('the server answer is not a config');
    }
    return poleToServer(
      poleFromServer(json.cast<String, Object?>(), schema),
      schema,
    );
  }
}

/// A table row from server fields.
Pole poleFromFields(
  Map<String, String> fields, [
  ConfigSchema schema = gatedSchema,
]) => poleFromServer(fields, schema);

/// For tests: an [HttpAnswer] from JSON.
HttpAnswer jsonAnswer(int status, Object? json) => HttpAnswer(
  status,
  const {},
  Uint8List.fromList(utf8.encode(jsonEncode(json))),
);
