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

GCMBlockCipher _gcm(
  bool forEncrypt,
  List<int> key,
  List<int> nonce,
  String name,
) => GCMBlockCipher(AESEngine())
  ..init(
    forEncrypt,
    AEADParameters(
      KeyParameter(Uint8List.fromList(key)),
      128,
      Uint8List.fromList(nonce),
      Uint8List.fromList([..._magic, ...utf8.encode(name)]),
    ),
  );

final _random = Random.secure();

/// The .spf bytes of [data] for the file [name] (the plain name, without .spf).
Uint8List storeEncrypt(
  String name,
  List<int> data,
  List<int> key, {
  List<int>? nonce,
}) {
  final n = nonce ?? List.generate(12, (_) => _random.nextInt(256));
  final ct = _gcm(true, key, n, name).process(Uint8List.fromList(data));
  return Uint8List.fromList([..._magic, ...n, ...ct]);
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
    ).process(Uint8List.fromList(blob.sublist(16)));
  } on InvalidCipherTextException {
    throw StoreError(
      '$name: cannot open (made on another PC or by another build). '
      'Download the firmwares again.',
    );
  } on ArgumentError {
    throw StoreError('$name: cannot open. Download the firmwares again.');
  }
}
