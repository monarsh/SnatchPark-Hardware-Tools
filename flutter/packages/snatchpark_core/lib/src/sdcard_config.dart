/// SD Card config: pole list CSV -> `config-<PoleID>.txt` (CRLF).
///
/// Same rules as SnatchPark_Mainboard_SDCard_Config_Generator.sh v6.0 and the PySide6 GUI.
/// tests/fixtures/config checks that the output bytes are the same.
library;

/// Column names in the list.csv order. With no header row, the columns are in this order.
const configHeaders = <String>[
  'Mainboard ID', 'UDP Port Type', 'Language', 'System', //
  'Controller Location', 'Controller Image Location',
  'DHCP Enabled', 'IP Address', 'Subnet Mask', 'Default Gateway',
  'Primary DNS', 'Begate Domain', 'Controller Domain',
  'Controller Image Domain', 'Firmware Domain', 'Gated Log Domain',
  'Begate TCP Port', 'Controller TCP Port',
  'Controller Image TCP Port', 'Firmware TCP Port', 'Gated Log TCP Port',
];

/// Default value of each column (a missing column gets this value).
const configDefaults = <String, String>{
  'Mainboard ID': '',
  'UDP Port Type': 'A',
  'Language': 'en',
  'System': 'anpr', //
  'Controller Location': 'local', 'Controller Image Location': 'none',
  'DHCP Enabled': '1', 'IP Address': '0.0.0.0', 'Subnet Mask': '0.0.0.0',
  'Default Gateway': '0.0.0.0', 'Primary DNS': '0.0.0.0',
  'Begate Domain': 'begate.snatchpark.com',
  'Controller Domain': 'lprcontroller.snatchpark.com',
  'Controller Image Domain': 'lprconimage.snatchpark.com',
  'Firmware Domain': 'fware.snatchpark.com',
  'Gated Log Domain': 'fware.snatchpark.com',
  'Begate TCP Port': '5000', 'Controller TCP Port': '7000',
  'Controller Image TCP Port': '3123', 'Firmware TCP Port': '5220',
  'Gated Log TCP Port': '5230',
};

/// Old (v4.0) column names -> current names.
const configAliases = <String, String>{
  'Master Domain': 'Begate Domain',
  'Master TCP Port': 'Begate TCP Port',
  // Before v1.1.0-rc28 the first column was "Pole ID".
  'Pole ID': 'Mainboard ID',
};

/// Config keys in file order (same as the GUI and the v5.0 script): key -> column.
const configKeys = <(String, String)>[
  ('LANGUAGE', 'Language'), ('SYSTEM', 'System'), ('ID', 'Mainboard ID'), //
  ('UDP_PORT_TYPE', 'UDP Port Type'),
  ('DHCP_ENABLED', 'DHCP Enabled'), ('IP_ADDRESS', 'IP Address'),
  ('SUBNET_MASK', 'Subnet Mask'), ('DEFAULT_GATEWAY', 'Default Gateway'),
  ('PRIMARY_DNS', 'Primary DNS'),
  ('BEGATE_TCP_PORT', 'Begate TCP Port'),
  ('CONTROLLER_TCP_PORT', 'Controller TCP Port'),
  ('CONTROLLER_IMAGE_TCP_PORT', 'Controller Image TCP Port'),
  ('FIRMWARE_TCP_PORT', 'Firmware TCP Port'),
  ('GATED_LOG_TCP_PORT', 'Gated Log TCP Port'),
  ('BEGATE_DOMAIN', 'Begate Domain'),
  ('CONTROLLER_LOCATION', 'Controller Location'),
  ('CONTROLLER_DOMAIN', 'Controller Domain'),
  ('CONTROLLER_IMAGE_LOCATION', 'Controller Image Location'),
  ('CONTROLLER_IMAGE_DOMAIN', 'Controller Image Domain'),
  ('FIRMWARE_DOMAIN', 'Firmware Domain'),
  ('GATED_LOG_DOMAIN', 'Gated Log Domain'),
];

/// Allowed values (the GUI drop-down lists). The check ignores letter case.
const configChoices = <String, List<String>>{
  'UDP Port Type': ['A', 'B', 'C', 'D'],
  'Language': ['en', 'my'],
  'System': ['anpr', 'gated'],
  'Controller Location': ['cloud', 'local', 'none'],
  'Controller Image Location': ['cloud', 'local', 'none'],
  'DHCP Enabled': ['0', '1'],
};

/// The rules of one config system: columns, defaults, file keys, choices.
class ConfigSchema {
  const ConfigSchema({
    required this.name,
    required this.path,
    required this.headers,
    required this.defaults,
    required this.keys,
    required this.choices,
    this.aliases = const {'Pole ID': 'Mainboard ID'},
  });

  /// Shown in the app, for example "Gated/ANPR".
  final String name;

  /// Path part on the OTA server (Configs API, flasher API): `gated` or `baylock`.
  final String path;
  final List<String> headers;
  final Map<String, String> defaults;
  final List<(String, String)> keys;
  final Map<String, List<String>> choices;
  final Map<String, String> aliases;
}

/// Gated/ANPR: list.csv, the bash script and the OTA server Configs API.
const gatedSchema = ConfigSchema(
  name: 'Gated/ANPR',
  path: 'gated',
  headers: configHeaders,
  defaults: configDefaults,
  keys: configKeys,
  choices: configChoices,
  aliases: configAliases,
);

/// Baylock: `baylock_list.csv` -> `config-<ID>.txt` (CRLF). Keys and order as the Baylock
/// mainboard file (user sample config-11.txt, 2026-12-17). Choices as Gated/ANPR.
const baylockSchema = ConfigSchema(
  name: 'Baylock',
  path: 'baylock',
  headers: [
    'Mainboard ID', 'UDP Port Type', 'Language', 'System', //
    'Controller Location', 'DHCP Enabled', 'IP Address', 'Subnet Mask',
    'Default Gateway', 'Primary DNS', 'Controller Domain', 'Firmware Domain',
    'Baylock Log Domain', 'Controller TCP Port', 'Firmware TCP Port',
    'Baylock Log TCP Port',
  ],
  defaults: {
    'Mainboard ID': '',
    'UDP Port Type': 'A',
    'Language': 'en',
    'System': 'baylock',
    'Controller Location': 'local',
    'DHCP Enabled': '1',
    'IP Address': '0.0.0.0',
    'Subnet Mask': '0.0.0.0',
    'Default Gateway': '0.0.0.0',
    'Primary DNS': '0.0.0.0',
    'Controller Domain': 'lprcontroller.snatchpark.com',
    'Firmware Domain': 'fware.snatchpark.com',
    'Baylock Log Domain': 'fware.snatchpark.com',
    'Controller TCP Port': '8800',
    'Firmware TCP Port': '5220',
    'Baylock Log TCP Port': '5240',
  },
  keys: [
    ('LANGUAGE', 'Language'), ('SYSTEM', 'System'), ('ID', 'Mainboard ID'), //
    ('UDP_PORT_TYPE', 'UDP Port Type'), ('DHCP_ENABLED', 'DHCP Enabled'),
    ('IP_ADDRESS', 'IP Address'), ('SUBNET_MASK', 'Subnet Mask'),
    ('DEFAULT_GATEWAY', 'Default Gateway'), ('PRIMARY_DNS', 'Primary DNS'),
    ('CONTROLLER_TCP_PORT', 'Controller TCP Port'),
    ('FIRMWARE_TCP_PORT', 'Firmware TCP Port'),
    ('BAYLOCK_LOG_TCP_PORT', 'Baylock Log TCP Port'),
    ('CONTROLLER_LOCATION', 'Controller Location'),
    ('CONTROLLER_DOMAIN', 'Controller Domain'),
    ('FIRMWARE_DOMAIN', 'Firmware Domain'),
    ('BAYLOCK_LOG_DOMAIN', 'Baylock Log Domain'),
  ],
  choices: {
    'UDP Port Type': ['A', 'B', 'C', 'D'],
    'Language': ['en', 'my'],
    'System': ['baylock'],
    'Controller Location': ['cloud', 'local', 'none'],
    'DHCP Enabled': ['0', '1'],
  },
);

/// One pole: column name -> value (all columns in [configHeaders]).
class Pole {
  Pole(this.values, {this.line = 0});

  /// A pole with the default values.
  Pole.defaults([ConfigSchema schema = gatedSchema])
    : values = Map.of(schema.defaults),
      line = 0;

  final Map<String, String> values;

  /// CSV line number (1 = first line). 0 = not from a CSV.
  final int line;

  String get id => values['Mainboard ID'] ?? '';
  String operator [](String column) => values[column] ?? '';
}

/// A note from the CSV read or the value check.
class ConfigWarning {
  ConfigWarning(this.message, {this.line = 0, this.poleId = ''});
  final String message;
  final int line;
  final String poleId;

  @override
  String toString() => message;
}

class PoleList {
  PoleList(this.poles, this.warnings, this.skipped);

  /// Poles with a Pole ID, in file order. Duplicate IDs stay (the later file wins on write).
  final List<Pole> poles;

  /// Unknown columns.
  final List<ConfigWarning> warnings;

  /// Rows with no Mainboard ID.
  final List<ConfigWarning> skipped;
}

bool _isSpace(int c) => c == 0x20 || (c >= 0x09 && c <= 0x0D);

/// Trim like bash [[:space:]] (space, tab, LF, VT, FF, CR).
String trimSpace(String s) {
  var a = 0, b = s.length;
  while (a < b && _isSpace(s.codeUnitAt(a))) {
    a++;
  }
  while (b > a && _isSpace(s.codeUnitAt(b - 1))) {
    b--;
  }
  return s.substring(a, b);
}

String _cell(String raw) {
  var v = trimSpace(raw);
  if (v.startsWith('"')) v = v.substring(1);
  if (v.endsWith('"')) v = v.substring(0, v.length - 1);
  return v;
}

/// Split one CSV line. A quoted cell can have commas and "" (same as the GUI csv.reader).
/// An unquoted cell is split at each comma (same as the script).
List<String> splitCsvLine(String line) {
  final cells = <String>[];
  var i = 0;
  while (true) {
    var j = i;
    while (j < line.length && (line[j] == ' ' || line[j] == '\t')) {
      j++;
    }
    final sb = StringBuffer();
    if (j < line.length && line[j] == '"') {
      j++;
      while (j < line.length) {
        if (line[j] == '"') {
          if (j + 1 < line.length && line[j + 1] == '"') {
            sb.write('"');
            j += 2;
            continue;
          }
          j++;
          break;
        }
        sb.write(line[j++]);
      }
      final end = line.indexOf(',', j);
      sb.write(line.substring(j, end < 0 ? line.length : end));
      cells.add(trimSpace(sb.toString()));
      if (end < 0) break;
      i = end + 1;
    } else {
      final end = line.indexOf(',', i);
      cells.add(_cell(line.substring(i, end < 0 ? line.length : end)));
      if (end < 0) break;
      i = end + 1;
    }
  }
  return cells;
}

String _noHash(String s) => s.startsWith('#') ? s.substring(1) : s;

/// Read a pole list CSV (text of list.csv). Columns are found by header name.
///
/// Header row: first cell "Mainboard ID" (or the old "Pole ID") (a "#" before it is allowed). No header = [configHeaders] order.
/// Rows that start with "#" and empty rows are skipped. A missing column gets the default value.
/// A cell that is there but empty stays empty. Quoted cells can have commas.
PoleList parsePoleCsv(String text, [ConfigSchema schema = gatedSchema]) {
  final poles = <Pole>[];
  final warnings = <ConfigWarning>[];
  final skipped = <ConfigWarning>[];
  var map = List<String>.of(schema.headers);

  final lines = text.split('\n');
  if (lines.isNotEmpty && lines.last.isEmpty) lines.removeLast();
  for (var n = 0; n < lines.length; n++) {
    final lineNo = n + 1;
    var line = lines[n];
    if (line.endsWith('\r')) line = line.substring(0, line.length - 1);
    final cols = splitCsvLine(line);

    final first = trimSpace(_noHash(cols[0]));
    if ((schema.aliases[first] ?? first) == 'Mainboard ID') {
      map = [];
      final unknown = <String>[];
      for (final raw in cols) {
        var c = trimSpace(_noHash(raw));
        c = schema.aliases[c] ?? c;
        if (schema.defaults.containsKey(c)) {
          map.add(c);
        } else {
          map.add('');
          if (c.isNotEmpty) unknown.add(c);
        }
      }
      if (unknown.isNotEmpty) {
        warnings.add(
          ConfigWarning(
            'Line $lineNo: ignored columns: ${unknown.join(',')}',
            line: lineNo,
          ),
        );
      }
      continue;
    }

    if (cols[0].startsWith('#')) continue;
    if (cols.join(' ').replaceAll(' ', '').isEmpty) continue;

    final values = Map.of(schema.defaults);
    for (var i = 0; i < cols.length && i < map.length; i++) {
      if (map[i].isNotEmpty) values[map[i]] = cols[i];
    }
    final pole = Pole(values, line: lineNo);
    if (pole.id.isEmpty) {
      skipped.add(ConfigWarning('Line $lineNo: no Mainboard ID', line: lineNo));
      continue;
    }
    poles.add(pole);
  }
  return PoleList(poles, warnings, skipped);
}

final _digits = RegExp(r'^[0-9]+$');
final _ip = RegExp(r'^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})$');
final _port = RegExp(r'^[0-9]{1,5}$');

/// The problem with one value, or null if the value is good.
String? checkValue(
  String column,
  String value, [
  ConfigSchema schema = gatedSchema,
]) {
  if (column == 'Mainboard ID') {
    return _digits.hasMatch(value) ? null : 'not a number';
  }
  if (const {
    'IP Address',
    'Subnet Mask',
    'Default Gateway',
    'Primary DNS',
  }.contains(column)) {
    final m = _ip.firstMatch(value);
    if (m == null) return 'not an IP address';
    for (var g = 1; g <= 4; g++) {
      if (int.parse(m.group(g)!) > 255) return 'not an IP address';
    }
    return null;
  }
  if (column.endsWith('TCP Port')) {
    return _port.hasMatch(value) && int.parse(value) <= 65535
        ? null
        : 'not a port (0-65535)';
  }
  final choices = schema.choices[column];
  if (choices != null) {
    final v = value.toUpperCase();
    return choices.any((c) => c.toUpperCase() == v)
        ? null
        : 'not one of: ${choices.join(' ')}';
  }
  return null;
}

/// Value problems of one pole (empty = all good).
List<ConfigWarning> checkPole(Pole pole, [ConfigSchema schema = gatedSchema]) =>
    [
      for (final h in schema.headers)
        if (checkValue(h, pole[h], schema) case final p?)
          ConfigWarning(
            'Mainboard ${pole.id}: $h "${pole[h]}" is $p',
            line: pole.line,
            poleId: pole.id,
          ),
    ];

/// Pole IDs that are in the list more than one time.
Set<String> duplicateIds(Iterable<Pole> poles) {
  final seen = <String>{};
  return {
    for (final p in poles)
      if (!seen.add(p.id)) p.id,
  };
}

/// `config-<PoleID>.txt` text: KEY=value lines with CRLF. UDP_PORT_TYPE is lower case.
String configText(Pole pole, [ConfigSchema schema = gatedSchema]) {
  final sb = StringBuffer();
  for (final (key, column) in schema.keys) {
    var v = pole[column];
    if (key == 'UDP_PORT_TYPE') v = v.toLowerCase();
    sb.write('$key=$v\r\n');
  }
  return sb.toString();
}

String configFileName(Pole pole) => 'config-${pole.id}.txt';

String _csvField(String v) =>
    v.contains(RegExp('[",\r\n]')) ? '"${v.replaceAll('"', '""')}"' : v;

/// Pole list CSV text (list.csv format: header + rows, CRLF). Same as the GUI csv.writer.
String poleCsv(Iterable<Pole> poles, [ConfigSchema schema = gatedSchema]) {
  final headers = schema.headers;
  final sb = StringBuffer('${headers.join(',')}\r\n');
  for (final p in poles) {
    sb.write('${headers.map((h) => _csvField(p[h])).join(',')}\r\n');
  }
  return sb.toString();
}
