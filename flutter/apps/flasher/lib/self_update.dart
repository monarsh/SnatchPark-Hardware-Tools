/// App self-update at each start (user 2026-12-18: "config generator and flasher have self
/// update everytime both run. get new update from OTA Tool page"). The same file is in the
/// Flasher and the Config Generator.
///
/// After the session is there (a saved session at the start, or Sign In), the app asks the OTA
/// server for a newer installer of its platform (`/api/flasher/update` or
/// `/api/configs-api/update`). If there is one, a dialog offers it. Update downloads it
/// (SHA-256 checked), then:
/// - Windows, Linux, macOS: the program ends, a script copies the new files over the program
///   folder (user files stay) and starts the new version.
/// - Android: the package installer opens the APK.
library;

import 'dart:io';

import 'package:flutter/services.dart' show MethodChannel;
import 'package:material_ui/material_ui.dart';
import 'package:snatchpark_core/app_update_io.dart';
import 'package:snatchpark_core/snatchpark_core.dart';

const _channel = MethodChannel('snatchpark/update');

/// Once per run: the check is done (or the app is not a release build).
bool updateChecked = false;

/// Check for a newer version and offer it. [app]: `flasher` or `configs`. [current]: the
/// version of this build (APP_VERSION); a dev build does not check. [log]: one line for the
/// result (Flasher log); errors do not stop the program.
Future<void> selfUpdate(
  BuildContext context, {
  required ServerSession session,
  required String app,
  required String current,
  void Function(String line)? log,
}) async {
  if (updateChecked) return;
  final platform = updatePlatform();
  if (platform == null || !RegExp(r'^\d+\.\d+\.\d+').hasMatch(current)) {
    updateChecked = true;
    return;
  }
  updateChecked = true;
  AppUpdate? u;
  try {
    u = await checkAppUpdate(
      session,
      root: session.root,
      app: app,
      platform: platform,
      current: current,
      variant: app == 'flasher' && platform == 'macos' ? macVariant() : '',
    );
  } on SignInError catch (e) {
    log?.call('Update check: ${e.message}');
    return;
  } on AppUpdateError catch (e) {
    log?.call('Update check: ${e.message}');
    return;
  } catch (e) {
    log?.call('Update check failed: $e');
    return;
  }
  if (u == null) {
    log?.call('Update check: v$current is the newest version.');
    return;
  }
  final update = u;
  log?.call('Update check: v${update.version} is available (now v$current).');
  if (!context.mounted) return;
  final desktop = platform != 'android';
  if (desktop && !canInstallTo(installFolder(Platform.resolvedExecutable))) {
    await _message(
      context,
      'Update v${update.version}',
      'Version v${update.version} is available (now v$current).\n\n'
          'The program folder cannot be written, so the update cannot be installed here. '
          'Download the new version from the Tools page of the OTA portal.',
    );
    return;
  }
  final mb = (update.fileSize / 1e6).toStringAsFixed(1);
  final yes = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: const Text('Update available'),
      content: Text(
        'Version v${update.version} is available (now v$current, $mb MB).\n\n'
        '${desktop ? 'Update downloads it, closes the program, installs it and starts the new version.' : 'Update downloads it and opens the Android installer.'}',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(d, false),
          child: const Text('Later'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(d, true),
          child: const Text('Update'),
        ),
      ],
    ),
  );
  if (yes != true || !context.mounted) return;

  final progress = ValueNotifier<double?>(null);
  final nav = Navigator.of(context);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => AlertDialog(
      title: Text('Downloading v${update.version}'),
      content: ValueListenableBuilder<double?>(
        valueListenable: progress,
        builder: (_, v, _) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LinearProgressIndicator(value: v),
            const SizedBox(height: 8),
            Text(v == null ? '' : '${(v * 100).round()} %'),
          ],
        ),
      ),
    ),
  );
  String? error;
  File? file;
  try {
    final dir = desktop
        ? Directory(
            '${Directory.systemTemp.path}${Platform.pathSeparator}snatchpark-update',
          )
        : Directory(
            '${await _channel.invokeMethod<String>('cacheDir')}/updates',
          );
    if (dir.existsSync()) dir.deleteSync(recursive: true);
    file = await downloadUpdate(
      session,
      update,
      dir,
      progress: (got, total) => progress.value = total > 0 ? got / total : null,
    );
    if (desktop) {
      await installDesktopUpdate(
        file,
        exe: Platform.resolvedExecutable,
        version: update.version,
      );
    }
  } on AppUpdateError catch (e) {
    error = e.message;
  } catch (e) {
    error = '$e';
  }
  nav.pop();
  if (error != null) {
    log?.call('FAIL  Update: $error');
    if (context.mounted) {
      await _message(context, 'Update failed', error);
    }
    return;
  }
  if (desktop) {
    log?.call('Update: the program closes and starts v${update.version}.');
    exit(0); // the install script waits for this program to end
  }
  try {
    await _channel.invokeMethod('installApk', {'path': file!.path});
  } catch (e) {
    log?.call('FAIL  Update: cannot open the installer: $e');
    if (context.mounted) {
      await _message(context, 'Update failed', 'Cannot open the installer: $e');
    }
  }
}

Future<void> _message(BuildContext context, String title, String text) =>
    showDialog<void>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(d),
            child: const Text('OK'),
          ),
        ],
      ),
    );
