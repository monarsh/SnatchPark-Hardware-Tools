/// OTA server (Configs API, Gated/ANPR configs): Server Settings, Fetch from Server,
/// Push to Server. See CONFIGS_API.md in monarsh/Mainboard-OTA-Firmware.
///
/// - Fetch: the table gets every config on the server.
/// - Push: the table is compared with the server. New Pole IDs are added, changed values are
///   sent (only the changed fields). A changed Pole ID of a fetched row renames the config.
///   Nothing is deleted on the server.
library;

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snatchpark_core/snatchpark_core.dart';

import 'store.dart';
import 'ui_util.dart';
import 'workspace.dart';

const _urlKey = 'configs/url';
const _keyKey = 'configs/key';

/// The HTTP transport (tests put a fake here).
ApiTransport? Function() apiTransportFactory = createApiTransport;

Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

/// Server Settings dialog: server URL and Configs API key (spc_...).
Future<void> serverSettings(BuildContext context) async {
  final prefs = await _prefs;
  final url = TextEditingController(
    text: prefs.getString(_urlKey) ?? defaultConfigsUrl,
  );
  final key = TextEditingController(text: prefs.getString(_keyKey) ?? '');
  if (!context.mounted) return;
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: const Text('Server Settings'),
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: url,
              decoration: const InputDecoration(labelText: 'Configs API URL'),
            ),
            TextField(
              controller: key,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Configs API key (spc_...)',
                helperText:
                    'OTA portal: Settings > Configs API > New Configs API key',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => url.text = defaultConfigsUrl,
          child: const Text('Default'),
        ),
        TextButton(onPressed: key.clear, child: const Text('Clear Key')),
        TextButton(
          onPressed: () => Navigator.pop(d, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(d, true),
          child: const Text('Save'),
        ),
      ],
    ),
  );
  if (ok != true) return;
  final k = key.text.trim();
  if (k.isNotEmpty && !k.startsWith('spc_')) {
    if (context.mounted) {
      showMessage(context, 'A Configs API key starts with spc_.');
    }
    return;
  }
  await prefs.setString(_urlKey, configsBase(url.text));
  if (k.isEmpty) {
    await prefs.remove(_keyKey);
  } else {
    await prefs.setString(_keyKey, k);
  }
}

/// The API with the saved key. No key: the settings dialog opens first.
Future<ConfigsApi?> _api(BuildContext context) async {
  final http = apiTransportFactory();
  if (http == null) {
    showMessage(context, 'The OTA server is not available in the browser.');
    return null;
  }
  var prefs = await _prefs;
  if ((prefs.getString(_keyKey) ?? '').isEmpty && context.mounted) {
    await serverSettings(context);
    prefs = await _prefs;
  }
  final key = prefs.getString(_keyKey) ?? '';
  if (key.isEmpty) return null;
  return ConfigsApi(http, key, base: prefs.getString(_urlKey) ?? '');
}

/// Run [work] with a "please wait" dialog. Errors come back as text.
Future<(T?, String?)> _busy<T>(
  BuildContext context,
  String text,
  Future<T> Function() work,
) async {
  final nav = Navigator.of(context);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => AlertDialog(
      content: Row(
        children: [
          const SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(strokeWidth: 3),
          ),
          const SizedBox(width: 16),
          Expanded(child: Text(text)),
        ],
      ),
    ),
  );
  try {
    return (await work(), null);
  } on ConfigsApiError catch (e) {
    if (e.status == 401) await (await _prefs).remove(_keyKey);
    return (null, e.message);
  } catch (e) {
    return (null, '$e');
  } finally {
    nav.pop();
  }
}

Future<void> fetchFromServer(BuildContext context, Workspace ws) async {
  final api = await _api(context);
  if (api == null || !context.mounted) return;
  final (server, error) = await _busy(
    context,
    'Fetching configs ...',
    api.fetch,
  );
  if (!context.mounted) return;
  if (server == null) {
    await showLines(context, 'Fetch from Server', 'Fetch failed: $error', []);
    return;
  }
  if (ws.poles.isNotEmpty &&
      !await confirm(
        context,
        'Fetch from Server',
        'Replace the table (${ws.poles.length} mainboards) with the ${server.length} '
            'configs from the server?\n\nTo keep the table, click Cancel, then Save CSV.',
      )) {
    return;
  }
  ws.setFromServer(server);
  if (context.mounted) {
    showMessage(context, 'Fetched ${server.length} configs from the server.');
  }
}

Future<void> pushToServer(BuildContext context, Workspace ws) async {
  final api = await _api(context);
  if (api == null || !context.mounted) return;
  final (server, error) = await _busy(
    context,
    'Reading the server configs ...',
    api.fetch,
  );
  if (!context.mounted) return;
  if (server == null) {
    await showLines(context, 'Push to Server', 'Push failed: $error', []);
    return;
  }
  final plan = planPush(ws.poles, server, ws.serverOrigin);
  if (plan.problems.isNotEmpty) {
    await showLines(
      context,
      'Push to Server',
      'Nothing was sent. Fix these rows first:',
      plan.problems,
    );
    return;
  }
  final stay = plan.serverOnly.isEmpty
      ? ''
      : '\n\n${plan.serverOnly.length} config(s) are on the server but not in the '
            'table. They stay on the server (nothing is deleted).';
  if (plan.items.isEmpty) {
    await showLines(
      context,
      'Push to Server',
      'Nothing to push: the server has the same values.$stay',
      [],
    );
    return;
  }
  final adds = plan.items.where((i) => i.isAdd).length;
  if (!await confirmLines(
    context,
    'Push to Server',
    'Send to ${api.base}:\n'
        '$adds new config(s), ${plan.items.length - adds} change(s).$stay',
    [for (final i in plan.items) i.summary],
  )) {
    return;
  }
  if (!context.mounted) return;
  final failed = <String>[];
  var done = 0;
  await _busy(context, 'Pushing ${plan.items.length} config(s) ...', () async {
    for (final item in plan.items) {
      try {
        await api.push(item);
        final row = ws.rowOf(item.id);
        if (row != null) ws.markPushed(row, item.id);
        done++;
      } on ConfigsApiError catch (e) {
        failed.add('FAIL ${item.summary}: ${e.message}');
        if (e.status == 401 || e.status == 429) break; // the next ones fail too
      }
    }
  });
  if (!context.mounted) return;
  await showLines(
    context,
    'Push to Server',
    '$done of ${plan.items.length} change(s) sent.',
    failed,
  );
}
