/// Encrypted firmware store: downloaded firmware and config files, in a hidden folder.
///
/// Same format, key and folder as the PySide6 Flasher (`firmware_store.py`).
/// Each file is `<name>.spf`: "SPF1" + nonce (12 bytes) + AES-256-GCM ciphertext + tag (16 bytes).
/// The associated data is "SPF1" + the file name (UTF-8), so a renamed file does not open.
/// Key = SHA-256("SnatchPark-Flasher-store-v1" 0 secret 0 machine-ID). The secret comes from the
/// CI secret FIRMWARE_STORE_KEY (`--dart-define`), "dev" in a local build. The folder and the
/// machine ID are in `flasher_io.dart` (dart:io).
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:pointycastle/export.dart';

const storeExt = '.spf';
const storeSecret = String.fromEnvironment(
  'FIRMWARE_STORE_KEY',
  defaultValue: 'dev',
);
final _magic = ascii.encode('SPF1');

class StoreError implements Exception {
  StoreError(this.message);
  final String message;
  @override
  String toString() => message;
}

bool isStoreFile(String path) => path.toLowerCase().endsWith(storeExt);

Uint8List makeStoreKey(String secret, String machineId) => Uint8List.fromList(
  sha256.convert([
    ...ascii.encode('SnatchPark-Flasher-store-v1'),
    0,
    ...utf8.encode(secret),
    0,
    ...utf8.encode(machineId),
  ]).bytes,
);

// ---- AES-256-GCM (96-bit nonce, 128-bit tag) ----
// Own GCM: the pointycastle GCMBlockCipher GHASH is slow (about 1 MB/s). This one uses the
// 4-bit table method (64-bit ints, native platforms only) and the pointycastle AES block.

const _last4 = [
  0x0000, 0x1c20, 0x3840, 0x2460, 0x7080, 0x6ca0, 0x48c0, 0x54e0, //
  0xe100, 0xfd20, 0xd940, 0xc560, 0x9180, 0x8da0, 0xa9c0, 0xb5e0,
];

class _Ghash {
  _Ghash(Uint8List h) {
    var vh = _be64(h, 0), vl = _be64(h, 8);
    hh[8] = vh;
    hl[8] = vl;
    for (var i = 4; i > 0; i >>= 1) {
      final t = (vl & 1) != 0 ? 0xe1 << 56 : 0;
      vl = (vh << 63) | (vl >>> 1);
      vh = (vh >>> 1) ^ t;
      hh[i] = vh;
      hl[i] = vl;
    }
    for (var i = 2; i <= 8; i *= 2) {
      for (var j = 1; j < i; j++) {
        hh[i + j] = hh[i] ^ hh[j];
        hl[i + j] = hl[i] ^ hl[j];
      }
    }
  }

  final hh = List<int>.filled(16, 0), hl = List<int>.filled(16, 0);
  int zh = 0, zl = 0;
  final _x = Uint8List(16);

  /// Y = (Y xor block) * H. [n]: bytes of [b] from [off] (a short last block is padded with 0).
  void update(Uint8List b, int off, int n) {
    final x = _x;
    for (var i = 0; i < 16; i++) {
      x[i] = (i < 8 ? (zh >>> (56 - 8 * i)) : (zl >>> (120 - 8 * i))) & 0xff;
    }
    for (var i = 0; i < n; i++) {
      x[i] ^= b[off + i];
    }
    var lo = x[15] & 0xf;
    var h = hh[lo], l = hl[lo];
    for (var i = 15; i >= 0; i--) {
      lo = x[i] & 0xf;
      final hi = x[i] >> 4;
      if (i != 15) {
        final rem = l & 0xf;
        l = (h << 60) | (l >>> 4);
        h = (h >>> 4) ^ (_last4[rem] << 48);
        h ^= hh[lo];
        l ^= hl[lo];
      }
      final rem = l & 0xf;
      l = (h << 60) | (l >>> 4);
      h = (h >>> 4) ^ (_last4[rem] << 48);
      h ^= hh[hi];
      l ^= hl[hi];
    }
    zh = h;
    zl = l;
  }

  void all(Uint8List b) {
    for (var i = 0; i < b.length; i += 16) {
      update(b, i, b.length - i < 16 ? b.length - i : 16);
    }
  }

  Uint8List digest(int aadLen, int ctLen) {
    final len = Uint8List(16);
    _put64(len, 0, aadLen * 8);
    _put64(len, 8, ctLen * 8);
    update(len, 0, 16);
    final out = Uint8List(16);
    _put64(out, 0, zh);
    _put64(out, 8, zl);
    return out;
  }
}

int _be64(Uint8List b, int o) {
  var v = 0;
  for (var i = 0; i < 8; i++) {
    v = (v << 8) | b[o + i];
  }
  return v;
}

void _put64(Uint8List b, int o, int v) {
  for (var i = 0; i < 8; i++) {
    b[o + i] = (v >>> (56 - 8 * i)) & 0xff;
  }
}

/// AES-256-GCM. Encrypt: returns ciphertext + tag. Decrypt: [input] = ciphertext + tag,
/// returns the plain data, or throws [InvalidCipherTextException] if the tag is wrong.
Uint8List _gcm(
  bool encrypt,
  List<int> key,
  List<int> nonce,
  String name,
  Uint8List input,
) {
  if (key.length != 32 || nonce.length != 12) {
    throw ArgumentError('bad key or nonce length');
  }
  final aes = AESEngine()..init(true, KeyParameter(Uint8List.fromList(key)));
  final h = Uint8List(16);
  aes.processBlock(Uint8List(16), 0, h, 0);
  final g = _Ghash(h);
  final aad = Uint8List.fromList([..._magic, ...utf8.encode(name)]);
  g.all(aad);
  final n = encrypt ? input.length : input.length - 16;
  if (n < 0) throw InvalidCipherTextException('data too short');
  final data = Uint8List.sublistView(input, 0, n);
  if (!encrypt) g.all(data);
  final out = Uint8List(n);
  final ctr = Uint8List(16)..setRange(0, 12, nonce);
  final ks = Uint8List(16);
  var counter = 2;
  for (var i = 0; i < n; i += 16) {
    ctr[12] = (counter >>> 24) & 0xff;
    ctr[13] = (counter >>> 16) & 0xff;
    ctr[14] = (counter >>> 8) & 0xff;
    ctr[15] = counter & 0xff;
    counter = (counter + 1) & 0xffffffff;
    aes.processBlock(ctr, 0, ks, 0);
    final m = n - i < 16 ? n - i : 16;
    for (var j = 0; j < m; j++) {
      out[i + j] = data[i + j] ^ ks[j];
    }
  }
  if (encrypt) g.all(out);
  final s = g.digest(aad.length, n);
  ctr
    ..[12] = 0
    ..[13] = 0
    ..[14] = 0
    ..[15] = 1;
  aes.processBlock(ctr, 0, ks, 0);
  for (var j = 0; j < 16; j++) {
    s[j] ^= ks[j];
  }
  if (encrypt) {
    return (BytesBuilder(copy: false)
          ..add(out)
          ..add(s))
        .takeBytes();
  }
  var diff = 0;
  for (var j = 0; j < 16; j++) {
    diff |= s[j] ^ input[n + j];
  }
  if (diff != 0) throw InvalidCipherTextException('tag mismatch');
  return out;
}

final _random = Random.secure();

/// The .spf bytes of [data] for the file [name] (the plain name, without .spf).
Uint8List storeEncrypt(
  String name,
  List<int> data,
  List<int> key, {
  List<int>? nonce,
}) {
  final n = nonce ?? List.generate(12, (_) => _random.nextInt(256));
  final ct = _gcm(true, key, n, name, Uint8List.fromList(data));
  return (BytesBuilder(copy: false)
        ..add(_magic)
        ..add(n)
        ..add(ct))
      .takeBytes();
}

/// The data of a .spf file. [StoreError] if it is not a store file or does not open with [key].
Uint8List storeDecrypt(String name, List<int> blob, List<int> key) {
  if (blob.length < 4 + 12 + 16 ||
      !List.generate(4, (i) => blob[i] == _magic[i]).every((b) => b)) {
    throw StoreError('$name: not a SnatchPark store file');
  }
  try {
    return _gcm(
      false,
      key,
      blob.sublist(4, 16),
      name,
      Uint8List.sublistView(Uint8List.fromList(blob), 16),
    );
  } on InvalidCipherTextException {
    throw StoreError(
      '$name: cannot open (made on another PC or by another build). '
      'Download the firmwares again.',
    );
  } on ArgumentError {
    throw StoreError('$name: cannot open. Download the firmwares again.');
  }
}
