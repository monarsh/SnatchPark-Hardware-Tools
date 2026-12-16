/// ST-LINK/V2 USB protocol (phase 6a: detect, phase 6b: read sector 1). Pure Dart over a [UsbTransport].
///
/// Android gives the transport (USB host API, bulk endpoints 0x02 OUT and 0x81 IN).
/// Command values: the open-source `stlink` project (BSD-3-Clause, stlink_cmds.h).
/// Each command is a 16-byte block on the OUT endpoint. Some commands have an answer on IN.
library;

import 'dart:typed_data';

import 'flash_flow.dart';
import 'cli_args.dart';
import 'firmware_file.dart';
import 'flash_map.dart';
import 'sector1.dart';
import 'stm32f4_flash.dart';

/// USB IDs of the ST-LINK/V2 (and V2 clones). V2-1 and V3 are not supported yet.
const stlinkV2Vid = 0x0483;
const stlinkV2Pid = 0x3748;

/// Oldest ST-LINK/V2 firmware (JTAG version, "V2Jxx") that this code accepts.
/// J22 is the first firmware with the SWD frequency command. Older clones must be updated
/// with the ST-LINK upgrade tool.
const stlinkMinJtagVersion = 22;

/// Raw USB bulk transfers to the ST-LINK.
abstract class UsbTransport {
  Future<void> write(Uint8List data);

  /// Read exactly [length] bytes (one bulk IN transfer).
  Future<Uint8List> read(int length);
}

class StlinkException implements Exception {
  StlinkException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The USB connection to the ST-LINK is gone (cable out, ST-LINK unplugged).
class StlinkUsbLost extends StlinkException {
  StlinkUsbLost([
    super.message =
        'The ST-LINK USB connection was lost. Check the USB OTG cable.',
  ]);
}

/// The target does not answer on SWD (ST-LINK status 0x10-0x1A): no board power,
/// or a loose SWDIO, SWCLK or GND wire.
class StlinkSwdError extends StlinkException {
  StlinkSwdError(super.message);
}

/// Names of the ST-LINK SWD status codes.
const stlinkSwdStatusNames = {
  0x10: 'SWD AP wait',
  0x11: 'SWD AP fault',
  0x12: 'SWD AP error',
  0x13: 'SWD AP parity error',
  0x14: 'SWD DP wait',
  0x15: 'SWD DP fault',
  0x16: 'SWD DP error',
  0x17: 'SWD DP parity error',
  0x18: 'SWD AP write data error',
  0x19: 'SWD AP sticky error',
  0x1A: 'SWD AP sticky overrun error',
};

/// Wait between the voltage reads after an SWD error.
const swdErrorVoltageWait = Duration(milliseconds: 200);

/// Run a clean-up step after an error: its own error must not hide the first error.
Future<void> _quiet(Future<void> Function() step) async {
  try {
    await step();
  } on Exception {
    // The first error is the one the user sees.
  }
}

// Command bytes (stlink_cmds.h).
const _getVersion = 0xF1;
const _debugCommand = 0xF2;
const _dfuCommand = 0xF3;
const _swimCommand = 0xF4;
const _getCurrentMode = 0xF5;
const _getTargetVoltage = 0xF7;
const _dfuExit = 0x07;
const _swimExit = 0x01;
const _debugExit = 0x21;
const _apiV2Enter = 0x30;
const _enterSwd = 0xA3;
const _apiV2ReadIdCodes = 0x31;
const _apiV2ReadDebugReg = 0x36;
const _apiV2WriteDebugReg = 0x35;
const _readMem32 = 0x07;
const _writeMem32 = 0x08;
const _apiV2GetLastRwStatus2 = 0x3E;
const _apiV2DriveNrst = 0x3C;
const _apiV2SwdSetFreq = 0x43;
const _statusOk = 0x80;

/// ST-LINK modes (answer of GET_CURRENT_MODE).
const stlinkModeNames = {
  0: 'DFU',
  1: 'Mass storage',
  2: 'Debug',
  3: 'SWIM',
  4: 'Bootloader',
};

/// SWD clock divisors of the ST-LINK/V2 (kHz -> divisor), fastest first.
const stlinkSwdFrequencies = <int, int>{
  4000: 0,
  1800: 1,
  1200: 2,
  950: 3,
  480: 7,
  240: 15,
  125: 31,
  100: 40,
  50: 79,
  25: 158,
  15: 265,
  5: 798,
};

/// The fastest ST-LINK/V2 SWD frequency that is not above [khz].
int stlinkFrequencyFor(int khz) {
  for (final f in stlinkSwdFrequencies.keys) {
    if (f <= khz) return f;
  }
  return stlinkSwdFrequencies.keys.last;
}

class StlinkVersion {
  const StlinkVersion(this.stlink, this.jtag, this.swim, this.vid, this.pid);
  final int stlink;
  final int jtag;
  final int swim;
  final int vid;
  final int pid;

  /// For example "V2J37S7".
  String get label => 'V${stlink}J$jtag${swim > 0 ? 'S$swim' : ''}';

  /// Decode the 6-byte answer of GET_VERSION.
  factory StlinkVersion.parse(Uint8List b) {
    if (b.length < 6) {
      throw StlinkException('ST-LINK version answer too short.');
    }
    final v = (b[0] << 8) | b[1];
    return StlinkVersion(
      (v >> 12) & 0x0F,
      (v >> 6) & 0x3F,
      v & 0x3F,
      b[2] | (b[3] << 8),
      b[4] | (b[5] << 8),
    );
  }
}

List<int> _le32Bytes(int v) => [
  v & 0xFF,
  (v >> 8) & 0xFF,
  (v >> 16) & 0xFF,
  (v >> 24) & 0xFF,
];

int _le32(Uint8List b, int i) =>
    b[i] | (b[i + 1] << 8) | (b[i + 2] << 16) | (b[i + 3] << 24);

/// Target voltage from the 8-byte answer of GET_TARGET_VOLTAGE (two ADC values).
double stlinkVoltage(Uint8List b) {
  final adc0 = _le32(b, 0);
  final adc1 = _le32(b, 4);
  if (adc0 == 0) return 0;
  return 2 * adc1 * 1.2 / adc0;
}

/// Cortex-M debug registers (halt the core for "Under Reset").
const dhcsr = 0xE000EDF0;
const demcr = 0xE000EDFC;

/// Bytes per READMEM_32BIT command (the ST-LINK/V2 buffer holds 6 KB; 1 KB is safe).
const stlinkReadChunk = 1024;

/// Bytes per WRITEMEM_32BIT command.
const stlinkWriteChunk = 1024;

/// STM32F4 debug and flash-size registers.
const dbgmcuIdcode = 0xE0042000;
const flashSizeRegister =
    0x1FFF7A20; // upper 16 bits = flash size in KB (0x1FFF7A22)

/// The ST-LINK/V2 commands that "Detect Board" needs.
class Stlink {
  Stlink(this.usb);
  final UsbTransport usb;

  Future<Uint8List> _command(List<int> cmd, int answerLength) async {
    final block = Uint8List(16)..setRange(0, cmd.length, cmd);
    await usb.write(block);
    if (answerLength == 0) return Uint8List(0);
    final answer = await usb.read(answerLength);
    if (answer.length < answerLength) {
      throw StlinkException(
        'ST-LINK answer too short (${answer.length} of $answerLength bytes).',
      );
    }
    return answer;
  }

  void _checkStatus(Uint8List answer, String what) {
    final st = answer[0];
    if (st != _statusOk) {
      final code = '0x${st.toRadixString(16).padLeft(2, '0')}';
      final name = stlinkSwdStatusNames[st];
      if (name != null) {
        throw StlinkSwdError('$what failed (ST-LINK status $code: $name).');
      }
      throw StlinkException('$what failed (ST-LINK status $code).');
    }
  }

  Future<StlinkVersion> version() async =>
      StlinkVersion.parse(await _command([_getVersion], 6));

  Future<int> currentMode() async => (await _command([_getCurrentMode], 2))[0];

  /// Leave DFU, SWIM or debug mode, so the next command can enter SWD.
  Future<void> leaveMode(int mode) async {
    switch (mode) {
      case 0:
        await _command([_dfuCommand, _dfuExit], 0);
      case 2:
        await _command([_debugCommand, _debugExit], 0);
      case 3:
        await _command([_swimCommand, _swimExit], 0);
    }
  }

  Future<double> targetVoltage() async =>
      stlinkVoltage(await _command([_getTargetVoltage], 8));

  /// Set the SWD clock. Returns the frequency in kHz that the ST-LINK uses.
  Future<int> setSwdFrequency(int khz) async {
    final f = stlinkFrequencyFor(khz);
    final d = stlinkSwdFrequencies[f]!;
    _checkStatus(
      await _command([_debugCommand, _apiV2SwdSetFreq, d & 0xFF, d >> 8], 2),
      'Set SWD frequency',
    );
    return f;
  }

  /// Drive the NRST pin: low (reset) or high (run).
  Future<void> driveReset(bool low) async {
    _checkStatus(
      await _command([_debugCommand, _apiV2DriveNrst, low ? 0 : 1], 2),
      'Drive NRST',
    );
  }

  Future<void> enterSwd() async {
    _checkStatus(
      await _command([_debugCommand, _apiV2Enter, _enterSwd], 2),
      'SWD connect',
    );
  }

  /// SWD-DP ID code (0x2BA01477 for a Cortex-M4).
  Future<int> readDpIdCode() async {
    final a = await _command([_debugCommand, _apiV2ReadIdCodes], 12);
    _checkStatus(a, 'Read SWD-DP ID');
    return _le32(a, 4);
  }

  /// Read one 32-bit word of the target (debug port, no flash change).
  Future<int> read32(int address) async {
    final a = await _command([
      _debugCommand,
      _apiV2ReadDebugReg,
      ..._le32Bytes(address),
    ], 8);
    _checkStatus(a, 'Read 0x${address.toRadixString(16).toUpperCase()}');
    return _le32(a, 4);
  }

  /// Write one 32-bit word of the target (debug registers only in this code).
  Future<void> write32(int address, int value) async {
    _checkStatus(
      await _command([
        _debugCommand,
        _apiV2WriteDebugReg,
        ..._le32Bytes(address),
        ..._le32Bytes(value),
      ], 2),
      'Write 0x${address.toRadixString(16).toUpperCase()}',
    );
  }

  /// Read [length] bytes of target memory (32-bit access; [address] and [length]
  /// multiples of 4). Read only: no change on the target.
  Future<Uint8List> readMemory(int address, int length) async {
    if (address % 4 != 0 || length % 4 != 0) {
      throw StlinkException('Memory read must be 32-bit aligned.');
    }
    final data = Uint8List(length);
    for (var off = 0; off < length; off += stlinkReadChunk) {
      final n = length - off < stlinkReadChunk ? length - off : stlinkReadChunk;
      final a = address + off;
      final chunk = await _command([
        _debugCommand,
        _readMem32,
        ..._le32Bytes(a),
        n & 0xFF,
        n >> 8,
      ], n);
      data.setRange(off, off + n, chunk);
      _checkStatus(
        await _command([_debugCommand, _apiV2GetLastRwStatus2], 12),
        'Read memory at ${_hex32(a)}',
      );
    }
    return data;
  }

  /// Write [data] to target memory (32-bit access; [address] and length multiples of 4).
  /// For the flash, the flash controller must be set to program first ([Stm32f4Flash]).
  Future<void> writeMemory(int address, Uint8List data) async {
    if (address % 4 != 0 || data.length % 4 != 0) {
      throw StlinkException('Memory write must be 32-bit aligned.');
    }
    for (var off = 0; off < data.length; off += stlinkWriteChunk) {
      final n = data.length - off < stlinkWriteChunk
          ? data.length - off
          : stlinkWriteChunk;
      final a = address + off;
      await _command([
        _debugCommand,
        _writeMem32,
        ..._le32Bytes(a),
        n & 0xFF,
        n >> 8,
      ], 0);
      await usb.write(Uint8List.sublistView(data, off, off + n));
      _checkStatus(
        await _command([_debugCommand, _apiV2GetLastRwStatus2], 12),
        'Write memory at ${_hex32(a)}',
      );
    }
  }

  Future<void> exitDebug() => _command([_debugCommand, _debugExit], 0);
}

String _hex32(int v) =>
    '0x${v.toRadixString(16).toUpperCase().padLeft(8, '0')}';

/// Saves the sector 1 backup and returns its path (Android: app files folder).
typedef BackupSaver = Future<String> Function(String tag, Uint8List data);

/// [Programmer] for Android: ST-LINK/V2 over USB OTG.
/// Phase 6a: [connect]. 6b: [readSector1]. 6c-1: [sector1WriteTest]. 6c-2: [flash], [eraseAll].
///
/// The output has the lines of STM32_Programmer_CLI that the Flasher uses: the device lines, the
/// step lines ("Erasing internal memory sectors", "File download complete", "Download verified
/// successfully") and progress bar lines ("[=====     ]  45%"). So the flash flow, the log and
/// the progress bar of the desktop Flasher work unchanged.
class UsbProgrammer implements Programmer {
  UsbProgrammer(
    this.usb, {
    this.saveBackup,
    this.readFile,
    this.onCommand,
    this.onOutput,
  });
  final UsbTransport usb;
  final BackupSaver? saveBackup;

  /// Reads a firmware file (store files decrypted). Needed by [flash].
  ReadFile? readFile;

  /// Called at the start of each step with the CLI arguments of the same step (log, progress).
  void Function(List<String> args)? onCommand;

  /// Called with each output line (with "\n").
  void Function(String text)? onOutput;

  void _emit(StringBuffer out, String s) {
    out.writeln(s);
    onOutput?.call('$s\n');
  }

  static String _bar(int done, int total) {
    final p = total == 0 ? 100 : (done * 100 ~/ total).clamp(0, 100);
    final n = p ~/ 2;
    return '[${'=' * n}${' ' * (50 - n)}] ${p.toString().padLeft(3)}%';
  }

  /// Detect: ST-LINK version, target voltage, SWD connect, MCU device ID and flash size.
  /// The output has the same "Device ID", "Device name" and "Flash size" lines as the CLI.
  @override
  Future<StepResult> connect(Connection c) async {
    onCommand?.call(connectArgs(c.mode, c.freqKhz));
    final out = StringBuffer();
    final ok = await _session(c, out, null);
    return StepResult(ok, out.toString());
  }

  /// Connect, then read the 16 KB of sector 1 (0x08004000). Read only.
  @override
  Future<Sector1Read> readSector1(Connection c, String tag) async {
    onCommand?.call(
      readSector1Args(c.mode, c.freqKhz, 'sector1-<time>-$tag.bin'),
    );
    final out = StringBuffer();
    Uint8List? data;
    final ok = await _session(c, out, (st) async {
      final watch = Stopwatch()..start();
      data = await st.readMemory(sector1.start, sector1.size);
      _emit(
        out,
        'Read sector 1   : ${sector1.size} bytes at ${_hex32(sector1.start)} '
        '(${watch.elapsedMilliseconds} ms)',
      );
    });
    if (!ok || data == null) {
      return Sector1Read(StepResult(false, out.toString()), null, '');
    }
    var path = '';
    final save = saveBackup;
    if (save != null) {
      try {
        path = await save(tag, data!);
        _emit(out, 'Backup          : $path');
      } on Exception catch (e) {
        _emit(out, 'Error: Backup not saved: $e');
        return Sector1Read(StepResult(false, out.toString()), data, '');
      }
    }
    return Sector1Read(StepResult(true, out.toString()), data, path);
  }

  /// Phase 6c-1 test of the flash erase and write, on sector 1 only:
  /// read sector 1 (backup), erase it, check that it is all 0xFF, write the backup back,
  /// read it again and compare. Then reset the board. The data of the board stays the same.
  Future<StepResult> sector1WriteTest(Connection c) async {
    final out = StringBuffer();
    void line(String s) => _emit(out, s);
    final ok = await _session(c, out, (st) async {
      final volts = await st.targetVoltage();
      if (volts < minWriteVolts) {
        throw StlinkException(
          'Target voltage is ${volts.toStringAsFixed(2)} V. Writing needs '
          '$minWriteVolts V or more. Nothing was erased.',
        );
      }
      final f = Stm32f4Flash(st);
      await f.halt();
      line('Core            : halted, watchdogs stopped');
      final watch = Stopwatch()..start();
      int ms() {
        final t = watch.elapsedMilliseconds;
        watch.reset();
        return t;
      }

      final before = await st.readMemory(sector1.start, sector1.size);
      line('Read sector 1   : ${sector1.size} bytes (${ms()} ms)');
      // A bad read would be written back: 2 reads must be the same.
      final again = await st.readMemory(sector1.start, sector1.size);
      for (var i = 0; i < again.length; i++) {
        if (again[i] != before[i]) {
          throw StlinkException(
            'Sector 1 reads are not the same (offset $i). Nothing was erased. '
            'Check the ST-LINK wires, or use a lower kHz.',
          );
        }
      }
      line('Read again      : same (${ms()} ms)');
      final save = saveBackup;
      if (save == null) {
        throw StlinkException('No backup folder. Nothing was erased.');
      }
      final String path;
      try {
        path = await save('before-write-test', before);
      } on Exception catch (e) {
        throw StlinkException('Backup not saved: $e. Nothing was erased.');
      }
      line('Backup          : $path');

      Future<void> eraseAndWrite() async {
        await f.unlock();
        await f.eraseSector(1);
        line('Erase sector 1  : OK (${ms()} ms)');
        final erased = await st.readMemory(sector1.start, sector1.size);
        final notFF = erased.indexWhere((b) => b != 0xFF);
        if (notFF >= 0) {
          throw StlinkException(
            'Erase check failed: byte at ${hex8(sector1.start + notFF)} is not 0xFF.',
          );
        }
        line(
          'Erase check     : all ${sector1.size} bytes are 0xFF (${ms()} ms)',
        );
        await f.program(sector1.start, before);
        line('Write sector 1  : ${before.length} bytes (${ms()} ms)');
        final after = await st.readMemory(sector1.start, sector1.size);
        for (var i = 0; i < after.length; i++) {
          if (after[i] != before[i]) {
            throw StlinkException(
              'Write check failed at ${hex8(sector1.start + i)}.',
            );
          }
        }
        line('Write check     : same as the backup (${ms()} ms)');
      }

      try {
        await eraseAndWrite();
      } on StlinkException catch (e) {
        line('FAIL  ${e.message}');
        line('Write the backup again (1 more try).');
        try {
          await eraseAndWrite();
        } on StlinkException catch (e2) {
          await _quiet(f.lock);
          throw StlinkException(
            '${e2.message} Sector 1 can be empty or bad now. Restore it with the desktop '
            'Flasher: STM32_Programmer_CLI -c port=SWD -w <backup .bin> 0x08004000 -v '
            '(backup: $path)',
          );
        }
      }
      await f.lock();
      await f.resetAndRun();
      line('Board           : reset, firmware starts');
    });
    return StepResult(ok, out.toString());
  }

  /// One ST-LINK session: checks, SWD connect, device lines, then [body] (if given).
  /// Returns false (with an "Error:" line in [out]) if a step failed.
  Future<bool> _session(
    Connection c,
    StringBuffer out,
    Future<void> Function(Stlink st)? body,
  ) async {
    void line(String s) => _emit(out, s);
    final st = Stlink(usb);
    _writeStarted = false;
    double? noPower;
    var swdError = false;
    try {
      final v = await st.version();
      line('ST-LINK version : ${v.label}');
      if (v.stlink != 2) {
        throw StlinkException(
          'This is not an ST-LINK/V2 (version ${v.stlink}). Use an ST-LINK/V2.',
        );
      }
      if (v.jtag < stlinkMinJtagVersion) {
        throw StlinkException(
          'ST-LINK firmware ${v.label} is too old. Update it to V2J$stlinkMinJtagVersion '
          'or newer with the ST-LINK upgrade tool (STSW-LINK007).',
        );
      }
      final mode = await st.currentMode();
      line('ST-LINK mode    : ${stlinkModeNames[mode] ?? 'unknown ($mode)'}');
      await st.leaveMode(mode);

      final volts = await st.targetVoltage();
      line('Voltage         : ${volts.toStringAsFixed(2)}V');
      if (volts < 1.6) {
        throw StlinkException(
          'Target voltage is ${volts.toStringAsFixed(2)} V. Power the board and check the '
          'VCC (pin 1) wire of the ST-LINK.',
        );
      }

      final f = await st.setSwdFrequency(c.freqKhz);
      line('SWD frequency   : $f KHz');
      var resetLow = c.mode.toLowerCase().contains('reset');
      var resumeCore = false;
      if (resetLow) await st.driveReset(true);
      try {
        await st.enterSwd();
        line('SWD-DP ID       : ${_hex32(await st.readDpIdCode())}');
        if (resetLow) {
          // Under Reset: halt the core (also at reset), then release NRST, so the
          // firmware does not run while the flash is read. With NRST low the MCU
          // reads the flash size as 0.
          await st.write32(dhcsr, 0xA05F0003);
          await st.write32(demcr, (await st.read32(demcr)) | 1);
          await st.driveReset(false);
          resetLow = false;
          // Detect only: the firmware runs again after it (as with the CLI).
          resumeCore = body == null;
        }
        final idcode = await st.read32(dbgmcuIdcode);
        final dev = idcode & 0xFFF;
        line('Device ID       : 0x${dev.toRadixString(16).toUpperCase()}');
        line(
          'Revision ID     : 0x${(idcode >> 16).toRadixString(16).toUpperCase()}',
        );
        final name = deviceIds[dev];
        if (name != null) {
          line('Device name     : $name');
          final kb = (await st.read32(flashSizeRegister)) >> 16;
          line(
            'Flash size      : ${kb >= 1024 && kb % 1024 == 0 ? '${kb ~/ 1024} MBytes' : '$kb KBytes'}',
          );
        }
        if (body != null) {
          if (name == null) {
            throw StlinkException(
              'Device ID 0x${dev.toRadixString(16).toUpperCase()} is not a mainboard MCU. '
              'Nothing was read.',
            );
          }
          await body(st);
        }
      } on StlinkUsbLost {
        rethrow;
      } on Exception catch (e) {
        // A lost board power gives SWD errors: check it before the clean-up. The voltage
        // can need some time to go down: read it up to 3 times.
        try {
          for (var i = 0; i < 3; i++) {
            if (i > 0) await Future<void>.delayed(swdErrorVoltageWait);
            final v = await st.targetVoltage();
            if (v < 1.6) {
              noPower = v;
              break;
            }
          }
        } on Exception {
          // No answer: the first error says enough.
        }
        swdError = e is StlinkSwdError;
        rethrow;
      } finally {
        if (resetLow) await _quiet(() => st.driveReset(false));
        if (resumeCore) {
          await _quiet(() async {
            await st.write32(demcr, (await st.read32(demcr)) & ~1);
            await st.write32(dhcsr, 0xA05F0000);
          });
        }
        await _quiet(st.exitDebug);
      }
      return true;
    } on Exception catch (e) {
      line('Error: ${e is StlinkException ? e.message : e}');
      final v = noPower;
      if (v != null) {
        line(
          'Error: The board has no power now (${v.toStringAsFixed(2)} V). '
          'Check the board power and the VCC wire of the ST-LINK.',
        );
      } else if (swdError) {
        line(
          'Error: The board does not answer on SWD. The board power can be off, or a '
          'wire (SWDIO, SWCLK, GND) is loose. Check them, then click Detect Board.',
        );
      }
      if (_writeStarted) {
        line(
          'Error: The flash was stopped after the erase started. The board can be '
          'empty now and not start. Fix the cause, then click Detect Board and '
          'flash again.',
        );
      }
      return false;
    }
  }

  /// True after the first erase or write step of this session started.
  bool _writeStarted = false;

  /// Voltage check, halt, unlock (the start of each erase or write).
  Future<Stm32f4Flash> _prepareWrite(Stlink st, StringBuffer out) async {
    final volts = await st.targetVoltage();
    if (volts < minWriteVolts) {
      throw StlinkException(
        'Target voltage is ${volts.toStringAsFixed(2)} V. Writing needs '
        '$minWriteVolts V or more. Nothing was erased.',
      );
    }
    final f = Stm32f4Flash(st);
    await f.halt();
    await f.unlock();
    _writeStarted = true;
    return f;
  }

  /// Erase Chip: mass erase of the flash (all sectors).
  @override
  Future<StepResult> eraseAll(Connection c) async {
    onCommand?.call(eraseChipArgs(c.mode, c.freqKhz));
    final out = StringBuffer();
    final ok = await _session(c, out, (st) async {
      final f = await _prepareWrite(st, out);
      try {
        _emit(out, 'Mass erase ...');
        final watch = Stopwatch()..start();
        await f.massErase();
        _emit(
          out,
          'Mass erase successfully achieved (${watch.elapsedMilliseconds} ms)',
        );
      } catch (_) {
        await _quiet(f.lock);
        rethrow;
      }
      await f.lock();
    });
    return StepResult(ok, out.toString());
  }

  /// Flash Selected Regions: per region erase its sectors, write the file, verify. Then sector 1
  /// (if given), then reset (if asked). Same order and step lines as the CLI arguments of
  /// [flashArgs].
  @override
  Future<StepResult> flash(
    Connection c,
    List<(Region, String)> jobs, {
    Uint8List? sector1,
    bool verify = true,
    bool reset = true,
  }) async {
    onCommand?.call(
      flashArgs(
        jobs,
        mode: c.mode,
        freqKhz: c.freqKhz,
        verify: verify,
        reset: reset,
        sector1File: sector1 == null ? null : 'sector1-<time>-write.bin',
      ),
    );
    final out = StringBuffer();
    // Read all files first: nothing is erased if a file is missing or bad.
    final work = <(Region, String, List<(int, Uint8List)>)>[];
    try {
      for (final (region, path) in jobs) {
        final bytes = readFile?.call(path);
        if (bytes == null) throw FileError('${baseName(path)}: file not found');
        work.add((region, baseName(path), flashBlocks(region, path, bytes)));
      }
    } on FileError catch (e) {
      _emit(out, 'Error: $e. Nothing was erased.');
      return StepResult(false, out.toString());
    }
    if (sector1 != null) {
      work.add((configRegion, 'Sector 1', [(configRegion.start, sector1)]));
    }
    final ok = await _session(c, out, (st) async {
      final f = await _prepareWrite(st, out);
      try {
        for (final (region, name, blocks) in work) {
          await _flashRegion(st, f, out, region, name, blocks, verify);
        }
      } catch (_) {
        await _quiet(f.lock);
        rethrow;
      }
      await f.lock();
      if (reset) {
        await f.resetAndRun();
        _emit(out, 'MCU Reset');
      }
    });
    return StepResult(ok, out.toString());
  }

  Future<void> _flashRegion(
    Stlink st,
    Stm32f4Flash f,
    StringBuffer out,
    Region region,
    String name,
    List<(int, Uint8List)> blocks,
    bool verify,
  ) async {
    final secs = region.sectorIndexes;
    final watch = Stopwatch()..start();
    for (var i = 0; i < secs.length; i++) {
      await f.eraseSector(secs[i]);
      _emit(out, _bar(i + 1, secs.length));
    }
    _emit(
      out,
      'Erasing internal memory sectors [${secs.first} ${secs.last}] done '
      '(${watch.elapsedMilliseconds} ms)',
    );
    final total = blocks.fold<int>(0, (n, b) => n + b.$2.length);
    watch.reset();
    var done = 0;
    for (final (addr, data) in blocks) {
      for (var off = 0; off < data.length; off += flashWriteChunk) {
        final end = off + flashWriteChunk < data.length
            ? off + flashWriteChunk
            : data.length;
        await f.program(addr + off, Uint8List.sublistView(data, off, end));
        done += end - off;
        _emit(out, _bar(done, total));
      }
    }
    _emit(out, '$name: $total bytes written (${watch.elapsedMilliseconds} ms)');
    _emit(out, 'File download complete');
    if (!verify) return;
    watch.reset();
    done = 0;
    for (final (addr, data) in blocks) {
      for (var off = 0; off < data.length; off += flashWriteChunk) {
        final end = off + flashWriteChunk < data.length
            ? off + flashWriteChunk
            : data.length;
        final got = await st.readMemory(addr + off, end - off);
        for (var i = 0; i < got.length; i++) {
          if (got[i] != data[off + i]) {
            throw StlinkException(
              'Verify failed at ${hex8(addr + off + i)} ($name).',
            );
          }
        }
        done += end - off;
        _emit(out, _bar(done, total));
      }
    }
    _emit(out, 'Read and compare: OK (${watch.elapsedMilliseconds} ms)');
    _emit(out, 'Download verified successfully');
  }
}
