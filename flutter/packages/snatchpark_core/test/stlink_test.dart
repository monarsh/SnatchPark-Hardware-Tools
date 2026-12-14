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
    Uint8List? flash,
  }) : flash = flash ?? _pattern();
  final int rwStatus;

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

  @override
  Future<void> write(Uint8List data) async {
    expect(data.length, 16);
    final c = data.toList();
    commands.add(c);
    _pending = switch ((c[0], c[1])) {
      (0xF1, _) => Uint8List.fromList([
        0x20 | (jtag >> 2),
        ((jtag & 3) << 6) | 7,
        0x83, 0x04, 0x48, 0x37, // VID 0x0483, PID 0x3748 (little endian)
      ]),
      (0xF5, _) => Uint8List.fromList([mode, 0]),
      (0xF7, _) => Uint8List.fromList([..._le32(adc0), ..._le32(adc1)]),
      (0xF2, 0x43) => Uint8List.fromList([0x80, 0]),
      (0xF2, 0x3C) => Uint8List.fromList([0x80, 0]),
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
          _ => flashWord,
        }),
      ]),
      (0xF2, 0x35) => () {
        writes.add((_addr(c, 2), _addr(c, 6)));
        return Uint8List.fromList([0x80, 0]);
      }(),
      (0xF2, 0x07) => () {
        final off = _addr(c, 2) - 0x08000000;
        final n = c[6] | (c[7] << 8);
        return Uint8List.sublistView(flash, off, off + n);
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
    expect(r.device.flashSize, '2 MBytes');
    expect(r.output, contains('SWD frequency   : 1800 KHz'));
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
      contains('Read memory at 0x08004000 failed (ST-LINK status 0x14)'),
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

  test('erase and write are not ready yet', () async {
    final p = UsbProgrammer(FakeStlink());
    expect((await p.eraseAll(const Connection())).ok, isFalse);
  });
}
