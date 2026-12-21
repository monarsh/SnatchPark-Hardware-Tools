import 'dart:io';
import 'dart:ui';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snatchpark_core/flasher_io.dart' show storeMachineId;
import 'package:snatchpark_core/snatchpark_core.dart';

import 'android_usb.dart';
import 'flasher_state.dart';
import 'log_export.dart';
import 'phone_page.dart';
import 'self_update.dart';

const appTitle = 'SnatchPark Mainboard Flasher';
// CI sets the version: flutter build --dart-define=APP_VERSION=1.0.0
const appVersion = String.fromEnvironment('APP_VERSION', defaultValue: 'dev');
String get versionLabel =>
    RegExp(r'^\d').hasMatch(appVersion) ? 'v$appVersion' : appVersion;

const _green = Color(0xFF1A7F37);
const _red = Color(0xFFC62828);
const _grey = Color(0xFF666666);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final desktop = Platform.isLinux || Platform.isWindows || Platform.isMacOS;
  if (Platform.isAndroid) {
    // Android: the same Flasher with the ST-LINK/V2 over USB OTG (UsbProgrammer).
    // The store key uses the ID of the phone (as the ID of the PC on the desktop).
    storeMachineId = await AndroidUsb.deviceId();
    final usb = AndroidProgrammer();
    final state = FlasherState(
      await SharedPreferences.getInstance(),
      usb: usb,
      dataDir: await AndroidUsb.filesDir(),
    );
    runApp(App(state: state, phone: usb));
    return;
  }
  final state = desktop
      ? FlasherState(await SharedPreferences.getInstance())
      : null;
  // iOS: no USB access.
  runApp(App(state: state));
}

class App extends StatelessWidget {
  const App({super.key, this.state, this.phone});
  final FlasherState? state;

  /// Android programmer (ST-LINK/V2 over USB). Null: no USB flashing on this platform.
  final Programmer? phone;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: appTitle,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF1565C0),
        useMaterial3: true,
      ),
      home: state != null
          ? HomePage(state!, tests: phone)
          : phone != null
          ? PhonePage(phone!, title: '$appTitle $versionLabel')
          : const _NotYet(),
    );
  }
}

/// iOS (and Android without a programmer): no USB flashing.
class _NotYet extends StatelessWidget {
  const _NotYet();
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('$appTitle $appVersion')),
    body: const Center(
      child: Padding(
        padding: EdgeInsets.all(24),
        child: Text(
          'Flashing from a phone (ST-LINK over USB OTG) is not ready yet.\n'
          'Use the desktop Flasher.',
          textAlign: TextAlign.center,
        ),
      ),
    ),
  );
}

class HomePage extends StatefulWidget {
  const HomePage(this.s, {super.key, this.tests});
  final FlasherState s;

  /// Android: the programmer for the test page (Detect, Read Sector 1, Erase/Write Test).
  final Programmer? tests;
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  FlasherState get s => widget.s;
  late final AppLifecycleListener _exit;
  final _logScroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _exit = AppLifecycleListener(onExitRequested: _onExit);
    s.addListener(_scrollLog);
    // Self-update: a saved session checks at the start (else after Sign In).
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkUpdate());
  }

  Future<void> _checkUpdate() async {
    final session = s.session;
    if (session == null || s.busy || !mounted) return;
    await selfUpdate(
      context,
      session: session,
      app: FlasherState.serverApp,
      current: appVersion,
      log: s.log,
    );
  }

  @override
  void dispose() {
    _exit.dispose();
    s.removeListener(_scrollLog);
    super.dispose();
  }

  int _logCount = 0;

  /// Scroll the log to the end when lines came (not on each redraw).
  void _scrollLog() {
    if (s.logLines.length == _logCount) return;
    _logCount = s.logLines.length;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_logScroll.hasClients) {
        _logScroll.jumpTo(_logScroll.position.maxScrollExtent);
      }
    });
  }

  // ---- Dialogs ----
  Future<void> _signOut() async {
    if (await _ask(
      'Sign Out',
      'Sign Out deletes all downloaded firmwares and internal configs. '
          'Sign In and Download Firmwares to get them again.\n\nSign out?',
    )) {
      await s.signOut();
    }
  }

  Future<bool> _ask(String title, String text) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('No'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Yes'),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _tell(String title, String text) => showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Text(text),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK')),
      ],
    ),
  );

  /// Exit: stop a running flash only after a question. Ask before the Backups folder is deleted
  /// when the last flash or erase failed (the backup can restore sector 1).
  Future<AppExitResponse> _onExit() async {
    if (s.busy) {
      if (!await _ask('Exit', 'Flashing is running. Stop and exit?')) {
        return AppExitResponse.cancel;
      }
      s.stop();
    }
    if (s.writeFailed && s.hasBackups) {
      if (await _ask(
        'Backups',
        'The last flash or erase failed.\n\nKeep the sector 1 backup?\n${s.backupsDir}',
      )) {
        return AppExitResponse.exit;
      }
    }
    s.removeBackups();
    return AppExitResponse.exit; // the session stays (Sign Out ends it)
  }

  /// Sign In dialog: user account of the OTA portal (FLASHER_API.md section 1).
  Future<void> _signIn() async {
    // Server v3.0.0-rc.1: sign in with the email. An old saved user name is not shown.
    final user = TextEditingController(
      text: looksLikeEmail(s.serverUser) ? s.serverUser : '',
    );
    final password = TextEditingController(text: s.serverPassword);
    var remember = s.serverPassword.isNotEmpty;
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
                Text('Server: ${s.serverUrl}'),
                TextField(
                  controller: user,
                  autofocus: user.text.isEmpty,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'Email',
                    helperText:
                        'Email of the OTA portal user (admin, operator or '
                        'vendor), not the user name. One user for each '
                        'flasher PC or phone.',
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
                  title: const Text('Remember password on this computer'),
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
      return _tell('Sign In', 'Enter the email and the password.');
    }
    await s.setServer(s.serverUrl, user.text, remember ? password.text : null);
    final error = await s.signIn(user.text, password.text);
    if (error != null && mounted) {
      await _tell('Sign In', error);
    } else {
      await _checkUpdate();
      // Sign In downloads the firmwares and configs (user 2026-12-21: "auto download at
      // sign in"), so the store has the server state.
      if (mounted && s.signedIn && !s.busy) await _download();
    }
  }

  /// Server Settings: the server URL. A changed URL signs out.
  Future<void> _serverSettings() async {
    final url = TextEditingController(text: s.serverUrl);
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
    if (serverBase(url.text) != s.serverUrl) await s.signOut();
    await s.setServer(url.text, s.serverUser, s.serverPassword);
  }

  // ---- Actions ----
  Future<void> _download() async {
    if (!s.signedIn) return _tell('Download', 'Sign in first.');
    await s.downloadFirmwares();
    // HTTP 401: the server ended the session. Say so (as the Config Generator does).
    if (s.signedOutReason.isNotEmpty && mounted) {
      final reason = s.signedOutReason;
      s.signedOutReason = '';
      await _tell(
        'Signed out',
        'Download stopped: signed out ($reason).\n\nClick Sign In, then Download Firmwares again.',
      );
    }
  }

  Future<void> _erase() async {
    if (!s.canRun) return _tell('Error', 'STM32_Programmer_CLI not found.');
    if (!await _ask(
      'Erase Chip',
      'Erase the full chip?\n\nAll regions are erased: Bootloader, Internal Config,\n'
          'application metadata, Update and Application.\n'
          'The board does not start until you flash it again.\n\n'
          'Sector 1 (config and metadata) is read to the Backups folder first.\n'
          'The Backups folder is deleted when you exit the flasher.',
    )) {
      return;
    }
    await s.eraseChip();
  }

  Future<void> _flash() async {
    if (!s.canRun) return _tell('Error', 'STM32_Programmer_CLI not found.');
    final FlashPlan plan;
    try {
      plan = s.prepare();
    } on FlowWarning catch (w) {
      return _tell(w.title, w.text);
    }
    if (!await _ask(
      'Flash',
      'Flash these regions?\n\n${plan.summary.join('\n')}',
    )) {
      return;
    }
    s.saveConnection();
    await s.flash(plan);
  }

  /// Folder for Browse...: the folder of the current file, but never the hidden store.
  static String? _browseStart(String path) =>
      path.isEmpty || isStoreFile(path) ? null : File(path).parent.path;

  Future<void> _browse(RegionRow row) async {
    final f = await FilePicker.pickFiles(
      dialogTitle: 'Select ${row.name} file',
      type: FileType.custom,
      allowedExtensions: ['hex', 'bin'],
      initialDirectory: _browseStart(row.path),
    );
    final path = f.isEmpty ? null : f.first.path;
    if (path != null) s.selectFile(row, path, fromBrowse: true);
  }

  Future<void> _browseConfig() async {
    final f = await FilePicker.pickFiles(
      dialogTitle: 'Select Internal Config file',
      type: FileType.custom,
      allowedExtensions: ['txt', 'hex'],
      initialDirectory: _browseStart(s.configPath),
    );
    final path = f.isEmpty ? null : f.first.path;
    if (path != null) s.selectConfig(path, fromBrowse: true);
  }

  // ---- UI ----
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) => Scaffold(
        appBar: AppBar(
          toolbarHeight: 72,
          title: Row(
            children: [
              Image.asset('assets/icon.png', height: 48),
              const SizedBox(width: 12),
              const Flexible(
                child: Text(appTitle, overflow: TextOverflow.ellipsis),
              ),
              const SizedBox(width: 12),
              Flexible(
                child: Text(
                  versionLabel,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          ),
          actions: [
            if (widget.tests != null)
              IconButton(
                tooltip: 'ST-LINK Tests',
                icon: const Icon(Icons.build),
                onPressed: s.busy
                    ? null
                    : () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => PhonePage(
                            widget.tests!,
                            title: 'ST-LINK Tests',
                            logFolder: s.appFolder,
                          ),
                        ),
                      ),
              ),
            if (MediaQuery.sizeOf(context).width < 600)
              // Phone: icon buttons (the title needs the room).
              s.signedIn
                  ? IconButton(
                      tooltip: 'Sign Out (${s.signedInUser})',
                      icon: const Icon(Icons.logout),
                      onPressed: s.busy ? null : _signOut,
                    )
                  : IconButton(
                      tooltip: 'Sign In',
                      icon: const Icon(Icons.login),
                      onPressed: s.busy ? null : _signIn,
                    )
            else ...[
              if (s.signedIn)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Center(child: Text(s.signedInUser)),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: s.signedIn
                    ? OutlinedButton.icon(
                        onPressed: s.busy ? null : _signOut,
                        icon: const Icon(Icons.logout),
                        label: const Text('Sign Out'),
                      )
                    : FilledButton.icon(
                        onPressed: s.busy ? null : _signIn,
                        icon: const Icon(Icons.login),
                        label: const Text('Sign In'),
                      ),
              ),
            ],
            IconButton(
              tooltip: 'Server Settings',
              icon: const Icon(Icons.settings),
              onPressed: s.busy ? null : _serverSettings,
            ),
          ],
        ),
        body: LayoutBuilder(
          builder: (context, box) =>
              box.maxWidth < 900 ? _narrow(context) : _wide(context),
        ),
      ),
    );
  }

  /// Verify and Reset check boxes, the Flash button and the progress bar (both layouts).
  List<Widget> _flashControls(BuildContext context) => [
    Wrap(
      children: [
        _check(
          'Verify after write',
          s.verify,
          (v) => s.set(() => s.verify = v),
        ),
        _check(
          'Reset board after flash',
          s.reset,
          (v) => s.set(() => s.reset = v),
        ),
      ],
    ),
    SizedBox(
      height: 44,
      child: FilledButton(
        onPressed: s.busy ? null : _flash,
        child: const Text('Flash Selected Regions'),
      ),
    ),
    const SizedBox(height: 8),
    ValueListenableBuilder(
      valueListenable: s.bar,
      builder: (context, b, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LinearProgressIndicator(value: b.$1, minHeight: 8),
          const SizedBox(height: 4),
          Text(b.$2, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    ),
    const SizedBox(height: 4),
    logButtons(
      context,
      'Log:',
      s.logLines,
      s.appFolder,
      s.log,
      onClear: s.busy ? null : s.clearLog,
    ),
  ];

  Widget _statusLine(BuildContext context) => Text(
    s.status,
    style: Theme.of(context).textTheme.bodySmall,
    overflow: TextOverflow.ellipsis,
  );

  /// Smallest log height (desktop). A shorter window scrolls the page.
  static const minLogHeight = 260.0;

  /// Desktop: the region table, the log fills the rest of the window. When the window is too
  /// short, the page scrolls and the log keeps [minLogHeight].
  Widget _wide(BuildContext context) => CustomScrollView(
    slivers: [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
        sliver: SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _connection(),
              _firmware(),
              _regions(),
              ..._flashControls(context),
            ],
          ),
        ),
      ),
      SliverLayoutBuilder(
        builder: (context, c) {
          final rest = c.viewportMainAxisExtent - c.precedingScrollExtent;
          return SliverToBoxAdapter(
            child: SizedBox(
              height: rest > minLogHeight ? rest : minLogHeight,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: _log()),
                    const SizedBox(height: 4),
                    _statusLine(context),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    ],
  );

  /// Phone (narrow window): one card per region, the page scrolls, the log has a fixed height.
  Widget _narrow(BuildContext context) => ListView(
    padding: const EdgeInsets.all(8),
    children: [
      _connection(),
      _firmware(),
      _regionsNarrow(),
      ..._flashControls(context),
      SizedBox(height: 360, child: _log()),
      const SizedBox(height: 4),
      _statusLine(context),
    ],
  );

  Widget _regionCard({
    required bool enabled,
    required ValueChanged<bool>? onEnabled,
    required String name,
    required Widget address,
    required String info,
    required Widget files,
    required VoidCallback? onBrowse,
    required Check check,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: Colors.black12),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Checkbox(
                  value: enabled,
                  onChanged: onEnabled == null
                      ? null
                      : (v) => onEnabled(v ?? false),
                ),
                Expanded(
                  child: Text(
                    name,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                SizedBox(width: 120, child: address),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Text(info, style: const TextStyle(color: _grey)),
            ),
            Row(
              children: [
                const SizedBox(width: 8),
                Expanded(child: files),
                TextButton(onPressed: onBrowse, child: const Text('Browse...')),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: _checkText(check),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _rowCard(RegionRow r) {
    final reg = r.region;
    final sec = reg?.sectorIndexes ?? const [];
    final secText = sec.isEmpty
        ? '-'
        : (sec.length == 1 ? '${sec.first}' : '${sec.first}-${sec.last}');
    return _regionCard(
      enabled: r.enabled,
      onEnabled: s.busy ? null : (v) => s.set(() => r.enabled = v),
      name: r.name,
      address: _AddressField(
        r.address,
        enabled: !s.busy,
        onDone: (t) {
          r.address = t;
          s.updateRegions();
        },
      ),
      info: reg == null ? '' : '${reg.size ~/ 1024} KB, sectors $secText',
      files: _fileDrop(
        r.files,
        r.path,
        (v) => s.selectFile(r, v),
        'Detect Board, or Browse...',
        true,
      ),
      onBrowse: s.busy ? null : () => _browse(r),
      check: r.check,
    );
  }

  Widget _configCard() {
    final uses = boardUsesConfig(s.board);
    return _regionCard(
      enabled: s.configEnabled,
      onEnabled: s.busy || !uses
          ? null
          : (v) => s.set(() => s.configEnabled = v),
      name: 'Internal Config',
      address: _AddressField(
        s.configAddress,
        enabled: !s.busy && uses,
        onDone: (t) {
          s.configAddress = t;
          s.checkConfig();
        },
      ),
      info: '${s.configSize}, sector 1',
      files: _fileDrop(
        s.configFiles,
        s.configPath,
        s.selectConfig,
        'InternalConfig-<ID>.hex, or Browse...',
        uses,
      ),
      onBrowse: s.busy || !uses ? null : _browseConfig,
      check: s.configCheck,
    );
  }

  Widget _regionsNarrow() => _group(
    'Regions',
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Flash address order: Bootloader, Internal Config, Update, Application.
        _rowCard(s.rows[0]),
        _configCard(),
        _rowCard(s.rows[1]),
        _rowCard(s.rows[2]),
        Text(
          'Application version: ${s.version.isEmpty ? 'from file name' : s.version}',
        ),
        if (s.versionNote.isNotEmpty)
          Text(s.versionNote, style: const TextStyle(color: _red)),
        if (s.regionError != null)
          Text('❌ ${s.regionError}', style: const TextStyle(color: _red)),
        Align(
          alignment: Alignment.centerRight,
          child: OutlinedButton(
            onPressed: s.busy ? null : s.defaultSetting,
            child: const Text('Default Setting'),
          ),
        ),
      ],
    ),
  );

  Widget _group(String title, Widget child) => Card(
    margin: const EdgeInsets.only(bottom: 8),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          child,
        ],
      ),
    ),
  );

  Widget _check(String label, bool value, void Function(bool) changed) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Checkbox(
        value: value,
        onChanged: s.busy ? null : (v) => changed(v ?? false),
      ),
      Flexible(child: Text(label)),
      const SizedBox(width: 16),
    ],
  );

  Widget _drop<T>(
    T value,
    List<T> items,
    void Function(T) changed, {
    String Function(T)? label,
  }) => DropdownButton<T>(
    value: value,
    items: [
      for (final i in items)
        DropdownMenuItem(value: i, child: Text(label?.call(i) ?? '$i')),
    ],
    onChanged: s.busy ? null : (v) => v == null ? null : changed(v),
  );

  Widget _connection() => _group(
    'Connection',
    Wrap(
      spacing: 12,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        const Text('Mode:'),
        _drop(s.mode, modes, (v) => s.set(() => s.mode = v)),
        const Text('Frequency (kHz):'),
        _drop(s.freq, freqs, (v) => s.set(() => s.freq = v)),
        OutlinedButton(
          onPressed: s.busy ? null : s.detect,
          child: const Text('Detect Board'),
        ),
        OutlinedButton(
          onPressed: s.busy ? null : _erase,
          child: const Text('Erase Chip', style: TextStyle(color: _red)),
        ),
        Text(s.deviceLabel),
      ],
    ),
  );

  Widget _firmware() => _group(
    'Firmware',
    Wrap(
      spacing: 12,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Tooltip(
          message: s.signedIn
              ? 'Download all firmware files and internal config HEX files from the server '
                    'into the encrypted firmware store'
              : 'Sign in first (Sign In button at the top)',
          child: OutlinedButton(
            onPressed: s.busy || !s.signedIn ? null : _download,
            child: const Text('Download Firmwares'),
          ),
        ),
        const SizedBox(width: 4),
        const Text('Board:'),
        _drop(s.board, boards.keys.toList(), s.setBoard),
        const Text('System:'),
        Tooltip(
          message: 'Application firmware: Gated/ANPR or Baylock',
          child: _drop(s.system, systems.keys.toList(), s.setSystem),
        ),
        const Text('Format:'),
        _drop(s.format, const ['HEX', 'BIN'], s.setFormat),
        const Text(
          'Downloaded files. Click "Detect Board" to select them.',
          style: TextStyle(color: _grey),
        ),
      ],
    ),
  );

  Widget _checkText(Check c) => Text(
    c.text,
    style: TextStyle(color: c.note ? _grey : (c.ok == true ? _green : _red)),
    maxLines: 3,
    overflow: TextOverflow.ellipsis,
  );

  Widget _fileDrop(
    List<String> files,
    String value,
    void Function(String) changed,
    String hint,
    bool enabled,
  ) => DropdownButton<String>(
    isExpanded: true,
    value: files.contains(value) ? value : null,
    hint: Text(hint, overflow: TextOverflow.ellipsis),
    items: [
      for (final f in files)
        DropdownMenuItem(
          value: f,
          child: Tooltip(
            message: f,
            child: Text(baseName(f), overflow: TextOverflow.ellipsis),
          ),
        ),
    ],
    onChanged: s.busy || !enabled ? null : (v) => v == null ? null : changed(v),
  );

  TableRow _regionRow(RegionRow r) {
    final reg = r.region;
    final sec = reg?.sectorIndexes ?? const [];
    return TableRow(
      children: [
        Checkbox(
          value: r.enabled,
          onChanged: s.busy ? null : (v) => s.set(() => r.enabled = v ?? false),
        ),
        Text(r.name),
        _AddressField(
          r.address,
          enabled: !s.busy,
          onDone: (t) {
            r.address = t;
            s.updateRegions();
          },
        ),
        Text(reg == null ? '-' : '${reg.size ~/ 1024} KB'),
        Text(
          sec.isEmpty
              ? '-'
              : (sec.length == 1 ? '${sec.first}' : '${sec.first}-${sec.last}'),
        ),
        _fileDrop(
          r.files,
          r.path,
          (v) => s.selectFile(r, v),
          'Click Detect Board, or Browse...',
          true,
        ),
        TextButton(
          onPressed: s.busy ? null : () => _browse(r),
          child: const Text('Browse...'),
        ),
        _checkText(r.check),
      ],
    );
  }

  TableRow _configRow() {
    final uses = boardUsesConfig(s.board);
    return TableRow(
      children: [
        Checkbox(
          value: s.configEnabled,
          onChanged: s.busy || !uses
              ? null
              : (v) => s.set(() => s.configEnabled = v ?? false),
        ),
        const Text('Internal Config'),
        _AddressField(
          s.configAddress,
          enabled: !s.busy && uses,
          onDone: (t) {
            s.configAddress = t;
            s.checkConfig();
          },
        ),
        Text(s.configSize),
        const Text('1'),
        _fileDrop(
          s.configFiles,
          s.configPath,
          s.selectConfig,
          'Select InternalConfig-<ID>.hex, or Browse...',
          uses,
        ),
        TextButton(
          onPressed: s.busy || !uses ? null : _browseConfig,
          child: const Text('Browse...'),
        ),
        _checkText(s.configCheck),
      ],
    );
  }

  Widget _regions() {
    const bold = TextStyle(fontWeight: FontWeight.bold);
    final rows = s.rows;
    return _group(
      'Regions',
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Table(
            defaultVerticalAlignment: TableCellVerticalAlignment.middle,
            columnWidths: const {
              0: FixedColumnWidth(48),
              1: FixedColumnWidth(120),
              2: FixedColumnWidth(130),
              3: FixedColumnWidth(70),
              4: FixedColumnWidth(70),
              5: FlexColumnWidth(3),
              6: FixedColumnWidth(100),
              7: FlexColumnWidth(2),
            },
            children: [
              const TableRow(
                children: [
                  Text('Flash', style: bold),
                  Text('Region', style: bold),
                  Text('Address', style: bold),
                  Text('Size', style: bold),
                  Text('Sectors', style: bold),
                  Text('File', style: bold),
                  SizedBox(),
                  Text('Check', style: bold),
                ],
              ),
              // Flash address order: Bootloader, Internal Config, Update, Application.
              _regionRow(rows[0]),
              _configRow(),
              _regionRow(rows[1]),
              _regionRow(rows[2]),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('Application version:'),
              SizedBox(
                width: 120,
                child: Text(
                  s.version.isEmpty ? 'from file name' : s.version,
                  style: TextStyle(color: s.version.isEmpty ? _grey : null),
                ),
              ),
              if (s.versionNote.isNotEmpty)
                Text(s.versionNote, style: const TextStyle(color: _red)),
              Text(
                'With Application, the CRC16, size and version are written at ${hex8(metaAddr)}.',
                style: const TextStyle(color: _grey),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  s.regionError != null
                      ? '❌ ${s.regionError}'
                      : 'Each region ends where the next one starts. Sector 1 (${hex8(configRegion.start)}) is '
                            'read, changed and written back, so the config and the metadata stay.',
                  style: TextStyle(color: s.regionError != null ? _red : _grey),
                ),
              ),
              OutlinedButton(
                onPressed: s.busy ? null : s.defaultSetting,
                child: const Text('Default Setting'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _log() => Container(
    decoration: BoxDecoration(
      border: Border.all(color: Colors.black26),
      borderRadius: BorderRadius.circular(4),
    ),
    child: SelectionArea(
      child: ListView.builder(
        controller: _logScroll,
        padding: const EdgeInsets.all(8),
        itemCount: s.logLines.length,
        itemBuilder: (_, i) => Text(
          s.logLines[i],
          style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
        ),
      ),
    ),
  );
}

/// Address field: the value is used when the field loses focus or Enter is pressed.
class _AddressField extends StatefulWidget {
  const _AddressField(this.value, {required this.onDone, this.enabled = true});
  final String value;
  final void Function(String) onDone;
  final bool enabled;
  @override
  State<_AddressField> createState() => _AddressFieldState();
}

class _AddressFieldState extends State<_AddressField> {
  late final c = TextEditingController(text: widget.value);
  final focus = FocusNode();

  @override
  void initState() {
    super.initState();
    focus.addListener(() {
      if (!focus.hasFocus && c.text != widget.value) widget.onDone(c.text);
    });
  }

  @override
  void didUpdateWidget(_AddressField old) {
    super.didUpdateWidget(old);
    if (!focus.hasFocus && c.text != widget.value) c.text = widget.value;
  }

  @override
  void dispose() {
    c.dispose();
    focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: TextField(
      controller: c,
      focusNode: focus,
      enabled: widget.enabled,
      style: const TextStyle(fontFamily: 'monospace'),
      decoration: const InputDecoration(isDense: true),
      onSubmitted: widget.onDone,
    ),
  );
}

/// "Log:" with the buttons Copy Log, Save Log (Android: then the share menu) and Clear Log.
/// [note] gets the line "Log saved: (path)". [onClear] null: Clear Log is off (a run is busy).
Widget logButtons(
  BuildContext context,
  String title,
  List<String> lines,
  String folder,
  void Function(String) note, {
  required VoidCallback? onClear,
}) => Wrap(
  crossAxisAlignment: WrapCrossAlignment.center,
  spacing: 4,
  children: [
    SizedBox(width: 48, child: Text(title)),
    TextButton.icon(
      icon: const Icon(Icons.copy, size: 18),
      label: const Text('Copy Log'),
      onPressed: () async {
        await copyLog(lines);
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Log copied (${lines.length} lines).')),
          );
        }
      },
    ),
    TextButton.icon(
      icon: const Icon(Icons.save_alt, size: 18),
      label: const Text('Save Log'),
      onPressed: () async {
        final path = await saveLogFile(
          folder,
          '$appTitle $versionLabel',
          lines,
        );
        note('Log saved: $path');
        if (Platform.isAndroid) await shareLogFile(path);
      },
    ),
    TextButton.icon(
      icon: const Icon(Icons.delete_sweep, size: 18),
      label: const Text('Clear Log'),
      onPressed: onClear,
    ),
  ],
);
