/// OTA server (Configs API, Gated/ANPR and Baylock configs): Server Settings, Sign In, and the
/// sync of the tables ([TableSync]). See CONFIGS_API.md in monarsh/Mainboard-OTA-Firmware.
///
/// - Sign-in: OTA portal user account (server v2.0.0-rc.11: no API keys). Sign In and Sign Out
///   buttons; the session ([account]) stays until Sign Out or a 401 answer, also after a
///   restart (the token is saved in the app settings). The sync needs a session.
library;

import 'dart:async';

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

  /// The display name of the signed-in user (else the email).
  String get user => signedIn ? _session!.name : '';
  ServerSession? get session => signedIn ? _session : null;

  static const _sessionKey = 'configs/session';
  static const _sessionUserKey = 'configs/sessionUser';
  static const _sessionUrlKey = 'configs/sessionUrl';
  static const _sessionAppKey = 'configs/sessionApp';

  /// The server app of the session (server v2.0.0-rc.13: one session per user and app).
  static const serverApp = 'configs';

  /// At the start: the saved session of the last run (if the server URL is the same).
  Future<void> restore() async {
    final http = apiTransportFactory();
    if (http == null) return;
    final prefs = await _prefs;
    final token = prefs.getString(_sessionKey) ?? '';
    final root = serverRoot(prefs.getString(_urlKey) ?? '');
    // A saved session of v1.1.0-rc37/rc38 is a web page session: sign in again.
    if (token.isEmpty ||
        prefs.getString(_sessionUrlKey) != root ||
        prefs.getString(_sessionAppKey) != serverApp) {
      return;
    }
    _attach(
      ServerSession(
        http,
        root: root,
        user: prefs.getString(_userKey) ?? '',
        displayName: prefs.getString(_sessionUserKey) ?? '',
        password: '',
        userAgent: 'SnatchPark-Mainboard-Config-Generator',
        app: serverApp,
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
    await prefs.remove(_sessionAppKey);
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
      app: serverApp,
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
    await prefs.setString(_sessionUserKey, session.name);
    await prefs.setString(_sessionUrlKey, session.root);
    await prefs.setString(_sessionAppKey, serverApp);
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
  // Server v3.0.0-rc.1: sign in with the email. An old saved user name is not shown.
  final saved = prefs.getString(_userKey) ?? '';
  final user = TextEditingController(text: looksLikeEmail(saved) ? saved : '');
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
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'Email',
                  helperText:
                      'Email of the OTA portal user (admin or operator), '
                      'not the user name',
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
      showMessage(context, 'Enter the email and the password.');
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

/// Sync of one table with the OTA server (user 2026-12-18: "no need fetch from server and push
/// to server. use sync. download from server. every save and changes from config generator,
/// sync back to server").
///
/// - Download: at sign-in (also a saved session at the start), at Sync Now and every
///   [downloadEvery] (5 s, user 2026-12-21: "add download every 5 seconds"), the table gets
///   every config of its type on the server. The timed download skips while changes wait to
///   be sent or rows were not sent, and it changes the table only when the server data differs.
/// - Send: [delay] after each change, the changes go to the server: new Mainboard IDs are
///   added, changed values are sent, a changed Mainboard ID of a server row renames it, and a
///   removed server row (Remove Selected, Clear All) is deleted.
/// - Rows with problems (bad value, duplicate ID) are not sent; the other rows are.
/// - Not signed in: the changes stay in the table and go at the next sign-in.
class TableSync extends ChangeNotifier {
  TableSync(this.table, {this.delay = const Duration(seconds: 2)})
    : _sent = table.edits,
      _signedIn = account.signedIn {
    table.addListener(_onTable);
    account.addListener(_onAccount);
    if (_signedIn) _startPoll();
  }

  final ConfigTable table;
  final Duration delay;

  /// Short state text, for example "Synced 10:42".
  String state = '';

  /// Rows that were not sent, and other notes of the last sync.
  List<String> notes = [];
  bool busy = false;
  bool failed = false;

  int _sent; // table.edits at the last sync
  bool _signedIn;
  bool _again = false;
  Timer? _timer;
  Timer? _poll;
  bool _disposed = false;

  void _startPoll() {
    _poll?.cancel();
    _poll = Timer.periodic(downloadEvery, (_) => poll());
  }

  bool get pending => table.edits != _sent;

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _poll?.cancel();
    table.removeListener(_onTable);
    account.removeListener(_onAccount);
    super.dispose();
  }

  void _set(String text, {List<String>? notes, bool failed = false}) {
    if (_disposed) return;
    state = text;
    if (notes != null) this.notes = notes;
    this.failed = failed;
    notifyListeners();
  }

  void _onTable() {
    if (!pending || _disposed) return;
    if (!account.signedIn) {
      _set('Not signed in: the changes go to the server after Sign In');
      return;
    }
    _timer?.cancel();
    _timer = Timer(delay, () => send());
  }

  void _onAccount() {
    final now = account.signedIn;
    if (now == _signedIn) return;
    _signedIn = now;
    if (now) {
      _startPoll();
      syncNow();
    } else {
      _timer?.cancel();
      _poll?.cancel();
      _set(
        pending
            ? 'Signed out: the changes go to the server after Sign In'
            : 'Signed out',
      );
    }
  }

  ConfigsApi? get _api {
    final session = account.session;
    if (session == null) return null;
    return ConfigsApi(session, base: session.root, schema: table.schema);
  }

  String get _time {
    final t = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(t.hour)}:${two(t.minute)}';
  }

  /// Send the changes first (if any), then download (only when every row was sent).
  Future<void> syncNow() async {
    if (pending) await send();
    if (_disposed || failed || pending || account.session == null) return;
    if (notes.isNotEmpty || table.poles.any((p) => trimSpace(p.id).isEmpty)) {
      _set(
        'Synced $_time. Not downloaded: fix the rows that were not sent first',
      );
      return;
    }
    await download();
  }

  /// The table gets the server configs.
  Future<void> download() async {
    final api = _api;
    if (api == null || _disposed) return;
    busy = true;
    _set('Downloading from the server ...');
    try {
      final server = await api.fetch();
      if (_disposed) return;
      table.setFromServer(server);
      _sent = table.edits;
      busy = false;
      _set(
        'Synced $_time: ${server.length} ${table.schema.name} configs',
        notes: [],
      );
    } catch (e) {
      busy = false;
      _set('Download failed: ${_text(e)}', failed: true);
    }
  }

  /// The timed download ([downloadEvery]). A failed send is tried again here.
  Future<void> poll() async {
    if (busy || _disposed) return;
    final api = _api;
    if (api == null) return;
    if (pending) {
      if (failed) await send();
      return;
    }
    // Rows that were not sent would be lost by a download.
    if (notes.isNotEmpty || table.poles.any((p) => trimSpace(p.id).isEmpty)) {
      return;
    }
    final start = table.edits;
    busy = true;
    try {
      final server = await api.fetch();
      busy = false;
      if (_disposed || table.edits != start) {
        if (!_disposed && pending) _onTable();
        return;
      }
      if (!table.sameAsServer(server)) {
        table.setFromServer(server);
        _sent = table.edits;
        _set(
          'Synced $_time: ${server.length} ${table.schema.name} configs (server change)',
          notes: [],
        );
      } else if (failed) {
        _set('Synced $_time: ${server.length} ${table.schema.name} configs');
      }
    } catch (e) {
      busy = false;
      _set(
        'Download failed: ${_text(e)} (next try in ${downloadEvery.inSeconds} s)',
        failed: true,
      );
    }
    if (_again && !_disposed) {
      _again = false;
      _onTable();
    }
  }

  /// Send the changes of the table.
  Future<void> send() async {
    _timer?.cancel();
    if (busy) {
      _again = true;
      return;
    }
    final api = _api;
    if (api == null || _disposed) return;
    final target = table.edits;
    busy = true;
    _again = false;
    _set('Syncing ...');
    try {
      final server = await api.fetch();
      // Removed server rows: delete them (not when the ID is in the table again).
      for (final id in table.deletedOnServer.toList()) {
        if (table.rowOf(id) == null && server.containsKey(id)) {
          await api.delete(id);
          server.remove(id);
        }
        table.deletedOnServer.remove(id);
      }
      final plan = planPush(
        table.poles,
        server,
        table.serverOrigin,
        table.schema,
        table.serverBase,
      );
      for (final item in plan.items) {
        await api.push(item);
        final row = table.rowOf(item.id);
        if (row != null) table.markPushed(row, item.id);
      }
      // Rows with the same values as the server: they are server rows now.
      for (final p in table.poles) {
        final id = trimSpace(p.id);
        if (!table.isFromServer(p) && server.containsKey(id)) {
          table.markPushed(p, id);
        }
      }
      _sent = target;
      busy = false;
      final n = plan.items.length;
      _set(
        plan.problems.isEmpty
            ? 'Synced $_time${n > 0 ? ': $n change(s) sent' : ''}'
            : 'Synced $_time. Rows not sent: ${plan.problems.length} problem(s)',
        notes: plan.problems,
      );
    } catch (e) {
      busy = false;
      _set('Sync failed: ${_text(e)}', failed: true);
      return;
    }
    if (_again || pending) _onTable();
  }

  String _text(Object e) => switch (e) {
    SignInError(:final message) => message,
    ConfigsApiError(:final message) => message,
    _ => '$e',
  };
}

/// The time between two timed downloads (user 2026-12-21: "add download every 5 seconds").
Duration downloadEvery = const Duration(seconds: 5);

/// The sync of each table, while the page is open (see HomePage).
final tableSyncs = <ConfigTable, TableSync>{};
