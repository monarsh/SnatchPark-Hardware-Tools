/// Android USB transport for the ST-LINK/V2 (MainActivity.kt, channel "snatchpark/usb").
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:snatchpark_core/snatchpark_core.dart';

class AndroidUsb implements UsbTransport {
  static const _channel = MethodChannel('snatchpark/usb');

  /// Open the first ST-LINK/V2. Android asks the user for USB permission the first time.
  Future<void> open() async {
    try {
      await _channel.invokeMethod<void>('open', {
        'vid': stlinkV2Vid,
        'pid': stlinkV2Pid,
      });
    } on PlatformException catch (e) {
      throw _error(e);
    }
  }

  /// App files folder (Android/data/com.snatchpark.flasher/files): sector 1 backups.
  static Future<String> filesDir() async =>
      (await _channel.invokeMethod<String>('filesDir'))!;

  /// ID of this phone (ANDROID_ID): the machine ID of the firmware store key.
  static Future<String> deviceId() async =>
      (await _channel.invokeMethod<String>('deviceId')) ?? '';

  Future<void> close() => _channel.invokeMethod<void>('close');

  @override
  Future<void> write(Uint8List data) async {
    try {
      await _channel.invokeMethod<int>('write', {'data': data});
    } on PlatformException catch (e) {
      throw _error(e);
    }
  }

  @override
  Future<Uint8List> read(int length) async {
    try {
      final r = await _channel.invokeMethod<Uint8List>('read', {
        'length': length,
        'timeout': 2000,
      });
      return r ?? Uint8List(0);
    } on PlatformException catch (e) {
      throw _error(e);
    }
  }
}

StlinkException _error(PlatformException e) => switch (e.code) {
  'usb_gone' || 'not_open' => StlinkUsbLost(),
  'usb_error' => StlinkException(
    '${e.message ?? e.code}. Check the USB OTG cable and the ST-LINK.',
  ),
  _ => StlinkException(e.message ?? e.code),
};

String _timeStamp() {
  final t = DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${t.year}${two(t.month)}${two(t.day)}-${two(t.hour)}${two(t.minute)}${two(t.second)}';
}

/// Save a sector 1 backup in the app files folder, as the desktop Flasher names it.
Future<String> saveAndroidBackup(String tag, Uint8List data) async {
  final dir = Directory(
    '${await AndroidUsb.filesDir()}${Platform.pathSeparator}backups',
  );
  await dir.create(recursive: true);
  final f = File(
    '${dir.path}${Platform.pathSeparator}sector1-${_timeStamp()}-$tag.bin',
  );
  await f.writeAsBytes(data, flush: true);
  return f.path;
}

/// [UsbProgrammer] that opens the Android USB device before each step and closes it after.
class AndroidProgrammer extends UsbProgrammer {
  AndroidProgrammer() : super(AndroidUsb(), saveBackup: saveAndroidBackup);

  AndroidUsb get _usb => usb as AndroidUsb;

  Future<T> _open<T>(Future<T> Function() step, T Function(String) fail) async {
    try {
      await _usb.open();
    } on StlinkException catch (e) {
      return fail('Error: ${e.message}\n');
    }
    try {
      return await step();
    } finally {
      try {
        await _usb.close();
      } on Exception {
        // The ST-LINK is gone: nothing to close.
      }
    }
  }

  @override
  Future<StepResult> connect(Connection c) =>
      _open(() => super.connect(c), (e) => StepResult(false, e));

  @override
  Future<StepResult> eraseAll(Connection c) =>
      _open(() => super.eraseAll(c), (e) => StepResult(false, e));

  @override
  Future<StepResult> flash(
    Connection c,
    List<(Region, String)> jobs, {
    Uint8List? sector1,
    bool verify = true,
    bool reset = true,
  }) => _open(
    () => super.flash(c, jobs, sector1: sector1, verify: verify, reset: reset),
    (e) => StepResult(false, e),
  );

  @override
  Future<StepResult> sector1WriteTest(Connection c) =>
      _open(() => super.sector1WriteTest(c), (e) => StepResult(false, e));

  @override
  Future<Sector1Read> readSector1(Connection c, String tag) => _open(
    () => super.readSector1(c, tag),
    (e) => Sector1Read(StepResult(false, e), null, ''),
  );
}
