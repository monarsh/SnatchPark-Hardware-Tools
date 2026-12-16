/// Firmware files: Intel HEX reader, file checks, versions and file lists.
/// Same as the Python `flasher_core`. Pure Dart: the caller reads the files.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'flash_map.dart';

class FileError implements Exception {
  FileError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Server data of downloaded files: file name -> entry (firmware_index.json).
typedef FirmwareIndex = Map<String, Object?>;

const firmwareIndexName = 'firmware_index.json';

/// Parse firmware_index.json. A bad file gives an empty index.
FirmwareIndex parseFirmwareIndex(String text) {
  try {
    final data = jsonDecode(text);
    return data is Map<String, Object?> ? data : {};
  } on FormatException {
    return {};
  }
}

Map<String, Object?> indexEntry(FirmwareIndex index, String name) {
  final e = index[baseName(name)];
  return e is Map<String, Object?> ? e : const {};
}

/// File name without the folder (both "/" and "\" are folder separators).
/// A store file `<name>.spf` gives `<name>` (the name that the flasher shows and checks).
String baseName(String path) {
  final parts = path
      .split(RegExp(r'[/\\]'))
      .where((p) => p.isNotEmpty && p != '.');
  final n = parts.isEmpty ? '' : parts.last;
  return n.toLowerCase().endsWith('.spf') && n.length > 4
      ? n.substring(0, n.length - 4)
      : n;
}

/// Extension with the dot, as Python `Path.suffix` (".hex"; "" for ".hex" or "name").
String suffixOf(String path) {
  final n = baseName(path);
  final i = n.lastIndexOf('.');
  if (i <= 0 || i == n.length - 1) return '';
  return n.substring(i);
}

/// Name without the extension, as Python `Path.stem`.
String stemOf(String path) {
  final n = baseName(path);
  final s = suffixOf(n);
  return s.isEmpty ? n : n.substring(0, n.length - s.length);
}

/// Python truth test + `str()` for JSON values (null, "", 0 and false are empty).
String _text(Object? v) {
  if (v == null || v == false || v == '' || v == 0) return '';
  return '$v';
}

// ---- Versions ----
const versionLen = 15; // "1.2.3" + null, 15 bytes with the null

final _versionRe = RegExp(
  r'(?<![0-9A-Za-z.])[vV]?(\d+(?:\.\d+){1,3})(?![0-9.])',
);
final _printable = RegExp(r'^[\x20-\x7E]+$');

String checkVersion(String text) {
  final t = text.trim();
  if (t.isEmpty) {
    throw FileError('enter the application version, for example 1.2.3');
  }
  if (!_printable.hasMatch(t)) throw FileError('version must be ASCII text');
  if (t.length > versionLen - 1) {
    throw FileError('version is longer than ${versionLen - 1} characters');
  }
  return t;
}

/// Version from a file name, for example V7.1.2_Application_....bin -> "7.1.2".
/// The last "1.2", "1.2.3" or "1.2.3.4" (with or without "v") in the name is used.
String versionFromName(String path) {
  final found = _versionRe.allMatches(stemOf(path)).toList();
  if (found.isEmpty) {
    throw FileError(
      'no version in the file name (for example V7.1.2_Application_....bin)',
    );
  }
  return checkVersion(found.last.group(1)!);
}

/// Version of a firmware file: from the file name, else from the server index.
String fileVersion(String path, FirmwareIndex index) {
  try {
    return versionFromName(path);
  } on FileError {
    final v = _text(indexEntry(index, path)['version']).trim();
    if (v.isNotEmpty) return checkVersion(v);
    rethrow;
  }
}

List<int> _versionKey(String v) {
  final n = [
    for (final m in RegExp(r'\d+').allMatches(v)) int.parse(m.group(0)!),
  ];
  return n.isEmpty ? [0] : n;
}

int _compareKeys(List<int> a, List<int> b) {
  for (var i = 0; i < a.length && i < b.length; i++) {
    if (a[i] != b[i]) return a[i].compareTo(b[i]);
  }
  return a.length.compareTo(b.length);
}

bool _isApp(String regionName) => regionName.toLowerCase() == 'application';

/// Name part of a file: `<Region>_<board part>`; Application: `Application_<system>_<board part>`.
String filePartFor(
  String regionName,
  String board, [
  String system = defaultSystem,
]) => _isApp(regionName)
    ? '${regionName}_${systems[system]}_${boards[board]!.filePart}'
    : '${regionName}_${boards[board]!.filePart}';

/// All files for a region and board, highest version first. Files with no version are last.
///
/// [names]: the file names in the firmware folder. A file is in the list when its name has
/// [filePartFor], or when the server index says the same kind and display type (a file from
/// the server with another name). Application: also the same [system]; the old name
/// `Application_<board part>` and a server file with no system are Gated/ANPR files.
List<String> firmwareFiles(
  Iterable<String> names,
  FirmwareIndex index,
  String regionName,
  String board,
  String ext, [
  String system = defaultSystem,
]) {
  final keys = [filePartFor(regionName, board, system).toLowerCase()];
  if (_isApp(regionName) && system == defaultSystem) {
    keys.add('${regionName}_${boards[board]!.filePart}'.toLowerCase());
  }
  final sorted = names.toList()..sort();
  final files = <String>[];
  for (final f in sorted) {
    if (suffixOf(f).toLowerCase() != '.$ext') continue;
    final info = indexEntry(index, f);
    final stem = stemOf(f).toLowerCase();
    var sameSystem = true;
    if (_isApp(regionName)) {
      final got = _text(info['system']).trim();
      sameSystem = (got.isEmpty ? defaultSystem : got) == system;
    }
    if (keys.any(stem.contains) ||
        ('${info['kind'] ?? ''}'.toLowerCase() == regionName.toLowerCase() &&
            info['display_type'] == boards[board]!.displayType &&
            sameSystem)) {
      files.add(f);
    }
  }
  final versioned = <(List<int>, int, String)>[];
  final other = <String>[];
  for (final f in files) {
    try {
      versioned.add((_versionKey(fileVersion(f, index)), versioned.length, f));
    } on FileError {
      other.add(f);
    }
  }
  // Highest version first. Same version: folder order (as the Python stable sort).
  versioned.sort((a, b) {
    final c = _compareKeys(b.$1, a.$1);
    return c != 0 ? c : a.$2.compareTo(b.$2);
  });
  return [for (final v in versioned) v.$3, ...other];
}

/// The file with the highest version, or the name of a file that does not exist.
String firmwareFile(
  Iterable<String> names,
  FirmwareIndex index,
  String regionName,
  String board,
  String ext, [
  String system = defaultSystem,
]) {
  final files = firmwareFiles(names, index, regionName, board, ext, system);
  return files.isNotEmpty
      ? files.first
      : 'V0.0.0_${filePartFor(regionName, board, system)}.$ext';
}

/// Device ID that a file is built for, from its name (STM32F407 / STM32F427). Null if unknown.
int? fileDeviceId(String path, FirmwareIndex index) {
  final name = baseName(path).toUpperCase();
  if (name.contains('STM32F407') || name.contains('STM32F405')) return 0x413;
  if (name.contains('STM32F427') || name.contains('STM32F429')) return 0x419;
  // File from the server: use its display type (4 Inch LCD = F407, 10 Inch LCD = F427).
  final display = indexEntry(index, path)['display_type'];
  for (final b in boards.values) {
    if (display == b.displayType) return b.deviceId;
  }
  return null;
}

// ---- Intel HEX ----
class HexSegment {
  HexSegment(this.address, this.data);
  final int address;
  final Uint8List data;
}

final _hexLine = RegExp(r'^:[0-9A-Fa-f]+$');

/// Data records of an Intel HEX file. Line ends: LF, CRLF or CR.
List<HexSegment> hexSegments(List<int> fileBytes) {
  final text = latin1.decode(fileBytes);
  var upper = 0;
  final segs = <HexSegment>[];
  var ended = false;
  final lines = text.split(RegExp(r'\r\n|\r|\n'));
  for (var i = 0; i < lines.length; i++) {
    final no = i + 1;
    final line = lines[i].trim();
    if (line.isEmpty) continue;
    if (!_hexLine.hasMatch(line) || line.length % 2 == 0) {
      throw FileError('line $no: not an Intel HEX record');
    }
    final raw = Uint8List(line.length ~/ 2);
    for (var j = 0; j < raw.length; j++) {
      raw[j] = int.parse(line.substring(1 + j * 2, 3 + j * 2), radix: 16);
    }
    if (raw.length < 5 || raw.length != raw[0] + 5) {
      throw FileError('line $no: bad record length');
    }
    if (raw.fold<int>(0, (s, b) => s + b) & 0xFF != 0) {
      throw FileError('line $no: bad checksum');
    }
    final n = raw[0], addr = (raw[1] << 8) | raw[2], type = raw[3];
    final data = Uint8List.sublistView(raw, 4, 4 + n);
    if (type == 0x00) {
      if (n > 0) segs.add(HexSegment(upper + addr, Uint8List.fromList(data)));
    } else if (type == 0x01) {
      ended = true;
      break;
    } else if (type == 0x02) {
      upper = _bigEndian(data) << 4;
    } else if (type == 0x04) {
      upper = _bigEndian(data) << 16;
    } else if (type == 0x03 || type == 0x05) {
      // Start address: not used.
    } else {
      throw FileError(
        'line $no: unknown record type ${type.toRadixString(16).toUpperCase().padLeft(2, '0')}',
      );
    }
  }
  if (!ended) throw FileError('no end-of-file record');
  if (segs.isEmpty) throw FileError('no data');
  return segs;
}

int _bigEndian(List<int> b) => b.fold(0, (v, x) => (v << 8) | x);

/// Merged (start, end) address ranges of the data in an Intel HEX file.
List<(int, int)> hexRanges(List<int> fileBytes) {
  final ranges = [
    for (final s in hexSegments(fileBytes))
      (s.address, s.address + s.data.length),
  ]..sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2));
  final merged = <(int, int)>[ranges.first];
  for (final (s, e) in ranges.skip(1)) {
    final last = merged.last;
    if (s <= last.$2) {
      merged[merged.length - 1] = (last.$1, e > last.$2 ? e : last.$2);
    } else {
      merged.add((s, e));
    }
  }
  return merged;
}

/// Bytes from [start] to the last data address of a HEX file. Gaps are 0xFF.
Uint8List hexImage(List<int> fileBytes, int start) {
  final segs = hexSegments(fileBytes);
  final lo = segs.map((s) => s.address).reduce((a, b) => a < b ? a : b);
  if (lo != start) {
    throw FileError('data starts at ${hex8(lo)}, not at ${hex8(start)}');
  }
  final end = segs
      .map((s) => s.address + s.data.length)
      .reduce((a, b) => a > b ? a : b);
  final img = Uint8List(end - start)..fillRange(0, end - start, 0xFF);
  for (final s in segs) {
    img.setRange(s.address - start, s.address - start + s.data.length, s.data);
  }
  return img;
}

/// Check that the file fits in the region. Returns a short description.
///
/// .hex: all data must be inside the region.
/// .bin: written at the region start; size must fit; the reset vector must be inside.
String checkFile(Region region, String name, List<int> bytes) {
  final ext = suffixOf(name).toLowerCase();
  final size = bytes.length;
  if (size == 0) throw FileError('file is empty');
  if (ext == '.bin') {
    if (size > region.size) {
      throw FileError(
        '$size bytes is bigger than the region (${region.size} bytes)',
      );
    }
    // Vector table: word 1 is the reset handler. It must be inside the region,
    // else the file is built for another address.
    if (size >= 8) {
      final reset =
          (bytes[4] | bytes[5] << 8 | bytes[6] << 16 | bytes[7] << 24) & ~1;
      if (!(region.start <= reset && reset < region.end)) {
        throw FileError(
          'reset handler ${hex8(reset)} is outside the region. '
          'The file is built for another address.',
        );
      }
    }
    return 'BIN $size bytes at ${hex8(region.start)}';
  }
  if (ext == '.hex' || ext == '.ihex') {
    final ranges = hexRanges(bytes);
    final lo = ranges.first.$1, hi = ranges.last.$2;
    if (lo < region.start || hi > region.end) {
      throw FileError(
        'data ${hex8(lo)}-${hex8(hi - 1)} is outside the region '
        '${hex8(region.start)}-${hex8(region.end - 1)}',
      );
    }
    final used = ranges.fold<int>(0, (s, r) => s + r.$2 - r.$1);
    return 'HEX $used bytes, ${hex8(lo)}-${hex8(hi - 1)}';
  }
  throw FileError('use a .hex or .bin file');
}
