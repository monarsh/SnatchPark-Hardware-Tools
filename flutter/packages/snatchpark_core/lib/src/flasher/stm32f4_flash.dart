/// STM32F4 flash erase and write over the ST-LINK/V2 (Android, phase 6c).
///
/// Same steps as the reference manual (RM0090, "Embedded Flash memory"):
/// unlock (FLASH_KEYR), wait BSY, clear the error flags, sector erase (SER + SNB + STRT),
/// program (PG, 32-bit words written over the debug port), check the error flags, lock.
/// Parallelism x32 (PSIZE = 2): needs VDD 2.7-3.6 V.
library;

import 'dart:typed_data';

import 'firmware_file.dart';
import 'flash_map.dart';
import 'stlink.dart';

const flashKeyr = 0x40023C04;
const flashSr = 0x40023C0C;
const flashCr = 0x40023C10;
const flashKey1 = 0x45670123;
const flashKey2 = 0xCDEF89AB;

const crPg = 1 << 0;
const crSer = 1 << 1;
const crMer = 1 << 2;
const crPsizeX32 = 2 << 8;
const crStrt = 1 << 16;
const crLock = 1 << 31;

const srBsy = 1 << 16;

/// Error flags of FLASH_SR (RDERR is on the STM32F42x/43x only).
const srErrors = <int, String>{
  1 << 1: 'OPERR (operation error)',
  1 << 4: 'WRPERR (write protection)',
  1 << 5: 'PGAERR (alignment)',
  1 << 6: 'PGPERR (parallelism)',
  1 << 7: 'PGSERR (sequence)',
  1 << 8: 'RDERR (read protection)',
};
const _srClear = 0x1F3; // EOP and all error flags (write 1 to clear)

/// Debug registers to stop the watchdogs while the core is halted.
const dbgmcuApb1Fz = 0xE0042008;
const dbgIwdgStop = 1 << 12;
const dbgWwdgStop = 1 << 11;
const aircr = 0xE000ED0C;

/// Time out of a mass erase (1 MB: max 32 s at x32 in the data sheet).
const massEraseTimeout = Duration(seconds: 60);

/// Bytes per program call (one progress step).
const flashWriteChunk = 16 * 1024;

/// Lowest target voltage for x32 programming.
const minWriteVolts = 2.7;

/// Time out of one sector erase (128 KB sectors: max 4 s at x32 in the data sheet).
const eraseTimeout = Duration(seconds: 10);

/// SNB value of a sector (1 MB single bank: the index; dual bank: 12-23 -> 16-27).
int sectorNumber(int index) => index < 12 ? index : index + 4;

class Stm32f4Flash {
  Stm32f4Flash(this.st, {this.poll = const Duration(milliseconds: 2)});
  final Stlink st;
  final Duration poll;

  /// Halt the core and stop the watchdogs (the firmware must not run while the flash changes).
  Future<void> halt() async {
    await st.write32(dhcsr, 0xA05F0003);
    await st.write32(
      dbgmcuApb1Fz,
      (await st.read32(dbgmcuApb1Fz)) | dbgIwdgStop | dbgWwdgStop,
    );
  }

  Future<void> unlock() async {
    if ((await st.read32(flashCr)) & crLock == 0) return;
    await st.write32(flashKeyr, flashKey1);
    await st.write32(flashKeyr, flashKey2);
    if ((await st.read32(flashCr)) & crLock != 0) {
      throw StlinkException(
        'Flash unlock failed (FLASH_CR is still locked). Reset the board and try again.',
      );
    }
  }

  Future<void> lock() => st.write32(flashCr, crLock);

  /// Wait until BSY is 0, then check the error flags.
  Future<void> _wait(String what, Duration timeout) async {
    final watch = Stopwatch()..start();
    while (true) {
      final sr = await st.read32(flashSr);
      if (sr & srBsy == 0) {
        final bad = [
          for (final e in srErrors.entries)
            if (sr & e.key != 0) e.value,
        ];
        if (bad.isNotEmpty) {
          throw StlinkException('$what failed: ${bad.join(', ')}.');
        }
        return;
      }
      if (watch.elapsed > timeout) {
        throw StlinkException('$what: time out (flash still busy).');
      }
      await Future<void>.delayed(poll);
    }
  }

  Future<void> _ready() async {
    await _wait('Flash busy', eraseTimeout);
    await st.write32(flashSr, _srClear);
  }

  /// Erase one sector (index 0-11). The flash must be unlocked.
  Future<void> eraseSector(int index) async {
    await _ready();
    final cr = crPsizeX32 | crSer | (sectorNumber(index) << 3);
    await st.write32(flashCr, cr);
    await st.write32(flashCr, cr | crStrt);
    await _wait('Erase of sector $index', eraseTimeout);
    await st.write32(flashCr, 0);
  }

  /// Erase all sectors of the flash (bank 1 = the full 1 MB of the mainboard MCUs).
  Future<void> massErase() async {
    await _ready();
    await st.write32(flashCr, crPsizeX32 | crMer);
    await st.write32(flashCr, crPsizeX32 | crMer | crStrt);
    await _wait('Mass erase', massEraseTimeout);
    await st.write32(flashCr, 0);
  }

  /// Write [data] at [address] (32-bit words; a short end is filled with 0xFF).
  /// The sectors must be erased and the flash unlocked.
  Future<void> program(int address, Uint8List data) async {
    if (address % 4 != 0) {
      throw StlinkException('Flash write must start on a 32-bit word.');
    }
    final n = (data.length + 3) & ~3;
    final words = Uint8List(n)
      ..fillRange(0, n, 0xFF)
      ..setRange(0, data.length, data);
    await _ready();
    await st.write32(flashCr, crPsizeX32 | crPg);
    try {
      await st.writeMemory(address, words);
      await _wait('Write at ${hex8(address)}', const Duration(seconds: 1));
    } finally {
      await st.write32(flashCr, 0);
    }
  }

  /// Release the core and reset the MCU (the firmware starts again).
  Future<void> resetAndRun() async {
    await st.write32(demcr, (await st.read32(demcr)) & ~1);
    await st.write32(dhcsr, 0xA05F0000);
    try {
      await st.write32(aircr, 0x05FA0004);
    } on StlinkException {
      // The reset can cut the answer of this write.
    }
  }
}

/// The blocks (address, bytes) to write for a firmware file in [region].
/// .bin: the file at the region start. .hex: each merged data range, with the start and the
/// end on 32-bit words (filled with 0xFF, the value of erased flash).
/// [FileError] if the file is bad or not inside the region.
List<(int, Uint8List)> flashBlocks(
  Region region,
  String path,
  Uint8List bytes,
) {
  checkFile(region, baseName(path), bytes);
  if (suffixOf(path).toLowerCase() == '.bin') return [(region.start, bytes)];
  final segs = hexSegments(bytes);
  return [
    for (final (s, e) in hexRanges(bytes))
      () {
        final start = s & ~3, end = (e + 3) & ~3;
        final img = Uint8List(end - start)..fillRange(0, end - start, 0xFF);
        for (final g in segs) {
          final a = g.address, b = g.address + g.data.length;
          if (b <= start || a >= end) continue;
          img.setRange(a - start, b - start, g.data);
        }
        return (start, img);
      }(),
  ];
}
