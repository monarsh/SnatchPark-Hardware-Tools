/// Flash map of the SnatchPark mainboard. Same as the Python `flasher_core`.
///
/// Mainboard MCU: STM32F407ZG or STM32F427IG (1 MB flash, single bank).
/// Default flash map (the start addresses can be changed):
///   0x08000000  16 KB  sector 0      Bootloader   (ends at the internal config)
///   0x08004000  16 KB  sector 1      Internal config + application metadata
///   0x08008000 352 KB  sectors 2-6   Update       (ends at the Application start)
///   0x08060000 640 KB  sectors 7-11  Application  (ends at the flash end)
library;

/// `0x%08X` (Python `f"0x{v:08X}"`).
String hex8(int v) => '0x${v.toRadixString(16).toUpperCase().padLeft(8, '0')}';

/// `0x%04X`.
String hex4(int v) => '0x${v.toRadixString(16).toUpperCase().padLeft(4, '0')}';

/// One flash sector of the STM32F4 (1 MB).
class Sector {
  const Sector(this.index, this.start, this.size);
  final int index;
  final int start;
  final int size;
}

/// STM32F4 1 MB sectors.
final List<Sector> sectors = List.unmodifiable([
  for (var i = 0; i < 4; i++) Sector(i, 0x08000000 + i * 0x4000, 0x4000),
  const Sector(4, 0x08010000, 0x10000),
  for (var i = 5; i < 12; i++)
    Sector(i, 0x08020000 + (i - 5) * 0x20000, 0x20000),
]);

final Set<int> _sectorStarts = {for (final s in sectors) s.start};

/// Allowed device IDs: 0x413 = STM32F405/407/415/417, 0x419 = STM32F42x/43x.
const deviceIds = <int, String>{
  0x413: 'STM32F405/407/415/417',
  0x419: 'STM32F42x/43x',
};

class Region {
  const Region(this.name, this.start, this.size);
  final String name;
  final int start;
  final int size;

  int get end => start + size;

  /// Sectors that are fully inside the region.
  List<int> get sectorIndexes => [
    for (final s in sectors)
      if (s.start >= start && s.start + s.size <= end) s.index,
  ];

  @override
  bool operator ==(Object other) =>
      other is Region &&
      other.name == name &&
      other.start == start &&
      other.size == size;

  @override
  int get hashCode => Object.hash(name, start, size);

  @override
  String toString() => 'Region($name, ${hex8(start)}, $size)';
}

const flashEnd = 0x08100000;
const configRegion = Region('Internal Config', 0x08004000, 0x4000);
const regionNames = ['Bootloader', 'Update', 'Application'];
const defaultStarts = <String, int>{
  'Bootloader': 0x08000000,
  'Update': 0x08008000,
  'Application': 0x08060000,
};

class AddressError implements Exception {
  AddressError(this.message);
  final String message;
  @override
  String toString() => message;
}

final _address = RegExp(r'^(0[xX])?[0-9A-Fa-f]{1,8}$');

/// Hex address, with or without "0x" (Python `parse_address`).
int parseFlashAddress(String text) {
  final t = text.trim();
  if (!_address.hasMatch(t)) throw AddressError("'$text' is not a hex address");
  return int.parse(t.replaceFirst(RegExp('^0[xX]'), ''), radix: 16);
}

/// Each region ends where the next one starts. Starts must be on a sector boundary.
///
/// Bootloader ends at the internal config, Update ends at the Application start,
/// Application ends at the flash end.
List<Region> makeRegions(Map<String, int> starts) {
  final b = starts['Bootloader']!,
      u = starts['Update']!,
      a = starts['Application']!;
  for (final name in regionNames) {
    if (!_sectorStarts.contains(starts[name])) {
      throw AddressError('$name ${hex8(starts[name]!)} is not a sector start');
    }
  }
  if (b >= configRegion.start) {
    throw AddressError(
      'Bootloader must start below the internal config (0x08004000)',
    );
  }
  if (u < configRegion.end) {
    throw AddressError(
      'Update must start at or after 0x08008000 (after the internal config)',
    );
  }
  if (a <= u) throw AddressError('Application must start after Update');
  return [
    Region('Bootloader', b, configRegion.start - b),
    Region('Update', u, a - u),
    Region('Application', a, flashEnd - a),
  ];
}

final List<Region> defaultRegions = makeRegions(defaultStarts);

/// One mainboard type.
class Board {
  const Board(this.filePart, this.deviceId, this.usesConfig, this.displayType);

  /// File name part: `V<version>_<Region>_<filePart>.hex` or .bin.
  final String filePart;
  final int deviceId;

  /// The 10 Inch LCD Version reads its config from the SD card: no Internal Config.
  final bool usesConfig;

  /// `display_type` on the OTA server.
  final String displayType;
}

const boards = <String, Board>{
  '4 Inch LCD Version': Board(
    'STM32F407ZGT_4InchLCD',
    0x413,
    true,
    '4 Inch LCD',
  ),
  '10 Inch LCD Version': Board(
    'STM32F427IGT_10InchLCD',
    0x419,
    false,
    '10 Inch LCD',
  ),
};

/// Application firmware per system (server field "system"): system -> file name part.
/// File name: `V<version>_Application_<system part>_<board part>.hex`, for example
/// V8.8.0_Application_GatedANPR_STM32F427IGT_10InchLCD.hex. The old name without a system part
/// (V7.1.2_Application_STM32F427IGT_10InchLCD.hex) is a Gated/ANPR file.
const systems = <String, String>{
  'Gated/ANPR': 'GatedANPR',
  'Baylock': 'Baylock',
};
const defaultSystem = 'Gated/ANPR';

/// The OTA server config type of a system: `gated` (Gated/ANPR) or `baylock`. The Flasher
/// keeps the internal configs of each type in its own folder: `InternalConfigs/<type>`.
String configTypeOf(String system) => system == 'Baylock' ? 'baylock' : 'gated';

const firmwareDirName = 'FirmwareFiles';

/// Folder name before v1.1. The apps rename it to [firmwareDirName].
const oldFirmwareDirName = 'HexBinFiles';

/// FirmwareFiles/InternalConfigs: `InternalConfig-<ID>.hex` from the OTA server.
const configDirName = 'InternalConfigs';

String? boardForDevice(int deviceId) {
  for (final e in boards.entries) {
    if (e.value.deviceId == deviceId) return e.key;
  }
  return null;
}

bool boardUsesConfig(String board) => boards[board]!.usesConfig;
