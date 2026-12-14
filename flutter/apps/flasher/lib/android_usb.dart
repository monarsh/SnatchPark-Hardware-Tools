/// Android USB transport for the ST-LINK/V2 (MainActivity.kt, channel "snatchpark/usb").
library;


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
      throw StlinkException(e.message ?? e.code);
    }
  }

  Future<void> close() => _channel.invokeMethod<void>('close');

  @override
  Future<void> write(Uint8List data) async {
    try {
      await _channel.invokeMethod<int>('write', {'data': data});
    } on PlatformException catch (e) {
      throw StlinkException(e.message ?? e.code);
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
      throw StlinkException(e.message ?? e.code);
    }
  }
}

/// [UsbProgrammer] that opens the Android USB device before each step and closes it after.
class AndroidProgrammer extends UsbProgrammer {
  AndroidProgrammer() : super(AndroidUsb());

  AndroidUsb get _usb => usb as AndroidUsb;

  @override
  Future<StepResult> connect(Connection c) async {
    try {
      await _usb.open();
    } on StlinkException catch (e) {
      return StepResult(false, 'Error: ${e.message}\n');
    }
    try {
      return await super.connect(c);
    } finally {
      await _usb.close();
    }
  }
}
