/// OTA server (Configs API, Gated/ANPR and Baylock configs): Server Settings, Fetch from
/// Server, Push to Server. See CONFIGS_API.md in monarsh/Mainboard-OTA-Firmware.
///
/// - Sign-in: OTA portal user account (server v2.0.0-rc.11: no API keys). One session for each
///   Fetch or Push: sign in, the calls, sign out. The token stays in memory.
/// - Fetch: the table gets every config of its type on the server.
/// - Push: the table is compared with the server. New Mainboard IDs are added, changed values
///   are sent (only the changed fields). A changed Mainboard ID of a fetched row renames the
///   config. Nothing is deleted on the server.
library;

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snatchpark_core/snatchpark_core.dart';

import 'store.dart';
import 'ui_util.dart';
import 'workspace.dart';

const _urlKey = 'configs/url';
const _userKey = 'configs/user';
const _passwordKey = 'configs/password';
const _oldKey = 'configs/key'; // Configs API key, before v1.1.0-rc31

/// The HTTP transport (tests put a fake here).
ApiTransport? Function() apiTransportFactory = createApiTransport;

Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

/// User account dialog. [settings]: Server Settings (with the URL). Saves the values; the
/// password only with "Remember password". Returns the user name and password, or null.
Future<(String, String)?> _account(
  BuildContext context, {
  required bool settings,
}) async {
  final prefs = await _prefs;
  final url = TextEditingController(
    text: serverRoot(prefs.getString(_urlKey) ?? ''),
  );
  final user = TextEditingController(text: prefs.getString(_userKey) ?? '');
  final password = TextEditingController(
    text: prefs.getString(_passwordKey) ?? '',
  );
  var remember = password.text.isNotEmpty || user.text.isEmpty;
  if (!context.mounted) return null;
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (d, setState) => AlertDialog(
        title: Text(settings ? 'Server Settings' : 'Sign in to the OTA server'),
        content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (settings)
                TextField(
                  controller: url,
                  decoration: const InputDecoration(labelText: 'Server URL'),
                ),
              TextField(
                controller: user,
                autofocus: !settings && user.text.isEmpty,
                decoration: const InputDecoration(
                  labelText: 'User name',
                  helperText: 'OTA portal user (admin or operator)',
                ),
              ),
              TextField(
                controller: password,
                obscureText: true,
                autofocus: !settings && user.text.isNotEmpty,
                decoration: const InputDecoration(labelText: 'Password'),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: remember,
                onChanged: (v) => setState(() => remember = v ?? false),
                title: const Text('Remember password on this device'),
              ),
            ],
          ),
        ),
        actions: [
          if (settings)
            TextButton(
              onPressed: () => url.text = defaultFirmwareUrl,
              child: const Text('Default'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(d, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(d, true),
            child: Text(settings ? 'Save' : 'Sign in'),
          ),
        ],
      ),
    ),
  );
  if (ok != true) return null;
  if (settings) await prefs.setString(_urlKey, serverRoot(url.text));
  await prefs.setString(_userKey, user.text.trim());
  if (remember && password.text.isNotEmpty) {
    await prefs.setString(_passwordKey, password.text);
  } else {
    await prefs.remove(_passwordKey);
  }
  await prefs.remove(_oldKey);
  return (user.text.trim(), password.text);
}

/// Server Settings dialog: server URL, user name and password.
Future<void> serverSettings(BuildContext context) async {
  await _account(context, settings: true);
}

/// The API for [table] with a new session. No saved password: the sign-in dialog opens.
Future<(ConfigsApi, ServerSession)?> _api(
  BuildContext context,
  ConfigTable table,
) async {
  final http = apiTransportFactory();
  if (http == null) {
    showMessage(context, 'The OTA server is not available in the browser.');
    return null;
  }
  final prefs = await _prefs;
  var account = (
    prefs.getString(_userKey) ?? '',
    prefs.getString(_passwordKey) ?? '',
  );
  if (account.$1.isEmpty || account.$2.isEmpty) {
    if (!context.mounted) return null;
    final a = await _account(context, settings: false);
    if (a == null) return null;
    account = a;
  }
  if (account.$1.isEmpty || account.$2.isEmpty) return null;
  final session = ServerSession(
    http,
    root: prefs.getString(_urlKey) ?? '',
    user: account.$1,
    password: account.$2,
    userAgent: 'SnatchPark-Mainboard-Config-Generator',
  );
  return (
    ConfigsApi(session, base: session.root, schema: table.schema),
    session,
  );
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
  } on SignInError catch (e) {
    if (e.status == 401) await (await _prefs).remove(_passwordKey);
    return (null, e.message);
  } on ConfigsApiError catch (e) {
    return (null, e.message);
  } catch (e) {
    return (null, '$e');
  } finally {
    nav.pop();
  }
}

Future<void> fetchFromServer(BuildContext context, ConfigTable ws) async {
  final got = await _api(context, ws);
  if (got == null || !context.mounted) return;
  final (api, session) = got;
  final (server, error) = await _busy(
    context,
    'Fetching ${ws.schema.name} configs ...',
    () async {
      try {
        return await api.fetch();
      } finally {
        await session.signOut();
      }
    },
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
            '${ws.schema.name} configs from the server?\n\nTo keep the table, click Cancel, then Save CSV.',
      )) {
    return;
  }
  ws.setFromServer(server);
  if (context.mounted) {
    showMessage(
      context,
      'Fetched ${server.length} ${ws.schema.name} configs from the server.',
    );
  }
}

Future<void> pushToServer(BuildContext context, ConfigTable ws) async {
  final got = await _api(context, ws);
  if (got == null || !context.mounted) return;
  final (api, session) = got;
  try {
    await _push(context, ws, api, session);
  } finally {
    await session.signOut();
  }
}

Future<void> _push(
  BuildContext context,
  ConfigTable ws,
  ConfigsApi api,
  ServerSession session,
) async {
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
  final plan = planPush(ws.poles, server, ws.serverOrigin, ws.schema);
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
    'Send ${ws.schema.name} configs to ${api.base}:\n'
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
      } on SignInError catch (e) {
        failed.add('FAIL ${item.summary}: ${e.message}');
        break; // the next ones fail too
      } on ConfigsApiError catch (e) {
        failed.add('FAIL ${item.summary}: ${e.message}');
        if (e.status == 401 || e.status == 403 || e.status == 429) break;
      }
    }
  });
  await session.signOut(); // before the result dialog
  if (!context.mounted) return;
  await showLines(
    context,
    'Push to Server',
    '$done of ${plan.items.length} change(s) sent.',
    failed,
  );
}
