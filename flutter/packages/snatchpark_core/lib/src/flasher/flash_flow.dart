/// Detect, Flash and Erase Chip flows. Same steps and log lines as the PySide6 Flasher.
///
/// The flows use a [Programmer]: `CliProgrammer` (desktop, STM32_Programmer_CLI, in
/// flasher_io.dart) or a USB programmer (Android, phase 6).
library;

import 'dart:typed_data';

import 'cli_args.dart';
import 'firmware_file.dart';
import 'flash_map.dart';
import 'sector1.dart';

typedef FlowLog = void Function(String line);

/// `0x%03X` (device IDs).
String hex3(int v) => '0x${v.toRadixString(16).toUpperCase().padLeft(3, '0')}';

class DeviceInfo {
  const DeviceInfo(this.id, this.name, this.flashSize);
  final int? id;
  final String? name;
  final String? flashSize;

  bool get isMainboard => id != null && deviceIds.containsKey(id);

  /// Text for the UI, as the PySide6 Flasher.
  String get label {
    if (id == null) return 'Board: not detected';
    var s = 'Board: ${name ?? '?'} (ID ${hex3(id!)})';
    if (flashSize != null) s += ', flash $flashSize';
    return s;
  }
}

final _name = RegExp(r'Device name\s*:\s*(.+)');
final _flash = RegExp(r'Flash size\s*:\s*(.+)');

DeviceInfo parseDeviceInfo(String text) => DeviceInfo(
  parseDeviceId(text),
  _name.firstMatch(text)?.group(1)?.trim(),
  _flash.firstMatch(text)?.group(1)?.trim(),
);

/// Reason when the connect step (Detect, or step 1 of Flash or Erase) does not pass.
String checkFailedMessage(int? deviceId) {
  if (deviceId == null) return 'No board found.';
  if (!deviceIds.containsKey(deviceId)) {
    return 'Device ID ${hex3(deviceId)} is not a SnatchPark mainboard MCU.';
  }
  return 'STM32_Programmer_CLI reported an error. See the log.';
}

/// Result of one programmer step. [output]: the text of the programmer (device ID lines).
class StepResult {
  const StepResult(this.ok, this.output);
  final bool ok;
  final String output;
  DeviceInfo get device => parseDeviceInfo(output);
}

class Sector1Read {
  const Sector1Read(this.step, this.data, this.backupPath);
  final StepResult step;

  /// The 16 KB of sector 1, or null if the read failed.
  final Uint8List? data;

  /// Where the backup copy is (shown in the log).
  final String backupPath;
}

/// Connection settings: mode (Normal, Under Reset, Hot Plug) and SWD frequency.
class Connection {
  const Connection([this.mode = 'Normal', this.freqKhz = 4000]);
  final String mode;
  final int freqKhz;
}

abstract class Programmer {
  /// Connect and read the device ID (no change on the board).
  Future<StepResult> connect(Connection c);

  /// Connect and read sector 1 (read only). [tag]: "read" (flash) or "before-erase".
  Future<Sector1Read> readSector1(Connection c, String tag);

  /// Erase the full chip.
  Future<StepResult> eraseAll(Connection c);

  /// Erase the sectors of each region and write its file, then write the new sector 1 (if given).
  Future<StepResult> flash(
    Connection c,
    List<(Region, String)> jobs, {
    Uint8List? sector1,
    bool verify = true,
    bool reset = true,
  });
}

/// A problem found before the flash starts (the PySide6 Flasher shows a message box).
class FlowWarning implements Exception {
  FlowWarning(this.title, this.text);
  final String title;
  final String text;
  @override
  String toString() => '$title: $text';
}

/// One region row of the Flasher: ticked or not, and its file path.
class RegionChoice {
  const RegionChoice(this.region, this.enabled, this.path);
  final Region region;
  final bool enabled;
  final String path;
}

/// What "Flash Selected Regions" writes. Made by [prepareFlash].
class FlashPlan {
  FlashPlan(this.jobs, this.config, this.configAddr, this.metadata);
  final List<(Region, String)> jobs;
  final Uint8List? config;
  final int? configAddr;
  final Uint8List? metadata;

  bool get needSector1 => config != null || metadata != null;

  /// Lines for the "Flash these regions?" question.
  List<String> get summary => [
    if (needSector1)
      'Sector 1  ${hex8(sector1.start)}  read, change '
          '${[if (config != null) 'config', if (metadata != null) 'app metadata'].join(' + ')}, write back',
    for (final (r, _) in jobs)
      '${r.name}  ${hex8(r.start)}  sectors ${r.sectorIndexes.first}-${r.sectorIndexes.last}',
  ];
}

/// Reads a file. Null: the file does not exist.
typedef ReadFile = Uint8List? Function(String path);

/// Server index (firmware_index.json) of the folder of a file.
typedef IndexFor = FirmwareIndex Function(String path);

/// The checks of "Flash Selected Regions" before the board is touched.
/// Throws [FlowWarning] with the same text as the PySide6 message box.
FlashPlan prepareFlash({
  required List<RegionChoice> rows,
  required String board,
  required bool configEnabled,
  required String configPath,
  required String configAddress,
  required ReadFile readFile,
  required IndexFor indexFor,
  String? regionError,
}) {
  if (regionError != null) throw FlowWarning('Address', regionError);
  final jobs = <(Region, String)>[];
  for (final row in rows) {
    if (!row.enabled) continue;
    final path = row.path.trim();
    String problem = '';
    if (path.isNotEmpty) {
      final bytes = readFile(path);
      if (bytes == null) {
        problem = 'file not found';
      } else {
        try {
          checkFile(row.region, path, bytes);
        } on FileError catch (e) {
          problem = e.message;
        }
      }
    }
    if (path.isEmpty || problem.isNotEmpty) {
      throw FlowWarning('Check File', '${row.region.name}: $problem');
    }
    jobs.add((row.region, path));
  }

  Uint8List? config;
  int? configAddr;
  if (configEnabled && boardUsesConfig(board)) {
    String problem;
    try {
      configAddr = parseFlashAddress(configAddress);
      configArea(configAddr);
      final path = configPath.trim();
      if (path.isEmpty) {
        problem = '';
      } else {
        final bytes = readFile(path);
        if (bytes == null) throw FileError('file not found');
        config = configBlob(path, bytes, configAddr);
        problem = '';
      }
    } on AddressError catch (e) {
      problem = e.message;
    } on FileError catch (e) {
      problem = e.message;
    }
    if (config == null) {
      throw FlowWarning(
        'Check File',
        'Internal Config: ${problem.isEmpty ? 'no file' : problem}',
      );
    }
  }

  Uint8List? metadata;
  for (final (region, path) in jobs) {
    if (region.name != 'Application') continue;
    try {
      final version = fileVersion(path, indexFor(path));
      metadata = appMetadata(appImage(region, path, readFile(path)!), version);
    } on FileError catch (e) {
      throw FlowWarning('Application metadata', e.message);
    }
    break;
  }
  final plan = FlashPlan(jobs, config, configAddr, metadata);
  if (jobs.isEmpty && !plan.needSector1) {
    throw FlowWarning('Flash', 'Select at least one region and its file.');
  }
  return plan;
}

/// Detect Board. Returns the device and the board name (null if not a mainboard).
Future<(DeviceInfo, String?)> runDetect(
  Programmer p,
  Connection c,
  FlowLog log,
) async {
  final r = await p.connect(c);
  final dev = r.device;
  if (r.ok && dev.isMainboard) {
    final board = boardForDevice(dev.id!);
    if (board != null) log('Board set to $board from the device ID.');
    return (dev, board);
  }
  if (dev.id != null) {
    log('FAIL  ${checkFailedMessage(dev.id)}');
  } else {
    log(
      'FAIL  No board. Check the ST-LINK cable, board power, or try mode Under Reset.',
    );
  }
  return (dev, null);
}

/// Flash Selected Regions (after [prepareFlash] and the user's OK). Returns true if all passed.
///
/// Step 1: connect, check the MCU, read sector 1 if needed (read only).
/// Step 2: erase and write the regions, then sector 1 (config and metadata).
Future<bool> runFlash(
  Programmer p,
  Connection c,
  FlashPlan plan,
  FlowLog log, {
  required IndexFor indexFor,
  bool verify = true,
  bool reset = true,
  void Function(DeviceInfo)? onDevice,
}) async {
  Sector1Read? read;
  final StepResult first;
  if (plan.needSector1) {
    read = await p.readSector1(c, 'read');
    first = read.step;
  } else {
    first = await p.connect(c);
  }
  final dev = first.device;
  onDevice?.call(dev);
  if (!first.ok || !dev.isMainboard) {
    log('FAIL  ${checkFailedMessage(dev.id)} Nothing was written.');
    return false;
  }
  for (final (region, path) in plan.jobs) {
    final want = fileDeviceId(path, indexFor(path));
    if (want != null && want != dev.id) {
      log(
        'FAIL  ${region.name}: ${baseName(path)} is for device ${hex3(want)}, '
        'the board is ${hex3(dev.id!)}. Nothing was written.',
      );
      return false;
    }
  }
  if (plan.needSector1 && read!.data != null) {
    final addr = plan.configAddr ?? defaultConfigAddr;
    final first = read.data!;
    final problem = sector1ConfigProblem(first, addr);
    if (problem != null) {
      // A bad config in the read can be a bad read: read again before the erase.
      log('WARN  Sector 1 read: $problem. Reading again.');
      final read2 = await p.readSector1(c, 'read2');
      final second = read2.data;
      if (!read2.step.ok || second == null) {
        log('FAIL  Sector 1 read 2 failed. Nothing was written.');
        return false;
      }
      final problem2 = sector1ConfigProblem(second, addr);
      if (problem2 == null) {
        log('OK    Sector 1 read 2 is good. It is used.');
      } else if (_same(first, second)) {
        final keep = plan.config != null
            ? 'It is replaced by the new config.'
            : 'It is kept as it is.';
        log(
          'WARN  Sector 1 is the same in 2 reads: the config on the board is bad ($problem2). $keep',
        );
      } else {
        log(
          'FAIL  Sector 1 reads are not stable ($problem2). Nothing was written. '
          'Use a lower kHz or mode Under Reset, and check the ST-LINK wires.',
        );
        return false;
      }
      read = read2;
    }
  }
  Uint8List? newSector1;
  if (plan.needSector1) {
    final old = read!.data;
    try {
      if (old == null) throw FileError('cannot read ${read.backupPath}');
      newSector1 = buildSector1(
        old,
        config: plan.config,
        metadata: plan.metadata,
        configAddr: plan.configAddr ?? defaultConfigAddr,
      );
    } on FileError catch (e) {
      log('FAIL  Sector 1: $e. Nothing was written.');
      return false;
    }
    log('Sector 1 backup: ${read.backupPath}');
    log('App metadata before: ${readMetadata(old)}');
    log('App metadata after : ${readMetadata(newSector1)}');
    if (plan.config != null) {
      log(
        'Internal config    : ${configInfo(plan.config!)} at ${hex8(plan.configAddr!)}',
      );
    }
  }
  final r = await p.flash(
    c,
    plan.jobs,
    sector1: newSector1,
    verify: verify,
    reset: reset,
  );
  if (r.ok) {
    log('OK    Flash complete.');
    return true;
  }
  log('FAIL  Flash failed. See the log.');
  if (plan.needSector1) {
    log(
      '      If sector 1 is empty now, flash the backup: ${read!.backupPath} at ${hex8(sector1.start)}',
    );
  }
  return false;
}

/// Erase Chip (after the user's OK). Sector 1 is read to the backup first.
Future<bool> runErase(
  Programmer p,
  Connection c,
  FlowLog log, {
  void Function(DeviceInfo)? onDevice,
}) async {
  final read = await p.readSector1(c, 'before-erase');
  final dev = read.step.device;
  onDevice?.call(dev);
  if (!read.step.ok || !dev.isMainboard) {
    log('FAIL  ${checkFailedMessage(dev.id)} Nothing was erased.');
    return false;
  }
  log('Sector 1 backup: ${read.backupPath}');
  final r = await p.eraseAll(c);
  log(r.ok ? 'OK    Chip erased.' : 'FAIL  Erase failed. See the log.');
  return r.ok;
}

bool _same(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
