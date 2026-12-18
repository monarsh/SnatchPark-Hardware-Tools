import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:snatchpark_core/snatchpark_core.dart';

import 'server_sync.dart';
import 'ui_util.dart';
import 'workspace.dart';

/// SD Card config tab (Gated/ANPR or Baylock): mainboard list + editor -> `config-<ID>.txt`.
/// Wide screen: list and editor side by side. Narrow screen: tap a pole to open the editor.
class SdCardTab extends StatefulWidget {
  const SdCardTab(this.ws, {this.table, super.key});
  final Workspace ws;

  /// The table of this tab. null: Gated/ANPR ([Workspace.gated]).
  final ConfigTable? table;

  @override
  State<SdCardTab> createState() => _SdCardTabState();
}

class _SdCardTabState extends State<SdCardTab> {
  Pole? selected;

  Workspace get ws => widget.ws;
  ConfigTable get t => widget.table ?? ws.gated;
  bool get wide => MediaQuery.sizeOf(context).width >= 900;

  void _select(Pole p) {
    setState(() => selected = p);
    if (!wide) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            appBar: AppBar(
              title: ListenableBuilder(
                listenable: ws,
                builder: (_, _) =>
                    Text(p.id.isEmpty ? 'New mainboard' : 'Mainboard ${p.id}'),
              ),
            ),
            body: PoleEditor(ws, p, table: t),
          ),
        ),
      );
    }
  }

  Future<void> _loadCsv() async {
    final files = await pickFilesWithBytes(
      ['csv'],
      title: 'Load CSV',
      folder: ws.store.dialogFolder,
    );
    if (files.isEmpty) return;
    t.importCsv(files.first.$2);
    setState(() => selected = t.poles.isEmpty ? null : t.poles.first);
    if (mounted) {
      final note = t.loadNotes.isEmpty ? '' : ' (${t.loadNotes.join('; ')})';
      showMessage(
        context,
        'Loaded ${files.first.$1}: ${t.poles.length} mainboards$note',
      );
    }
  }

  Future<void> _saveCsv() async {
    await saveBytes(
      context,
      t.csvName,
      utf8.encode(t.exportCsv()),
      'text/csv',
      folder: ws.store.dialogFolder,
    );
  }

  Future<void> _clear() async {
    if (t.poles.isEmpty) return;
    if (await confirm(
      context,
      'Clear All',
      'Remove all ${t.poles.length} mainboards from the table?'
          '${t.serverOrigin.isEmpty ? '' : '\n\nThe sync also deletes the ${t.serverOrigin.length} server config(s) on the OTA server.'}',
    )) {
      t.clearPoles();
      setState(() => selected = null);
    }
  }

  Future<void> _remove() async {
    final p = selected;
    if (p == null) return;
    if (t.isFromServer(p) &&
        !await confirm(
          context,
          'Remove Selected',
          'Remove mainboard ${t.serverOrigin[p]}?\n\nThe sync also deletes it on the OTA server.',
        )) {
      return;
    }
    if (!mounted || !t.poles.contains(p)) return;
    final i = t.poles.indexOf(p);
    t.removePole(p);
    setState(
      () => selected = t.poles.isEmpty
          ? null
          : t.poles[i.clamp(0, t.poles.length - 1)],
    );
  }

  Future<void> _generate() async {
    if (t.poles.isEmpty) {
      showMessage(context, 'Add at least one mainboard first.');
      return;
    }
    final r = await ws.generateConfigs(t);
    if (mounted) {
      await showReport(
        context,
        'Generate Config Files',
        r,
        '${ws.store.location}/Config_Files',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([ws, account]),
      builder: (context, _) {
        if (selected != null && !t.poles.contains(selected)) selected = null;
        final toolbar = Toolbar([
          ToolAction(
            Icons.add,
            'Add Row',
            () => _select(t.addPole()),
            pinned: true,
          ),
          ToolAction(
            Icons.copy,
            'Duplicate',
            selected == null ? null : () => _select(t.duplicatePole(selected!)),
          ),
          ToolAction(
            Icons.delete_outline,
            'Remove Selected',
            selected == null ? null : _remove,
          ),
          ToolAction(
            Icons.clear_all,
            'Clear All',
            t.poles.isEmpty ? null : _clear,
          ),
          ToolAction(Icons.file_open_outlined, 'Load CSV', _loadCsv),
          ToolAction(
            Icons.save_alt,
            'Save CSV',
            t.poles.isEmpty ? null : _saveCsv,
          ),
          ToolAction(
            Icons.sync,
            'Sync Now',
            account.signedIn && tableSyncs[t] != null
                ? () => tableSyncs[t]!.syncNow()
                : null,
          ),
          ToolAction(
            Icons.play_arrow,
            'Generate Config Files',
            _generate,
            primary: true,
          ),
        ]);
        final list = _PoleList(t, selected, _select);
        return Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              toolbar,
              if (tableSyncs[t] case final sync?) _SyncLine(sync),
              const SizedBox(height: 12),
              Expanded(
                child: wide
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(width: 300, child: Card(child: list)),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Card(
                              child: selected == null
                                  ? const Center(
                                      child: Text(
                                        'Select a mainboard, or click Add Row.',
                                      ),
                                    )
                                  : PoleEditor(
                                      ws,
                                      selected!,
                                      table: t,
                                      key: ObjectKey(selected),
                                    ),
                            ),
                          ),
                        ],
                      )
                    : Card(child: list),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _PoleList extends StatelessWidget {
  const _PoleList(this.ws, this.selected, this.onTap);
  final ConfigTable ws;
  final Pole? selected;
  final void Function(Pole) onTap;

  @override
  Widget build(BuildContext context) {
    if (ws.poles.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            'No mainboards. Click Add Row or Load CSV, or Sign In to download from the server.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Row(
            children: [
              Text(
                '${ws.poles.length} mainboards',
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: ListView.builder(
            itemCount: ws.poles.length,
            itemBuilder: (context, i) {
              final p = ws.poles[i];
              final problems = ws.problems(p);
              return ListTile(
                dense: true,
                selected: identical(p, selected),
                leading: Icon(
                  p.id.isEmpty || problems.isNotEmpty
                      ? Icons.warning_amber
                      : Icons.check_circle_outline,
                  color: p.id.isEmpty || problems.isNotEmpty
                      ? Colors.orange
                      : Colors.green,
                ),
                title: Text(
                  p.id.isEmpty ? '(no Mainboard ID)' : 'Mainboard ${p.id}',
                ),
                subtitle: Text(
                  '${p['System']} · ${p['Language']} · UDP ${p['UDP Port Type'].toLowerCase()}'
                  '${problems.isEmpty ? '' : ' · ${problems.length} warning(s)'}',
                ),
                onTap: () => onTap(p),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Editor for one pole. Drop-down lists for fixed values, text fields with checks for the rest.
class PoleEditor extends StatelessWidget {
  const PoleEditor(this.ws, this.pole, {this.table, super.key});
  final Workspace ws;
  final Pole pole;

  /// null: Gated/ANPR.
  final ConfigTable? table;
  ConfigTable get t => table ?? ws.gated;

  static const _groups = <(String, List<String>)>[
    ('Mainboard', ['Mainboard ID', 'UDP Port Type', 'Language', 'System']),
    (
      'Network',
      [
        'DHCP Enabled',
        'IP Address',
        'Subnet Mask',
        'Default Gateway',
        'Primary DNS',
      ],
    ),
    ('Controller', ['Controller Location', 'Controller Image Location']),
    (
      'Domains',
      [
        'Begate Domain',
        'Controller Domain',
        'Controller Image Domain',
        'Firmware Domain',
        'Gated Log Domain',
        'Baylock Log Domain',
      ],
    ),
    (
      'TCP Ports',
      [
        'Begate TCP Port',
        'Controller TCP Port',
        'Controller Image TCP Port',
        'Firmware TCP Port',
        'Gated Log TCP Port',
        'Baylock Log TCP Port',
      ],
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final cols = box.maxWidth >= 900
            ? 3
            : box.maxWidth >= 560
            ? 2
            : 1;
        final fieldWidth = (box.maxWidth - 32 - (cols - 1) * 12) / cols;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            for (final (title, all) in _groups)
              if ([
                    for (final f in all)
                      if (t.schema.headers.contains(f)) f,
                  ]
                  case final fields when fields.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 4, bottom: 8),
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (final f in fields)
                      SizedBox(width: fieldWidth, child: _field(f)),
                  ],
                ),
                const SizedBox(height: 16),
              ],
            Text(
              'Preview: config-${pole.id.isEmpty ? '<ID>' : pole.id}.txt',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            ListenableBuilder(
              listenable: ws,
              builder: (context, _) => Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: SelectableText(
                  configText(
                    pole,
                    t.schema,
                  ).replaceAll('\r\n', '\n').trimRight(),
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _field(String column) {
    final choices = t.schema.choices[column];
    if (choices != null) {
      final value = pole[column];
      final match = choices.where(
        (c) => c.toUpperCase() == value.toUpperCase(),
      );
      final items = [...choices, if (match.isEmpty) value];
      return DropdownButtonFormField<String>(
        initialValue: match.isEmpty ? value : match.first,
        decoration: InputDecoration(
          labelText: column,
          border: const OutlineInputBorder(),
          isDense: true,
          errorText: match.isEmpty ? checkValue(column, value, t.schema) : null,
        ),
        items: [
          for (final c in items)
            DropdownMenuItem(value: c, child: Text(c.isEmpty ? '(empty)' : c)),
        ],
        onChanged: (v) => t.setValue(pole, column, v ?? ''),
      );
    }
    return _CheckedField(t, pole, column);
  }
}

class _CheckedField extends StatefulWidget {
  const _CheckedField(this.ws, this.pole, this.column);
  final ConfigTable ws;
  final Pole pole;
  final String column;

  @override
  State<_CheckedField> createState() => _CheckedFieldState();
}

class _CheckedFieldState extends State<_CheckedField> {
  late final controller = TextEditingController(
    text: widget.pole[widget.column],
  );

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final error = checkValue(widget.column, controller.text, widget.ws.schema);
    final dup =
        widget.column == 'Mainboard ID' &&
        controller.text.isNotEmpty &&
        widget.ws.poles.where((p) => p.id == controller.text).length > 1;
    final numeric =
        widget.column == 'Mainboard ID' || widget.column.endsWith('TCP Port');
    return TextField(
      controller: controller,
      keyboardType: numeric ? TextInputType.number : TextInputType.url,
      autocorrect: false,
      decoration: InputDecoration(
        labelText: widget.column,
        border: const OutlineInputBorder(),
        isDense: true,
        errorText: error ?? (dup ? 'ID used more than one time' : null),
      ),
      onChanged: (v) {
        widget.ws.setValue(widget.pole, widget.column, v);
        setState(() {});
      },
    );
  }
}

/// The sync state of the table (OTA server).
class _SyncLine extends StatelessWidget {
  const _SyncLine(this.sync);
  final TableSync sync;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([sync, account]),
    builder: (context, _) {
      final scheme = Theme.of(context).colorScheme;
      final text = !account.signedIn && sync.state.isEmpty
          ? 'Not signed in: Sign In to sync with the OTA server'
          : sync.state;
      final color = sync.failed || sync.notes.isNotEmpty
          ? scheme.error
          : scheme.onSurfaceVariant;
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(
          children: [
            if (sync.busy)
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else
              Icon(
                sync.failed || sync.notes.isNotEmpty
                    ? Icons.sync_problem
                    : account.signedIn
                    ? Icons.cloud_done_outlined
                    : Icons.cloud_off_outlined,
                size: 16,
                color: color,
              ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: color),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (sync.notes.isNotEmpty)
              TextButton(
                onPressed: () => showLines(
                  context,
                  'Rows not sent',
                  'Fix these rows. The sync sends them after the change:',
                  sync.notes,
                ),
                child: const Text('Details'),
              ),
          ],
        ),
      );
    },
  );
}
