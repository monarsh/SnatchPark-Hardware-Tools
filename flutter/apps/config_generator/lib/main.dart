import 'package:material_ui/material_ui.dart';

import 'internal_tab.dart';
import 'sdcard_tab.dart';
import 'store.dart';
import 'self_update.dart';
import 'server_sync.dart';
import 'ui_util.dart';
import 'workspace.dart';

const appTitle = 'SnatchPark Mainboard Config Generator';
// CI sets the version: flutter build --dart-define=APP_VERSION=1.0.0
const appVersion = String.fromEnvironment('APP_VERSION', defaultValue: 'dev');
String get versionLabel =>
    RegExp(r'^\d').hasMatch(appVersion) ? 'v$appVersion' : appVersion;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final ws = Workspace(await createStore());
  await ws.load();
  await account
      .restore(); // the session of the last run stays (until Sign Out or a 401)
  runApp(App(ws));
}

class App extends StatelessWidget {
  const App(this.ws, {super.key});
  final Workspace ws;

  @override
  Widget build(BuildContext context) {
    ThemeData theme(Brightness b) {
      final scheme = ColorScheme.fromSeed(
        seedColor: const Color(0xFF1565C0),
        brightness: b,
      );
      return ThemeData(
        colorScheme: scheme,
        useMaterial3: true,
        // Selected row: dark blue with white text (easy to see).
        listTileTheme: ListTileThemeData(
          selectedTileColor: b == Brightness.light
              ? const Color(0xFF0D47A1)
              : const Color(0xFF1565C0),
          selectedColor: Colors.white,
        ),
      );
    }

    return MaterialApp(
      title: appTitle,
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      home: HomePage(ws),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage(this.ws, {super.key});
  final Workspace ws;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage>
    with SingleTickerProviderStateMixin {
  late final tabs = TabController(length: 2, vsync: this);

  Workspace get ws => widget.ws;

  @override
  void initState() {
    super.initState();
    // A 401 answer signs out: show why.
    account.addListener(_signedOutNotice);
    // Sync with the OTA server: download at sign-in, send each change.
    for (final t in [ws.gated, ws.baylock]) {
      final sync = TableSync(t);
      tableSyncs[t] = sync;
      if (account.signedIn) sync.syncNow();
    }
    // Self-update: at the start with a saved session, else after Sign In (once a run).
    account.addListener(_checkUpdate);
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkUpdate());
  }

  void _checkUpdate() {
    final session = account.session;
    if (session == null || updateChecked || !mounted) return;
    selfUpdate(
      context,
      session: session,
      app: ServerAccount.serverApp,
      current: appVersion,
    );
  }

  void _signedOutNotice() {
    final text = account.notice;
    if (text.isEmpty || !mounted) return;
    account.notice = '';
    showMessage(context, text);
  }

  @override
  void dispose() {
    account.removeListener(_signedOutNotice);
    account.removeListener(_checkUpdate);
    for (final t in [ws.gated, ws.baylock]) {
      tableSyncs.remove(t)?.dispose();
    }
    tabs.dispose();
    super.dispose();
  }

  Future<void> _exportZip(BuildContext context) async {
    final bytes = await ws.exportZip();
    if (context.mounted) {
      final ok = await saveBytes(
        context,
        'SnatchPark_Config_Files.zip',
        bytes,
        'application/zip',
        folder: ws.store.dialogFolder,
      );
      if (ok && context.mounted) {
        showMessage(context, 'ZIP saved: list.csv + Config_Files');
      }
    }
  }

  Future<void> _chooseFolder(BuildContext context) async {
    try {
      if (await ws.chooseFolder() && context.mounted) {
        showMessage(context, 'Save folder: ${ws.store.location}');
      }
    } catch (e) {
      if (context.mounted) showMessage(context, '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < 700;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: narrow ? 56 : 72,
        titleSpacing: 12,
        title: Row(
          children: [
            Image.asset('assets/icon.png', height: narrow ? 32 : 44),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    appTitle,
                    maxLines: narrow ? 2 : 1,
                    overflow: TextOverflow.ellipsis,
                    style: narrow
                        ? Theme.of(context).textTheme.titleSmall
                        : null,
                  ),
                  Text(
                    versionLabel,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          ListenableBuilder(
            listenable: account,
            builder: (context, _) => narrow
                ? IconButton(
                    tooltip: account.signedIn
                        ? 'Sign Out (${account.user})'
                        : 'Sign In (OTA server)',
                    icon: Icon(account.signedIn ? Icons.logout : Icons.login),
                    onPressed: account.signedIn
                        ? account.signOut
                        : () => signInDialog(context),
                  )
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (account.signedIn) Text(account.user),
                      const SizedBox(width: 6),
                      account.signedIn
                          ? OutlinedButton.icon(
                              onPressed: account.signOut,
                              icon: const Icon(Icons.logout),
                              label: const Text('Sign Out'),
                            )
                          : FilledButton.icon(
                              onPressed: () => signInDialog(context),
                              icon: const Icon(Icons.login),
                              label: const Text('Sign In'),
                            ),
                    ],
                  ),
          ),
          if (ws.store.canChooseFolder)
            IconButton(
              tooltip: 'Save folder (Config_Files)',
              icon: const Icon(Icons.folder_open),
              onPressed: () => _chooseFolder(context),
            ),
          IconButton(
            tooltip: 'Server Settings (OTA Configs API)',
            icon: const Icon(Icons.dns_outlined),
            onPressed: () => serverSettings(context),
          ),
          IconButton(
            tooltip: 'Export ZIP (list.csv + Config_Files)',
            icon: const Icon(Icons.archive_outlined),
            onPressed: () => _exportZip(context),
          ),
        ],
        bottom: TabBar(
          controller: tabs,
          tabs: const [
            Tab(text: 'Gated/ANPR System'),
            Tab(text: 'Baylock System'),
          ],
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: TabBarView(
              controller: tabs,
              children: [GatedSystemTab(ws), BaylockSystemTab(ws)],
            ),
          ),
          ListenableBuilder(
            listenable: ws,
            builder: (context, _) => Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              color: Theme.of(context).colorScheme.surfaceContainer,
              child: Text(
                '${ws.poles.length} Gated/ANPR · ${ws.baylock.poles.length} Baylock · ${ws.configFiles.length} config files · ${ws.store.location}',
                style: Theme.of(context).textTheme.bodySmall,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Gated/ANPR System: SD Card Config and Internal Config.
class GatedSystemTab extends StatefulWidget {
  const GatedSystemTab(this.ws, {super.key});
  final Workspace ws;

  @override
  State<GatedSystemTab> createState() => _GatedSystemTabState();
}

class _GatedSystemTabState extends State<GatedSystemTab>
    with SingleTickerProviderStateMixin {
  late final tabs = TabController(length: 2, vsync: this);

  @override
  void initState() {
    super.initState();
    // Internal Config tab: read Config_Files again when the tab opens (same as the PySide6 tool).
    tabs.addListener(() {
      if (!tabs.indexIsChanging && tabs.index == 1) {
        widget.ws.reloadConfigFiles();
      }
    });
  }

  @override
  void dispose() {
    tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      TabBar(
        controller: tabs,
        tabs: const [
          Tab(text: 'SD Card Config'),
          Tab(text: 'Internal Config'),
        ],
      ),
      Expanded(
        child: TabBarView(
          controller: tabs,
          children: [SdCardTab(widget.ws), InternalTab(widget.ws)],
        ),
      ),
    ],
  );
}

/// Baylock System: SD Card Config (the Baylock table). No Internal Config for Baylock.
class BaylockSystemTab extends StatelessWidget {
  const BaylockSystemTab(this.ws, {super.key});
  final Workspace ws;

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 1,
    child: Column(
      children: [
        const TabBar(tabs: [Tab(text: 'SD Card Config')]),
        Expanded(child: SdCardTab(ws, table: ws.baylock)),
      ],
    ),
  );
}
