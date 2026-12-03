/// Internal Config: `config-<ID>.txt` -> `InternalConfig-<ID>.hex` (Intel HEX).
///
/// Same rules as SnatchPark_Mainboard_Internal_Config_Generator.sh v1.0 and the PySide6 GUI.
/// Payload at the base address: [CRC16-MODBUS LE][length LE][ASCII config, LF line ends].
/// tests/fixtures/internal checks that the output bytes are the same.
library;

import 'crc16.dart';

const defaultInternalConfigAddress = 0x08004000;
const _chunk = 32;

class InternalHexError implements Exception {
  InternalHexError(this.message);
  final String message;
  @override
  String toString() => message;
}

class InternalHex {
  InternalHex(this.id, this.safeId, this.payload, this.crc, this.hex);

  /// Gate ID from the first "ID=" line ("0000" if none).
  final String id;

  /// ID for the file name: characters other than A-Z a-z 0-9 _ . - become "_".
  final String safeId;

  /// Config text bytes with LF line ends and a final LF.
  final List<int> payload;
  final int crc;

  /// Intel HEX text (LF line ends).
  final String hex;

  String get fileName => 'InternalConfig-$safeId.hex';
}

/// Normalized payload: CRLF and lone CR -> LF, final LF added. Throws on non-ASCII.
List<int> internalPayload(List<int> bytes) {
  final out = <int>[];
  for (var i = 0; i < bytes.length; i++) {
    var b = bytes[i];
    if (b == 13) {
      if (i + 1 < bytes.length && bytes[i + 1] == 10) continue;
      b = 10;
    }
    if (b > 127) throw InternalHexError('file contains non-ASCII characters');
    out.add(b);
  }
  if (out.isEmpty || out.last != 10) out.add(10);
  return out;
}

/// Gate ID: the first line `"ID=<value>"` after all CR are removed (same as `tr -d '\r'` + sed).
String internalConfigId(List<int> bytes) {
  final text = String.fromCharCodes(bytes.where((b) => b != 13));
  for (final line in text.split('\n')) {
    if (line.startsWith('ID=') && line.length > 3) {
      return _trim(line.substring(3));
    }
  }
  return '';
}

String _trim(String s) {
  bool sp(int c) => c == 0x20 || (c >= 0x09 && c <= 0x0D);
  var a = 0, b = s.length;
  while (a < b && sp(s.codeUnitAt(a))) {
    a++;
  }
  while (b > a && sp(s.codeUnitAt(b - 1))) {
    b--;
  }
  return s.substring(a, b);
}

String safeFileId(String id) {
  if (id.isEmpty) return '0000';
  final s = id.replaceAll(RegExp(r'[^A-Za-z0-9_.\-]'), '_');
  return s.isEmpty ? '0000' : s;
}

String _record(int type, int addr, List<int> data) {
  final sb = StringBuffer(':');
  var sum = data.length + (addr >> 8) + (addr & 0xFF) + type;
  sb
    ..write(_h2(data.length))
    ..write(addr.toRadixString(16).toUpperCase().padLeft(4, '0'))
    ..write(_h2(type));
  for (final b in data) {
    sb.write(_h2(b));
    sum += b;
  }
  sb.write(_h2((0x100 - (sum & 0xFF)) & 0xFF));
  return sb.toString();
}

String _h2(int v) => v.toRadixString(16).toUpperCase().padLeft(2, '0');

/// Intel HEX of [data] at [base]: 32-byte records, an extended linear address record when the
/// upper 16 bits change, records split at 64 KB boundaries, LF line ends.
String intelHex(List<int> data, int base) {
  final lines = <String>[];
  var upper = -1;
  var off = 0;
  while (off < data.length) {
    final abs = base + off;
    final u = (abs >> 16) & 0xFFFF;
    if (u != upper) {
      upper = u;
      lines.add(_record(4, 0, [upper >> 8, upper & 0xFF]));
    }
    final lower = abs & 0xFFFF;
    var len = _chunk;
    if (data.length - off < len) len = data.length - off;
    if (0x10000 - lower < len) len = 0x10000 - lower;
    lines.add(_record(0, lower, data.sublist(off, off + len)));
    off += len;
  }
  lines.add(':00000001FF');
  return '${lines.join('\n')}\n';
}

/// Make the Internal Config HEX from the bytes of a `config-<ID>.txt` file.
InternalHex makeInternalHex(
  List<int> fileBytes, {
  int base = defaultInternalConfigAddress,
}) {
  final payload = internalPayload(fileBytes);
  final n = payload.length;
  if (n > 65535 || base < 0 || base + n + 4 > 0x100000000) {
    throw InternalHexError('base address out of range');
  }
  final id = internalConfigId(fileBytes);
  final crc = crc16Modbus(payload);
  final data = [crc & 0xFF, crc >> 8, n & 0xFF, n >> 8, ...payload];
  return InternalHex(
    id.isEmpty ? '0000' : id,
    safeFileId(id),
    payload,
    crc,
    intelHex(data, base),
  );
}

/// Parse a hex address like "0x08004000" or "08004000". Throws FormatException.
int parseHexAddress(String text) {
  final t = text.trim();
  final m = RegExp(r'^(0[xX])?([0-9A-Fa-f]{1,8})$').firstMatch(t);
  if (m == null) throw FormatException('"$text" is not a hex address');
  return int.parse(m.group(2)!, radix: 16);
}
