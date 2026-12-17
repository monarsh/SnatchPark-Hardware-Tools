import 'package:material_ui/material_ui.dart';
import 'package:snatchpark_core/snatchpark_core.dart';

import 'ui_util.dart';
import 'workspace.dart';

/// Internal Config tab: config-*.txt files -> `InternalConfig-<ID>.hex` (Intel HEX).
/// The list has the config files in Config_Files, the files from "Generate Config Files",
/// and the files the user adds.
class InternalTab extends StatefulWidget {
  const InternalTab(this.ws, {super.key});
  final Workspace ws;

  @override
  State<InternalTab> createState() => _InternalTabState();
}

class _InternalTabState extends State<InternalTab> {
  late final addressCtl = TextEditingController(text: widget.ws.address);
  String? selected;

  Workspace get ws => widget.ws;

  @override
  void dispose() {
    addressCtl.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final files = await pickFilesWithBytes(
      ['txt'],
      title: 'Add config files',
      folder: ws.store.dialogFolder,
    );
    for (final (name, bytes) in files) {
      ws.addConfigFile(name, bytes);
    }
  }

  Future<void> _clear() async {
    if (await confirm(
      context,
      'Clear All',
      'Remove all ${ws.configFiles.length} files from the list?\n'
          'The files in Config_Files are not deleted.',
    )) {
      ws.clearConfigFiles();
    }
  }

  Future<void> _generate() async {
    if (ws.configFiles.isEmpty) {
      showMessage(
        context,
        'No config files. Generate them in the SD Card tab, or click Add Files.',
      );
      return;
    }
    ws.address = addressCtl.text;
    final r = await ws.generateHex();
    if (mounted) {
      await showReport(
        context,
        'Generate HEX',
        r,
        '${ws.store.location}/Config_Files',
      );
    }
  }

  String? get _addressError {
    try {
      parseHexAddress(addressCtl.text);
      return null;
    } on FormatException {
      return 'Hex address, for example 0x08004000';
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ws,
      builder: (context, _) {
        if (selected != null && !ws.configFiles.containsKey(selected)) {
          selected = null;
        }
        final names = ws.configFiles.keys.toList();
        return Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Toolbar([
                ToolAction(
                  Icons.note_add_outlined,
                  'Add Files',
                  _add,
                  pinned: true,
                ),
                ToolAction(
                  Icons.refresh,
                  'Reload Folder',
                  ws.reloadConfigFiles,
                ),
                ToolAction(
                  Icons.delete_outline,
                  'Remove Selected',
                  selected == null
                      ? null
                      : () => ws.removeConfigFile(selected!),
                ),
                ToolAction(
                  Icons.clear_all,
                  'Clear All',
                  names.isEmpty ? null : _clear,
                ),
                ToolAction(
                  Icons.play_arrow,
                  'Generate HEX',
                  _addressError == null ? _generate : null,
                  primary: true,
                ),
              ]),
              const SizedBox(height: 12),
              Row(
                children: [
                  SizedBox(
                    width: 260,
                    child: TextField(
                      controller: addressCtl,
                      decoration: InputDecoration(
                        labelText: 'Base address',
                        helperText: 'Default 0x08004000',
                        border: const OutlineInputBorder(),
                        isDense: true,
                        errorText: _addressError,
                      ),
                      onChanged: (v) => setState(() => ws.address = v),
                    ),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: () => setState(() {
                      addressCtl.text = '0x08004000';
                      ws.address = addressCtl.text;
                    }),
                    child: const Text('Default'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Expanded(
                child: Card(
                  child: names.isEmpty
                      ? const Center(
                          child: Padding(
                            padding: EdgeInsets.all(16),
                            child: Text(
                              'No config files.\nGenerate them in the SD Card tab, or click Add Files.',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        )
                      : ListView.separated(
                          itemCount: names.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (context, i) => _row(names[i]),
                        ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _row(String name) {
    final bytes = ws.configFiles[name]!;
    String info;
    var bad = false;
    try {
      final h = makeInternalHex(bytes);
      info =
          'ID ${h.id} → ${h.fileName} · payload ${h.payload.length} bytes · '
          'CRC16 0x${h.crc.toRadixString(16).toUpperCase().padLeft(4, '0')}';
    } on InternalHexError catch (e) {
      info = e.message;
      bad = true;
    }
    return ListTile(
      dense: true,
      selected: name == selected,
      leading: Icon(
        bad ? Icons.error_outline : Icons.description_outlined,
        color: bad ? Colors.red : null,
      ),
      title: Text(name),
      subtitle: Text(info),
      onTap: () => setState(() => selected = name),
    );
  }
}
