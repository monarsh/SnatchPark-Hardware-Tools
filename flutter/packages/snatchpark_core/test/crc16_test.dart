import 'dart:convert';

import 'package:snatchpark_core/snatchpark_core.dart';
import 'package:test/test.dart';

void main() {
  test('CRC-16/MODBUS check value', () {
    expect(crc16Modbus(ascii.encode('123456789')), 0x4B37);
  });
  test('empty data', () {
    expect(crc16Modbus(const []), 0xFFFF);
  });
}
