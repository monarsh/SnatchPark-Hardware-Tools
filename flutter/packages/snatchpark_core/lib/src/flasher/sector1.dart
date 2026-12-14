/// Sector 1: internal config + application metadata. Same as the Python `flasher_core`.
///
/// Sector 1 (0x08004000, 16 KB) holds two things. An erase removes both, so the
/// flasher reads the sector, changes it, erases it and writes it back.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../crc16.dart';
import 'firmware_file.dart';
import 'flash_map.dart';

const sector1 = configRegion; // 0x08004000, 16 KB, sector 1

/// Internal config: the address is the config text (INTERNAL_CONFIG_ADDRESS).
/// CRC16 LE is at address - 4, size u16 LE is at address - 2.
const defaultConfigAddr = 0x08004004;

/// Application metadata: CRC16 LE (2), size u32 LE (4), version (15 bytes, null at the end).
const metaAddr = 0x08005000;
const metaEnd = metaAddr + 6 + versionLen; // 0x08005015

/// (start, end) of the config area for a config text address.
///
/// start = dataAddr - 4 (CRC16). The area ends at the metadata (0x08005000) or,
/// if the config is after the metadata, at the sector end.
(int, int) configArea(int dataAddr) {
  final start = dataAddr - 4;
  if (dataAddr % 4 != 0) {
    throw AddressError(
      'Internal Config ${hex8(dataAddr)} is not a multiple of 4',
    );
  }
  if (!(sector1.start <= start && start < sector1.end)) {
    throw AddressError(
      'Internal Config must be from ${hex8(sector1.start + 4)} to ${hex8(sector1.end - 4)} (sector 1)',
    );
  }
  final int end;
  if (start < metaAddr) {
    end = metaAddr;
  } else if (start >= metaEnd) {
    end = sector1.end;
  } else {
    throw AddressError(
      'Internal Config overlaps the application metadata ${hex8(metaAddr)}-${hex8(metaEnd - 1)}',
    );
  }
  if (end - start < 0x100) {
    throw AddressError('Internal Config area is smaller than 256 bytes');
  }
  return (start, end);
}

List<int> _le(int v, int n) => [
  for (var i = 0; i < n; i++) (v >> (8 * i)) & 0xFF,
];

int _u16(List<int> b, int off) => b[off] | b[off + 1] << 8;

/// Config bytes [CRC16][size][text] for dataAddr - 4, from `config-<ID>.txt` or a HEX.
///
/// A HEX must start at dataAddr - 4 `(InternalConfig-<ID>.hex` from the Config Generator
/// starts at 0x08004000, so it fits the default address 0x08004004).
Uint8List configBlob(
  String name,
  List<int> bytes, [
  int dataAddr = defaultConfigAddr,
]) {
  final ext = suffixOf(name).toLowerCase();
  final Uint8List blob;
  if (ext == '.txt') {
    final raw = <int>[];
    for (var i = 0; i < bytes.length; i++) {
      final b = bytes[i];
      if (b == 0x0D) {
        raw.add(0x0A);
        if (i + 1 < bytes.length && bytes[i + 1] == 0x0A) i++;
      } else {
        raw.add(b);
      }
    }
    if (raw.isEmpty || raw.last != 0x0A) raw.add(0x0A);
    if (raw.any((b) => b > 127)) {
      throw FileError('file contains non-ASCII characters');
    }
    blob = Uint8List.fromList([
      ..._le(crc16Modbus(raw), 2),
      ..._le(raw.length, 2),
      ...raw,
    ]);
  } else if (ext == '.hex' || ext == '.ihex') {
    blob = hexImage(bytes, dataAddr - 4);
    if (blob.length < 4 ||
        blob.length != _u16(blob, 2) + 4 ||
        crc16Modbus(blob.sublist(4)) != _u16(blob, 0)) {
      throw FileError(
        'not an Internal Config HEX (CRC or size does not match)',
      );
    }
  } else {
    throw FileError('use config-<ID>.txt or InternalConfig-<ID>.hex');
  }
  final (start, end) = configArea(dataAddr);
  if (blob.length > end - start) {
    throw FileError(
      'config is ${blob.length} bytes, the area is ${end - start} bytes',
    );
  }
  return blob;
}

/// Short text for a config blob: ID, size and CRC.
String configInfo(List<int> blob) {
  var id = '?';
  final text = blob.sublist(4);
  var lineStart = 0;
  for (var i = 0; i <= text.length; i++) {
    if (i == text.length || text[i] == 0x0A) {
      final line = text.sublist(lineStart, i);
      if (line.length > 3 &&
          line[0] == 0x49 &&
          line[1] == 0x44 &&
          line[2] == 0x3D) {
        id = utf8.decode(line.sublist(3), allowMalformed: true).trim();
        break;
      }
      lineStart = i + 1;
    }
  }
  return 'ID $id, ${blob.length - 4} bytes, CRC ${hex4(_u16(blob, 0))}';
}

/// Application bytes as written to flash: the .bin, or the HEX data from the region start.
Uint8List appImage(Region region, String name, List<int> bytes) {
  if (suffixOf(name).toLowerCase() == '.bin') return Uint8List.fromList(bytes);
  return hexImage(bytes, region.start);
}

/// 21 bytes for 0x08005000: CRC16 LE, size u32 LE, version (15 bytes, null at the end).
Uint8List appMetadata(List<int> image, String version) {
  final v = ascii.encode(checkVersion(version));
  return Uint8List.fromList([
    ..._le(crc16Modbus(image), 2),
    ..._le(image.length, 4),
    ...v,
    ...List.filled(versionLen - v.length, 0),
  ]);
}

/// New 16 KB image of sector 1. Parts that are not given stay as they were read.
///
/// The config area (configAddr - 4 to the metadata or the sector end) is set to
/// 0xFF, then the new config is written.
Uint8List buildSector1(
  List<int> old, {
  List<int>? config,
  List<int>? metadata,
  int configAddr = defaultConfigAddr,
}) {
  if (old.length != sector1.size) {
    throw FileError(
      'sector 1 read is ${old.length} bytes, not ${sector1.size}',
    );
  }
  final img = Uint8List.fromList(old);
  if (config != null) {
    final (start, end) = configArea(configAddr);
    final a = start - sector1.start, b = end - sector1.start;
    img.fillRange(a, b, 0xFF);
    img.setRange(a, a + config.length, config);
  }
  if (metadata != null) {
    final off = metaAddr - sector1.start;
    img.setRange(off, off + metadata.length, metadata);
  }
  return img;
}

/// Check the config in a sector 1 read. Null: the config is good or empty (all 0xFF header).
///
/// Otherwise the reason (size or CRC). A bad config in a read can be a bad read: read again.
String? sector1ConfigProblem(
  List<int> sector, [
  int configAddr = defaultConfigAddr,
]) {
  final (start, end) = configArea(configAddr);
  final a = start - sector1.start;
  final head = sector.sublist(a, a + 4);
  if (head.every((b) => b == 0xFF)) return null;
  final crc = _u16(head, 0);
  final n = _u16(head, 2);
  if (n == 0 || n + 4 > end - start) {
    return 'config size $n does not fit the config area (${end - start - 4} bytes)';
  }
  final calc = crc16Modbus(sector.sublist(a + 4, a + 4 + n));
  if (calc != crc) {
    return 'config CRC is ${hex4(calc)}, the stored CRC is ${hex4(crc)}';
  }
  return null;
}

/// Decode the application metadata from a sector 1 image (for the log).
String readMetadata(List<int> sector) {
  final off = metaAddr - sector1.start;
  final m = sector.sublist(off, off + 6 + versionLen);
  if (m.take(6).every((b) => b == 0xFF)) return 'empty';
  final verBytes = m.sublist(6);
  final nul = verBytes.indexOf(0);
  final ver = utf8.decode(
    nul < 0 ? verBytes : verBytes.sublist(0, nul),
    allowMalformed: true,
  );
  final size = m[2] | m[3] << 8 | m[4] << 16 | m[5] << 24;
  return 'CRC ${hex4(_u16(m, 0))}, size $size, version ${pyRepr(ver)}';
}

/// Python `repr()` of a string (for the same log text as the Python flasher).
String pyRepr(String s) {
  final q = s.contains("'") && !s.contains('"') ? '"' : "'";
  final b = StringBuffer(q);
  for (final r in s.runes) {
    if (r == 0x5C) {
      b.write(r'\\');
    } else if (r == q.codeUnitAt(0)) {
      b.write('\\$q');
    } else if (r == 0x0A) {
      b.write(r'\n');
    } else if (r == 0x0D) {
      b.write(r'\r');
    } else if (r == 0x09) {
      b.write(r'\t');
    } else if (r < 0x20 || (r >= 0x7F && r < 0xA0)) {
      b.write('\\x${r.toRadixString(16).padLeft(2, '0')}');
    } else {
      b.writeCharCode(r);
    }
  }
  b.write(q);
  return b.toString();
}
