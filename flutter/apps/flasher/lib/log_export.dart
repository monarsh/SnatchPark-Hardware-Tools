/// Save Log and Copy Log: the full log as a .txt file or in the clipboard.
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

String _stamp() {
  final t = DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${t.year}${two(t.month)}${two(t.day)}-${two(t.hour)}${two(t.minute)}${two(t.second)}';
}

/// Write [lines] to `<folder>/Logs/flasher-log-<time>.txt`. Returns the path.
Future<String> saveLogFile(
  String folder,
  String header,
  List<String> lines,
) async {
  final sep = Platform.pathSeparator;
  final dir = Directory('$folder${sep}Logs');
  await dir.create(recursive: true);
  final f = File('${dir.path}${sep}flasher-log-${_stamp()}.txt');
  await f.writeAsString(
    '$header\nSaved: ${DateTime.now()}\n\n${lines.join('\n')}\n',
    flush: true,
  );
  return f.path;
}

/// Android: open the share menu for the log file (WhatsApp, Drive, e-mail, ...).
Future<void> shareLogFile(String path) => SharePlus.instance.share(
  ShareParams(
    files: [XFile(path, mimeType: 'text/plain')],
    subject: 'SnatchPark Flasher log',
  ),
);

Future<void> copyLog(List<String> lines) =>
    Clipboard.setData(ClipboardData(text: lines.join('\n')));
