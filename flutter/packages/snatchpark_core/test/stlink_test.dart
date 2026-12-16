// ST-LINK/V2 protocol (phases 6a-6b) against a fake ST-LINK.
import 'dart:typed_data';

import 'package:snatchpark_core/snatchpark_core.dart';
import 'package:test/test.dart';

Uint8List _le32(int v) => Uint8List.fromList([
  v & 0xFF,
  (v >> 8) & 0xFF,
  (v >> 16) & 0xFF,
  (v >> 24) & 0xFF,
]);

int _addr(List<int> c, int i) =>
    c[i] | (c[i + 1] << 8) | (c[i + 2] << 16) | (c[i + 3] << 24);

/// Fake ST-LINK/V2: answers the detect commands and records each 16-byte command.
class FakeStlink implements UsbTransport {
  FakeStlink({
    this.jtag = 37,
    this.mode = 1,
    this.adc0 = 1600,
    this.adc1 = 2200, // 2 * 2200 * 1.2 / 1600 = 3.30 V
    this.idcode = 0x10076413,
    this.flashWord = 0x04000000, // 1024 KB in the upper 16 bits
    this.swdStatus = 0x80,
    this.rwStatus = 0x80,
    this.srError = 0,
    this.badWrites = 0,
    this.unstableRead = false,
    this.cutAfter,
    this.powerOffAfter,
    Uint8List? flash,
  }) : flash = flash ?? _pattern();
  final int rwStatus;

  /// The USB cable goes out after this number of commands.
  final int? cutAfter;

  /// The board power goes off after this number of commands: voltage 0, SWD errors.
  final int? powerOffAfter;
  bool get _off => powerOffAfter != null && commands.length > powerOffAfter!;

  /// NRST is low: the MCU reads the flash size as 0.
  bool nrstLow = false;

  /// FLASH_SR error bits after each erase (0 = no error).
  final int srError;

  /// The first N programs change one byte (a bad write).
  int badWrites;

  /// The second read of sector 1 differs (a bad wire).
  final bool unstableRead;
  int _reads = 0;

  // Fake flash controller.
  bool locked = true;
  int _keys = 0;
  int cr = 0;
  int sr = 0;
  final erased = <int>[];
  (int, int)? _data;

  /// Target flash from 0x08000000 (64 KB is enough for sector 1).
  final Uint8List flash;
  final writes = <(int, int)>[];

  static Uint8List _pattern() => Uint8List.fromList(
    List.generate(0x10000, (i) => (i * 7 + (i >> 8)) & 0xFF),
  );
  final int jtag;
  final int mode;
  final int adc0;
  final int adc1;
  final int idcode;
  final int flashWord;
  final int swdStatus;

  final commands = <List<int>>[];
  Uint8List? _pending;

  void _writeReg(int a, int v) {
    if (a == flashKeyr) {
      _keys = (_keys == 0 && v == flashKey1) ? 1 : 0;
      if (_keys == 0 && v == flashKey2) locked = false;
    } else if (a == flashCr) {
      if (v & crLock != 0) locked = true;
      if (locked) return;
      cr = v;
      if (v & crStrt != 0 && v & crMer != 0) {
        erased.add(-1);
        flash.fillRange(0, flash.length, 0xFF);
        sr |= srError;
      }
      if (v & crStrt != 0 && v & crSer != 0) {
        final n = (v >> 3) & 0x1F;
        erased.add(n);
        final sec = sectors[n];
        final off = sec.start - 0x08000000;
        if (off + sec.size <= flash.length) {
          flash.fillRange(off, off + sec.size, 0xFF);
        }
        sr |= srError;
      }
    } else if (a == flashSr) {
      sr &= ~v;
    }
  }

  void _program(int a, Uint8List data) {
    expect(cr & crPg, crPg, reason: 'write without PG');
    final off = a - 0x08000000;
    for (var i = 0; i < data.length; i++) {
      flash[off + i] &= data[i];
    }
    if (badWrites > 0) {
      badWrites--;
      flash[off + 100] ^= 0x01;
    }
  }

  @override
  Future<void> write(Uint8List data) async {
    final d = _data;
    if (d != null) {
      // Data phase of WRITEMEM_32BIT.
      expect(data.length, d.$2);
      _data = null;
      if (d.$1 >= 0) _program(d.$1, data);
      return;
    }
    if (cutAfter != null && commands.length >= cutAfter!) throw StlinkUsbLost();
    expect(data.length, 16);
    final c = data.toList();
    commands.add(c);
    if (_off && c[0] == 0xF2 && c[1] != 0x21) {
      _pending = switch (c[1]) {
        0x07 || 0x08 => null,
        0x36 || 0x31 => Uint8List.fromList([0x14, ...List.filled(7, 0)]),
        0x3E => Uint8List.fromList([0x14, ...List.filled(11, 0)]),
        _ => Uint8List.fromList([0x14, 0]),
      };
      if (c[1] == 0x07) {
        _pending = Uint8List(c[6] | (c[7] << 8));
      }
      if (c[1] == 0x08) _data = (-1, c[6] | (c[7] << 8));
      return;
    }
    _pending = switch ((c[0], c[1])) {
      (0xF1, _) => Uint8List.fromList([
        0x20 | (jtag >> 2),
        ((jtag & 3) << 6) | 7,
        0x83, 0x04, 0x48, 0x37, // VID 0x0483, PID 0x3748 (little endian)
      ]),
      (0xF5, _) => Uint8List.fromList([mode, 0]),
      (0xF7, _) => Uint8List.fromList([
        ..._le32(adc0),
        ..._le32(_off ? 0 : adc1),
      ]),
      (0xF2, 0x43) => Uint8List.fromList([0x80, 0]),
      (0xF2, 0x3C) => () {
        nrstLow = c[2] == 0;
        return Uint8List.fromList([0x80, 0]);
      }(),
      (0xF2, 0x30) => Uint8List.fromList([swdStatus, 0]),
      (0xF2, 0x31) => Uint8List.fromList([
        0x80,
        0,
        0,
        0,
        ..._le32(0x2BA01477),
        0,
        0,
        0,
        0,
      ]),
      (0xF2, 0x36) => Uint8List.fromList([
        0x80,
        0,
        0,
        0,
        ..._le32(switch (_addr(c, 2)) {
          dbgmcuIdcode => idcode,
          demcr => 0x01000000,
          flashCr => cr | (locked ? crLock : 0),
          flashSr => sr,
          dbgmcuApb1Fz => 0,
          _ => nrstLow ? 0 : flashWord,
        }),
      ]),
      (0xF2, 0x35) => () {
        writes.add((_addr(c, 2), _addr(c, 6)));
        _writeReg(_addr(c, 2), _addr(c, 6));
        return Uint8List.fromList([0x80, 0]);
      }(),
      (0xF2, 0x07) => () {
        final off = _addr(c, 2) - 0x08000000;
        final n = c[6] | (c[7] << 8);
        if (off == 0x4000) _reads++;
        final out = Uint8List.fromList(flash.sublist(off, off + n));
        if (unstableRead && _reads == 2) out[3] ^= 0x10;
        return out;
      }(),
      (0xF2, 0x08) => () {
        _data = (_addr(c, 2), c[6] | (c[7] << 8));
        return null;
      }(),
      (0xF2, 0x3E) => Uint8List.fromList([rwStatus, ...List.filled(11, 0)]),
      _ => null, // no answer (exit commands)
    };
  }

  @override
  Future<Uint8List> read(int length) async {
    final p = _pending;
    _pending = null;
    if (p == null) throw StateError('read without an answer');
    expect(p.length, length);
    return p;
  }
}

void main() {
  test('version decode: V2J37S7, VID/PID', () {
    final v = StlinkVersion.parse(
      Uint8List.fromList([0x29, 0x47, 0x83, 0x04, 0x48, 0x37]),
    );
    expect(v.label, 'V2J37S7');
    expect(v.vid, stlinkV2Vid);
    expect(v.pid, stlinkV2Pid);
  });

  test('voltage from the two ADC values', () {
    expect(
      stlinkVoltage(Uint8List.fromList([..._le32(1600), ..._le32(2200)])),
      closeTo(3.30, 0.001),
    );
  });

  test('SWD frequency: fastest not above the request', () {
    expect(stlinkFrequencyFor(4000), 4000);
    expect(stlinkFrequencyFor(3000), 1800);
    expect(stlinkFrequencyFor(1000), 950);
    expect(stlinkFrequencyFor(1), 5);
  });

  test('detect STM32F407: CLI-style lines, board found', () async {
    final fake = FakeStlink();
    final r = await UsbProgrammer(fake)
        .connect(const Connection('Normal', 4000));
    expect(r.ok, isTrue, reason: r.output);
    expect(r.output, contains('ST-LINK version : V2J37S7'));
    expect(r.output, contains('Voltage         : 3.30V'));
    expect(r.output, contains('SWD-DP ID       : 0x2BA01477'));
    expect(r.device.id, 0x413);
    expect(r.device.name, 'STM32F405/407/415/417');
    expect(r.device.flashSize, '1 MBytes');
    expect(boardForDevice(r.device.id!), isNotNull);
    // Mass storage mode: no exit command before SWD. Last command: exit debug.
    expect(fake.commands.map((c) => c[0]).toList(), [
      0xF1,
      0xF5,
      0xF7,
      0xF2,
      0xF2,
      0xF2,
      0xF2,
      0xF2,
      0xF2,
    ]);
    expect(fake.commands.last.sublist(0, 2), [0xF2, 0x21]);
  });

  test('detect STM32F427 (2 MB) under reset: NRST low, then high', () async {
    final fake = FakeStlink(idcode: 0x10036419, flashWord: 0x08000000, mode: 0);
    final r = await UsbProgrammer(fake)
        .connect(const Connection('Under Reset', 1800));
    expect(r.ok, isTrue, reason: r.output);
    expect(r.device.id, 0x419);
    expect(r.device.flashSize, '2 MBytes', reason: 'not 0 KBytes');
    expect(r.output, contains('SWD frequency   : 1800 KHz'));
    // The firmware runs again after the detect.
    expect(fake.writes.last, (dhcsr, 0xA05F0000));
    expect(fake.commands[2].sublist(0, 2), [0xF3, 0x07]); // DFU exit
    final nrst = fake.commands
        .where((c) => c[0] == 0xF2 && c[1] == 0x3C)
        .map((c) => c[2]);
    expect(nrst.toList(), [0, 1]);
  });

  test('other MCU: device ID only, no board', () async {
    final r = await UsbProgrammer(FakeStlink(idcode: 0x10000410))
        .connect(const Connection());
    expect(r.ok, isTrue);
    expect(r.device.id, 0x410);
    expect(r.device.isMainboard, isFalse);
    expect(r.device.name, isNull);
  });

  test('old firmware is refused', () async {
    final r = await UsbProgrammer(FakeStlink(jtag: 17))
        .connect(const Connection());
    expect(r.ok, isFalse);
    expect(r.output, contains('V2J17S7 is too old'));
    expect(r.device.id, isNull);
  });

  test('no target power is refused', () async {
    final r = await UsbProgrammer(FakeStlink(adc1: 0))
        .connect(const Connection());
    expect(r.ok, isFalse);
    expect(r.output, contains('Target voltage is 0.00 V'));
  });

  test(
    'SWD connect error: status in the message, debug exit still sent',
    () async {
      final fake = FakeStlink(swdStatus: 0x09);
      final r = await UsbProgrammer(fake).connect(const Connection());
      expect(r.ok, isFalse);
      expect(r.output, contains('SWD connect failed (ST-LINK status 0x09)'));
      expect(fake.commands.last.sublist(0, 2), [0xF2, 0x21]);
    },
  );

  test(
    'read sector 1: 16 KB at 0x08004000 in 1 KB chunks, backup saved',
    () async {
      final fake = FakeStlink(idcode: 0x20016419);
      String? savedTag;
      Uint8List? saved;
      final p = UsbProgrammer(
        fake,
        saveBackup: (tag, data) async {
          savedTag = tag;
          saved = data;
          return '/files/sector1-$tag.bin';
        },
      );
      final r = await p.readSector1(const Connection(), 'read');
      expect(r.step.ok, isTrue, reason: r.step.output);
      expect(r.data, fake.flash.sublist(0x4000, 0x8000));
      expect(saved, r.data);
      expect(savedTag, 'read');
      expect(r.backupPath, '/files/sector1-read.bin');
      expect(
        r.step.output,
        contains('Read sector 1   : 16384 bytes at 0x08004000'),
      );
      expect(
        r.step.output,
        contains('Backup          : /files/sector1-read.bin'),
      );
      expect(r.step.device.id, 0x419);
      final reads = fake.commands.where((c) => c[0] == 0xF2 && c[1] == 0x07);
      expect(reads.length, 16);
      expect(reads.first.sublist(2, 8), [0x00, 0x40, 0x00, 0x08, 0x00, 0x04]);
      // Read only: no write command, no NRST in Normal mode.
      expect(fake.writes, isEmpty);
      expect(fake.commands.where((c) => c[0] == 0xF2 && c[1] == 0x3C), isEmpty);
      expect(fake.commands.last.sublist(0, 2), [0xF2, 0x21]);
    },
  );

  test(
    'read sector 1 under reset: halt core, release NRST before the read',
    () async {
      final fake = FakeStlink(idcode: 0x20016419);
      final r = await UsbProgrammer(fake)
          .readSector1(const Connection('Under Reset', 4000), 'read');
      expect(r.step.ok, isTrue, reason: r.step.output);
      expect(fake.writes, [(dhcsr, 0xA05F0003), (demcr, 0x01000001)]);
      final nrst = fake.commands
          .where((c) => c[0] == 0xF2 && c[1] == 0x3C)
          .map((c) => c[2]);
      expect(nrst.toList(), [0, 1]); // released once, not again at the end
      final release = fake.commands.indexWhere(
        (c) => c[1] == 0x3C && c[2] == 1,
      );
      final firstRead = fake.commands.indexWhere((c) => c[1] == 0x07);
      expect(release, lessThan(firstRead));
    },
  );

  test('read sector 1: read error status stops the read', () async {
    final fake = FakeStlink(idcode: 0x20016419, rwStatus: 0x14);
    final r = await UsbProgrammer(fake).readSector1(const Connection(), 'read');
    expect(r.step.ok, isFalse);
    expect(r.data, isNull);
    expect(
      r.step.output,
      contains(
        'Read memory at 0x08004000 failed (ST-LINK status 0x14: SWD DP wait)',
      ),
    );
    expect(fake.commands.last.sublist(0, 2), [0xF2, 0x21]);
  });

  test('read sector 1: other MCU is not read', () async {
    final fake = FakeStlink(idcode: 0x10000410);
    final r = await UsbProgrammer(fake).readSector1(const Connection(), 'read');
    expect(r.step.ok, isFalse);
    expect(r.step.output, contains('not a mainboard MCU'));
    expect(fake.commands.where((c) => c[1] == 0x07), isEmpty);
  });

  group('sector 1 write test (phase 6c-1)', () {
    final saved = <String, Uint8List>{};
    Future<String> save(String tag, Uint8List d) async {
      saved[tag] = Uint8List.fromList(d);
      return '/backups/$tag.bin';
    }

    test('erase, check 0xFF, write back, check, reset', () async {
      final fake = FakeStlink();
      final before = Uint8List.fromList(fake.flash);
      final r = await UsbProgrammer(
        fake,
        saveBackup: save,
      ).sector1WriteTest(const Connection());
      expect(r.ok, isTrue, reason: r.output);
      expect(fake.flash, before, reason: 'data of the board is the same');
      expect(fake.erased, [1]);
      expect(fake.locked, isTrue);
      expect(saved['before-write-test'], before.sublist(0x4000, 0x8000));
      for (final t in [
        'Backup          : /backups/before-write-test.bin',
        'Erase check     : all 16384 bytes are 0xFF',
        'Write check     : same as the backup',
        'Board           : reset, firmware starts',
      ]) {
        expect(r.output, contains(t));
      }
      final w = fake.writes;
      expect(w.first, (dhcsr, 0xA05F0003), reason: 'halt first');
      expect(
        w,
        containsAllInOrder([
          (flashKeyr, flashKey1),
          (flashKeyr, flashKey2),
          (flashCr, crPsizeX32 | crSer | (1 << 3) | crStrt),
          (flashCr, crPsizeX32 | crPg),
          (flashCr, crLock),
          (aircr, 0x05FA0004),
        ]),
      );
    });

    test('2 different reads: nothing is erased', () async {
      final fake = FakeStlink(unstableRead: true);
      final r = await UsbProgrammer(
        fake,
        saveBackup: save,
      ).sector1WriteTest(const Connection());
      expect(r.ok, isFalse);
      expect(r.output, contains('Nothing was erased'));
      expect(fake.erased, isEmpty);
    });

    test('low voltage: nothing is erased', () async {
      final fake = FakeStlink(adc1: 1700); // 2.55 V
      final r = await UsbProgrammer(
        fake,
        saveBackup: save,
      ).sector1WriteTest(const Connection());
      expect(r.ok, isFalse);
      expect(r.output, contains('Writing needs 2.7 V'));
      expect(fake.erased, isEmpty);
    });

    test('a bad write is found and written again', () async {
      final fake = FakeStlink(badWrites: 1);
      final before = Uint8List.fromList(fake.flash);
      final r = await UsbProgrammer(
        fake,
        saveBackup: save,
      ).sector1WriteTest(const Connection());
      expect(r.ok, isTrue, reason: r.output);
      expect(r.output, contains('FAIL  Write check failed at 0x08004064'));
      expect(fake.erased, [1, 1]);
      expect(fake.flash, before);
    });

    test('erase error twice: stop with the restore command', () async {
      final fake = FakeStlink(srError: 1 << 4);
      final r = await UsbProgrammer(
        fake,
        saveBackup: save,
      ).sector1WriteTest(const Connection());
      expect(r.ok, isFalse);
      expect(r.output, contains('WRPERR'));
      expect(r.output, contains('-w <backup .bin> 0x08004000'));
      expect(r.output, contains('/backups/before-write-test.bin'));
      expect(fake.locked, isTrue);
    });
  });

  group('flash the regions (phase 6c-2)', () {
    String hexFile(int addr, List<int> data) {
      String h(int v) => v.toRadixString(16).padLeft(2, '0').toUpperCase();
      String rec(int type, int a, List<int> d) {
        final b = [d.length, a >> 8, a & 0xFF, type, ...d];
        final sum = (0x100 - (b.fold<int>(0, (x, y) => x + y) & 0xFF)) & 0xFF;
        return ':${b.map(h).join()}${h(sum)}';
      }

      final lines = [
        rec(4, 0, [addr >> 24, (addr >> 16) & 0xFF]),
      ];
      for (var i = 0; i < data.length; i += 16) {
        final end = i + 16 < data.length ? i + 16 : data.length;
        lines.add(rec(0, (addr + i) & 0xFFFF, data.sublist(i, end)));
      }
      lines.add(':00000001FF');
      return '${lines.join('\n')}\n';
    }

    final boot = Region('Bootloader', 0x08000000, 0x4000);
    final bootData = List.generate(1001, (i) => (i * 3 + 1) & 0xFF);
    final files = <String, Uint8List>{
      '/f/V1.0_Bootloader_X.hex': Uint8List.fromList(
        hexFile(0x08000000, bootData).codeUnits,
      ),
    };

    test('erase, write, verify each region and sector 1, reset', () async {
      final fake = FakeStlink();
      final out = StringBuffer();
      final args = <List<String>>[];
      final s1 = Uint8List.fromList(List.generate(0x4000, (i) => i & 0x7F));
      final p = UsbProgrammer(
        fake,
        readFile: (path) => files[path],
        onCommand: args.add,
        onOutput: out.write,
      );
      final r = await p.flash(const Connection(), [
        (boot, '/f/V1.0_Bootloader_X.hex'),
      ], sector1: s1);
      expect(r.ok, isTrue, reason: r.output);
      expect(fake.erased, [0, 1]);
      expect(fake.flash.sublist(0, 1001), bootData);
      expect(fake.flash.sublist(1001, 1004), [0xFF, 0xFF, 0xFF]);
      expect(fake.flash.sublist(0x4000, 0x8000), s1);
      expect(fake.flash[0x8000], isNot(0xFF), reason: 'sector 2 not erased');
      expect(fake.locked, isTrue);
      expect(fake.writes.last, (aircr, 0x05FA0004));
      expect(
        args.single,
        containsAllInOrder(['-e', '0', '-w', '-v', '-e', '1']),
      );
      // The same step lines and bar lines as the CLI: the progress of the desktop Flasher works.
      final prog = RunProgress()..start(1 + 2 * 3, DateTime(2026));
      prog.command(args.single, DateTime(2026));
      var bars = 0;
      for (final l in out.toString().split('\n')) {
        if (prog.line(l, DateTime(2026))) bars++;
      }
      expect(bars, greaterThan(4));
      expect(prog.done, 6);
      expect(r.output, contains('Download verified successfully'));
      expect(r.output, contains('MCU Reset'));
    });

    test('a missing file: nothing is erased', () async {
      final fake = FakeStlink();
      final r = await UsbProgrammer(
        fake,
        readFile: (_) => null,
      ).flash(const Connection(), [(boot, '/f/none.hex')]);
      expect(r.ok, isFalse);
      expect(r.output, contains('Nothing was erased'));
      expect(fake.erased, isEmpty);
      expect(fake.commands, isEmpty, reason: 'the ST-LINK is not used');
    });

    test('a file outside the region: nothing is erased', () async {
      final fake = FakeStlink();
      final r =
          await UsbProgrammer(
            fake,
            readFile: (path) => files['/f/V1.0_Bootloader_X.hex'],
          ).flash(const Connection(), [
            (Region('Update', 0x08008000, 0x58000), '/f/V1.0_Update_X.hex'),
          ]);
      expect(r.ok, isFalse);
      expect(fake.erased, isEmpty);
    });

    test('verify error stops the flash', () async {
      final fake = FakeStlink(badWrites: 1);
      final r = await UsbProgrammer(
        fake,
        readFile: (path) => files[path],
      ).flash(const Connection(), [(boot, '/f/V1.0_Bootloader_X.hex')]);
      expect(r.ok, isFalse);
      expect(r.output, contains('Verify failed at 0x08000064'));
      expect(fake.locked, isTrue);
    });

    test('no reset, no verify', () async {
      final fake = FakeStlink();
      final r = await UsbProgrammer(fake, readFile: (path) => files[path])
          .flash(
            const Connection(),
            [(boot, '/f/V1.0_Bootloader_X.hex')],
            verify: false,
            reset: false,
          );
      expect(r.ok, isTrue, reason: r.output);
      expect(r.output, isNot(contains('verified')));
      expect(fake.writes.where((w) => w.$1 == aircr), isEmpty);
    });

    test('Erase Chip: mass erase', () async {
      final fake = FakeStlink();
      final r = await UsbProgrammer(fake).eraseAll(const Connection());
      expect(r.ok, isTrue, reason: r.output);
      expect(fake.erased, [-1]);
      expect(fake.flash.every((b) => b == 0xFF), isTrue);
      expect(fake.locked, isTrue);
    });

    test(
      'USB cable out during the write: first error, empty-board note',
      () async {
        final fake = FakeStlink(cutAfter: 30);
        final r = await UsbProgrammer(
          fake,
          readFile: (path) => files[path],
        ).flash(const Connection(), [(boot, '/f/V1.0_Bootloader_X.hex')]);
        expect(r.ok, isFalse);
        expect(
          r.output,
          contains('Error: The ST-LINK USB connection was lost'),
        );
        expect(
          r.output,
          contains('The flash was stopped after the erase started'),
        );
        expect(r.output, isNot(contains('no power')));
        expect('Error:'.allMatches(r.output).length, 2, reason: r.output);
      },
    );

    test('USB cable out before the erase: no empty-board note', () async {
      final r = await UsbProgrammer(
        FakeStlink(cutAfter: 5),
        readFile: (path) => files[path],
      ).flash(const Connection(), [(boot, '/f/V1.0_Bootloader_X.hex')]);
      expect(r.ok, isFalse);
      expect(r.output, contains('connection was lost'));
      expect(r.output, isNot(contains('erase started')));
    });

    test('board power off during the flash: power note', () async {
      final fake = FakeStlink(powerOffAfter: 25);
      final r = await UsbProgrammer(
        fake,
        readFile: (path) => files[path],
      ).flash(const Connection(), [(boot, '/f/V1.0_Bootloader_X.hex')]);
      expect(r.ok, isFalse);
      expect(r.output, contains('The board has no power now (0.00 V)'));
      expect(r.output, contains('erase started'));
    });

    test('SWD error with power on: SWD note, status name', () async {
      final fake = FakeStlink(srError: 0);
      final r = await UsbProgrammer(
        _SwdFailAfter(fake, 25),
        readFile: (path) => files[path],
      ).flash(const Connection(), [(boot, '/f/V1.0_Bootloader_X.hex')]);
      expect(r.ok, isFalse);
      expect(r.output, contains('(ST-LINK status 0x16: SWD DP error)'));
      expect(r.output, contains('The board does not answer on SWD'));
      expect(r.output, isNot(contains('no power')));
      expect(r.output, contains('erase started'));
    });

    test('power off during Erase Chip: power note', () async {
      final r = await UsbProgrammer(FakeStlink(powerOffAfter: 22))
          .eraseAll(const Connection());
      expect(r.ok, isFalse);
      expect(r.output, contains('no power now'));
    });

    test('flash again after a failure: OK', () async {
      final fake = FakeStlink(cutAfter: 30);
      final p = UsbProgrammer(fake, readFile: (path) => files[path]);
      expect(
        (await p.flash(const Connection(), [
          (boot, '/f/V1.0_Bootloader_X.hex'),
        ])).ok,
        isFalse,
      );
      final fake2 = FakeStlink(flash: fake.flash);
      final r = await UsbProgrammer(
        fake2,
        readFile: (path) => files[path],
      ).flash(const Connection(), [(boot, '/f/V1.0_Bootloader_X.hex')]);
      expect(r.ok, isTrue, reason: r.output);
      expect(fake2.flash.sublist(0, 1001), bootData);
    });

    test('bin file: written at the region start', () {
      final bin = Uint8List.fromList([
        ...[0x00, 0x00, 0x02, 0x20], // stack
        ...[0x89, 0x01, 0x06, 0x08], // reset vector in the region
        1, 2, 3,
      ]);
      final app = Region('Application', 0x08060000, 0xA0000);
      final b = flashBlocks(app, '/f/V1_Application_X.bin.spf', bin);
      expect(b.single.$1, 0x08060000);
      expect(b.single.$2, bin);
    });
  });
}

/// Fake ST-LINK whose debug register writes fail with SWD DP error after [after] commands
/// (the board power is off, but the ST-LINK still reads a voltage).
class _SwdFailAfter implements UsbTransport {
  _SwdFailAfter(this.fake, this.after);
  final FakeStlink fake;
  final int after;
  bool _fail = false;

  @override
  Future<void> write(Uint8List data) async {
    _fail =
        data.length == 16 &&
        data[0] == 0xF2 &&
        data[1] == 0x35 &&
        fake.commands.length >= after;
    await fake.write(data);
  }

  @override
  Future<Uint8List> read(int length) async {
    final r = await fake.read(length);
    if (_fail) return Uint8List.fromList([0x16, ...r.sublist(1)]);
    return r;
  }
}
