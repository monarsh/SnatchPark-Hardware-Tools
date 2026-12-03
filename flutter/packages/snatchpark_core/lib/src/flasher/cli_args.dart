/// STM32_Programmer_CLI arguments (desktop flasher). Same as the Python `flasher_core`.
library;

import 'firmware_file.dart';
import 'flash_map.dart';
import 'sector1.dart';

const connectModes = <String, String>{
  'Normal': 'NORMAL',
  'Under Reset': 'UR',
  'Hot Plug': 'HOTPLUG',
};

List<String> connectArgs([String mode = 'Normal', int freqKhz = 4000]) {
  final m = connectModes[mode];
  if (m == null) throw ArgumentError.value(mode, 'mode');
  return ['-c', 'port=SWD', 'freq=$freqKhz', 'mode=$m'];
}

/// Full chip erase (all sectors, also the internal config and the metadata).
List<String> eraseChipArgs([String mode = 'Normal', int freqKhz = 4000]) => [
  ...connectArgs(mode, freqKhz),
  '-e',
  'all',
];

/// Connect and read sector 1 to a file (read only).
List<String> readSector1Args(String mode, int freqKhz, String outFile) => [
  ...connectArgs(mode, freqKhz),
  '-r',
  hex8(sector1.start),
  '0x${sector1.size.toRadixString(16).toUpperCase()}',
  outFile,
];

/// Erase only the sectors of each region, then write.
///
/// [sector1File]: new 16 KB image of sector 1. It is written last, after the
/// application, so the metadata is only there when the application is there.
List<String> flashArgs(
  List<(Region, String)> jobs, {
  String mode = 'Normal',
  int freqKhz = 4000,
  bool verify = true,
  bool reset = true,
  String? sector1File,
}) {
  final args = [...connectArgs(mode, freqKhz), '-q'];
  for (final (region, path) in jobs) {
    final s = region.sectorIndexes;
    final first = s.first, last = s.last;
    // Sector range syntax of the CLI: -e [first last]
    args.addAll(first == last ? ['-e', '$first'] : ['-e', '[$first', '$last]']);
    args.addAll(['-w', path]);
    if (suffixOf(path).toLowerCase() == '.bin') args.add(hex8(region.start));
    if (verify) args.add('-v');
  }
  if (sector1File != null && sector1File.isNotEmpty) {
    args.addAll(['-e', '1', '-w', sector1File, hex8(sector1.start)]);
    if (verify) args.add('-v');
  }
  if (reset) args.add('-rst');
  return args;
}

final _deviceId = RegExp(r'Device ID\s*:\s*0x([0-9A-Fa-f]+)');

/// Device ID from the CLI output, or null.
int? parseDeviceId(String text) {
  final m = _deviceId.firstMatch(text);
  return m == null ? null : int.parse(m.group(1)!, radix: 16);
}
