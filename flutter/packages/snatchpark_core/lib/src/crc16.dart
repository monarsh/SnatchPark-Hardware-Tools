/// CRC-16/MODBUS (poly 0xA001 reflected, init 0xFFFF). Same as the Python and bash tools.
int crc16Modbus(List<int> data) {
  var crc = 0xFFFF;
  for (final b in data) {
    crc ^= b & 0xFF;
    for (var k = 0; k < 8; k++) {
      crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xA001 : crc >> 1;
    }
  }
  return crc;
}
