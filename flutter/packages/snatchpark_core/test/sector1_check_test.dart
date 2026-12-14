// Config check of a sector 1 read (a bad config can be a bad read).
import 'dart:typed_data';

import 'package:snatchpark_core/snatchpark_core.dart';
import 'package:test/test.dart';

Uint8List sectorWith(List<int> text, {int at = 0}) {
  final s = Uint8List(sector1.size)..fillRange(0, sector1.size, 0xFF);
  final crc = crc16Modbus(text);
  s.setRange(at, at + 4 + text.length, [
    crc & 0xFF,
    crc >> 8,
    text.length & 0xFF,
    text.length >> 8,
    ...text,
  ]);
  return s;
}

void main() {
  final text = 'LANGUAGE=en\nID=2007\nSERVER=gate.snatchpark.com\n'.codeUnits;

  test('good config', () {
    expect(sector1ConfigProblem(sectorWith(text)), isNull);
  });

  test('empty sector: no config is good', () {
    final s = Uint8List(sector1.size)..fillRange(0, sector1.size, 0xFF);
    expect(sector1ConfigProblem(s), isNull);
  });

  test('lost bytes (as the CLI read on the user PC): CRC is bad', () {
    final s = sectorWith(text);
    final i = 4 + text.indexOf('g'.codeUnitAt(0));
    s.setRange(i, s.length - 4, s.sublist(i + 4)); // 4 bytes lost
    expect(sector1ConfigProblem(s), startsWith('config CRC is 0x'));
  });

  test('size too big for the area', () {
    final s = sectorWith(text)..setRange(2, 4, [0xFF, 0x0F]);
    expect(
      sector1ConfigProblem(s),
      'config size 4095 does not fit the config area (4092 bytes)',
    );
  });

  test('config at another address', () {
    final s = sectorWith(text, at: 0x1018);
    expect(sector1ConfigProblem(s, 0x0800501C), isNull);
    expect(sector1ConfigProblem(s), isNull); // default address is empty
  });
}
