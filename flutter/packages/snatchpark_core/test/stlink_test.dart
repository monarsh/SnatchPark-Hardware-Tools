// ST-LINK/V2 protocol (phase 6a) against a fake ST-LINK.
import 'dart:typed_data';

import 'package:snatchpark_core/snatchpark_core.dart';
import 'package:test/test.dart';

Uint8List _le32(int v) => Uint8List.fromList([
  v & 0xFF,
  (v >> 8) & 0xFF,
  (v >> 16) & 0xFF,
  (v >> 24) & 0xFF,
]);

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
  });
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
        ..._le32(
          (c[2] | (c[3] << 8) | (c[4] << 16) | (c[5] << 24)) == dbgmcuIdcode
              ? idcode
              : flashWord,
        ),
      ]),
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

  test('read, erase and write are not ready yet', () async {
    final p = UsbProgrammer(FakeStlink());
    expect((await p.eraseAll(const Connection())).ok, isFalse);
    expect((await p.readSector1(const Connection(), 'read')).data, isNull);
  });
}
