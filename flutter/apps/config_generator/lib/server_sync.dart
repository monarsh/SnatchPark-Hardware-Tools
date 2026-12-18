/// OTA server (Configs API, Gated/ANPR and Baylock configs): Server Settings, Fetch from
/// Server, Push to Server. See CONFIGS_API.md in monarsh/Mainboard-OTA-Firmware.
///
/// - Sign-in: OTA portal user account (server v2.0.0-rc.11: no API keys). Sign In and Sign Out
///   buttons; the session ([account]) stays until Sign Out or a 401 answer, also after a
///   restart (the token is saved in the app settings). Fetch and Push need a session.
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

/// The signed-in session (Sign In button), shared by both tabs. Kept until Sign Out or a 401
/// answer, also after a restart: the token is saved (user 2026-12-18: "there must be login and
/// logout button. logout if session gets 401" and "Closing the program not sign out").
class ServerAccount extends ChangeNotifier {
  ServerSession? _session;

  /// The reason of the last sign-out by the server (401), shown once.
  String notice = '';

  bool get signedIn => _session?.signedIn ?? false;
  String get user => signedIn ? _session!.user.trim() : '';
  ServerSession? get session => signedIn ? _session : null;

  static const _sessionKey = 'configs/session';
  static const _sessionUserKey = 'configs/sessionUser';
  static const _sessionUrlKey = 'configs/sessionUrl';

  /// At the start: the saved session of the last run (if the server URL is the same).
  Future<void> restore() async {
    final http = apiTransportFactory();
    if (http == null) return;
    final prefs = await _prefs;
    final token = prefs.getString(_sessionKey) ?? '';
    final root = serverRoot(prefs.getString(_urlKey) ?? '');
    if (token.isEmpty || prefs.getString(_sessionUrlKey) != root) return;
    _attach(
      ServerSession(
        http,
        root: root,
        user: prefs.getString(_sessionUserKey) ?? '',
        password: '',
        userAgent: 'SnatchPark-Mainboard-Config-Generator',
        token: token,
      ),
    );
    notifyListeners();
  }

  void _attach(ServerSession session) {
    session.onSignedOut = (reason) {
      if (!identical(_session, session)) return;
      _session = null;
      _forget();
      notice = 'Signed out: $reason';
      notifyListeners();
    };
    _session = session;
  }

  Future<void> _forget() async {
    final prefs = await _prefs;
    await prefs.remove(_sessionKey);
    await prefs.remove(_sessionUserKey);
    await prefs.remove(_sessionUrlKey);
  }

  /// Returns the error text, or null when signed in.
  Future<String?> signIn(
    ApiTransport http,
    String root,
    String user,
    String password,
  ) async {
    await signOut();
    final session = ServerSession(
      http,
      root: root,
      user: user,
      password: password,
      userAgent: 'SnatchPark-Mainboard-Config-Generator',
    );
    try {
      await session.signIn();
    } on SignInError catch (e) {
      return e.message;
    } on ConfigsApiError catch (e) {
      return e.message;
    }
    _attach(session);
    final prefs = await _prefs;
    await prefs.setString(_sessionKey, session.token!);
    await prefs.setString(_sessionUserKey, session.user.trim());
    await prefs.setString(_sessionUrlKey, session.root);
    notice = '';
    notifyListeners();
    return null;
  }

  /// Sign Out: POST /api/auth/logout (errors are ignored). The exit does not sign out.
  Future<void> signOut() async {
    final session = _session;
    if (session == null) return;
    _session = null;
    await _forget();
    notifyListeners();
    await session.signOut().timeout(
      const Duration(seconds: 10),
      onTimeout: () {},
    );
  }
}

final account = ServerAccount();

/// Sign In dialog: OTA portal user account. Saves the user name, and the password only with
/// "Remember password".
Future<void> signInDialog(BuildContext context) async {
  final http = apiTransportFactory();
  if (http == null) {
    showMessage(context, 'The OTA server is not available in the browser.');
    return;
  }
  final prefs = await _prefs;
  final root = serverRoot(prefs.getString(_urlKey) ?? '');
  final user = TextEditingController(text: prefs.getString(_userKey) ?? '');
  final password = TextEditingController(
    text: prefs.getString(_passwordKey) ?? '',
  );
  var remember = password.text.isNotEmpty;
  if (!context.mounted) return;
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (d, setState) => AlertDialog(
        title: const Text('Sign In'),
        content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Server: $root'),
              TextField(
                controller: user,
                autofocus: user.text.isEmpty,
                decoration: const InputDecoration(
                  labelText: 'User name',
                  helperText: 'OTA portal user (admin or operator)',
                ),
              ),
              TextField(
                controller: password,
                obscureText: true,
                autofocus: user.text.isNotEmpty,
                decoration: const InputDecoration(labelText: 'Password'),
                onSubmitted: (_) => Navigator.pop(d, true),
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
          TextButton(
            onPressed: () => Navigator.pop(d, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(d, true),
            child: const Text('Sign In'),
          ),
        ],
      ),
    ),
  );
  if (ok != true) return;
  if (user.text.trim().isEmpty || password.text.isEmpty) {
    if (context.mounted) {
      showMessage(context, 'Enter the user name and the password.');
    }
    return;
  }
  await prefs.setString(_userKey, user.text.trim());
  if (remember) {
    await prefs.setString(_passwordKey, password.text);
  } else {
    await prefs.remove(_passwordKey);
  }
  await prefs.remove(_oldKey);
  final error = await account.signIn(http, root, user.text, password.text);
  if (error != null) {
    if (error.contains('HTTP 401')) await prefs.remove(_passwordKey);
    if (context.mounted) await showLines(context, 'Sign In', error, []);
  } else if (context.mounted) {
    showMessage(context, 'Signed in as ${account.user}.');
  }
}

/// Server Settings dialog: the server URL. A changed URL signs out.
Future<void> serverSettings(BuildContext context) async {
  final prefs = await _prefs;
  final url = TextEditingController(
    text: serverRoot(prefs.getString(_urlKey) ?? ''),
  );
  if (!context.mounted) return;
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: const Text('Server Settings'),
      content: SizedBox(
        width: 520,
        child: TextField(
          controller: url,
          decoration: const InputDecoration(labelText: 'Server URL'),
        ),
      ),
      actions: [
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
          child: const Text('Save'),
        ),
      ],
    ),
  );
  if (ok != true) return;
  final root = serverRoot(url.text);
  if (root != serverRoot(prefs.getString(_urlKey) ?? '')) {
    await account.signOut();
  }
  await prefs.setString(_urlKey, root);
}

/// The API for [table] with the signed-in session, or null (not signed in).
ConfigsApi? _api(BuildContext context, ConfigTable table) {
  final session = account.session;
  if (session == null) {
    showMessage(context, 'Sign in first (Sign In button at the top).');
    return null;
  }
  return ConfigsApi(session, base: session.root, schema: table.schema);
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
  final api = _api(context, ws);
  if (api == null) return;
  final (server, error) = await _busy(
    context,
    'Fetching ${ws.schema.name} configs ...',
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
  final api = _api(context, ws);
  if (api == null) return;
  await _push(context, ws, api);
}

Future<void> _push(BuildContext context, ConfigTable ws, ConfigsApi api) async {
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
  if (!context.mounted) return;
  await showLines(
    context,
    'Push to Server',
    '$done of ${plan.items.length} change(s) sent.',
    failed,
  );
}
