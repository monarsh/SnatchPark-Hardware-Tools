import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import 'workspace.dart';

/// Pick files and read their bytes. Returns (name, bytes) pairs. Empty = cancel.
Future<List<(String, List<int>)>> pickFilesWithBytes(
  List<String> extensions, {
  String? title,
  String? folder,
}) async {
  final files = await FilePicker.pickFiles(
    dialogTitle: title,
    initialDirectory: folder,
    type: FileType.custom,
    allowedExtensions: extensions,
  );
  return [for (final f in files) (f.name, await f.xFile.readAsBytes())];
}

/// Save bytes with the system "save as" dialog (on the web: download).
Future<bool> saveBytes(
  BuildContext context,
  String fileName,
  List<int> bytes,
  String mime, {
  String? folder,
}) async {
  try {
    final uri = await FilePicker.saveFile(
      fileName: fileName,
      bytes: Uint8List.fromList(bytes),
      mimeType: mime,
      dialogTitle: 'Save $fileName',
      initialDirectory: folder,
    );
    return uri != null;
  } catch (e) {
    if (context.mounted) showMessage(context, 'Save failed: $e');
    return false;
  }
}

void showMessage(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

Future<void> showReport(
  BuildContext context,
  String title,
  Report r,
  String where,
) {
  return showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${r.done} file(s) written to:\n$where'),
              if (r.messages.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  '${r.messages.length} warning(s):',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                for (final m in r.messages)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Text(
                      m,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK')),
      ],
    ),
  );
}

Widget _lines(String text, List<String> lines) => SizedBox(
  width: 560,
  child: SingleChildScrollView(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(text),
        if (lines.isNotEmpty) const SizedBox(height: 12),
        for (final l in lines)
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Text(
              l,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
          ),
      ],
    ),
  ),
);

/// A message with a list of lines (for example the results of a push).
Future<void> showLines(
  BuildContext context,
  String title,
  String text,
  List<String> lines,
) => showDialog<void>(
  context: context,
  builder: (c) => AlertDialog(
    title: Text(title),
    content: _lines(text, lines),
    actions: [
      TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK')),
    ],
  ),
);

/// [confirm] with a list of lines.
Future<bool> confirmLines(
  BuildContext context,
  String title,
  String text,
  List<String> lines,
) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: _lines(text, lines),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(c, true),
          child: const Text('Send'),
        ),
      ],
    ),
  );
  return ok ?? false;
}

Future<bool> confirm(BuildContext context, String title, String text) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Text(text),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(c, true),
          child: const Text('OK'),
        ),
      ],
    ),
  );
  return ok ?? false;
}

/// Toolbar button. On narrow screens the caller puts actions in a menu instead.
class ToolButton extends StatelessWidget {
  const ToolButton(
    this.icon,
    this.label,
    this.onPressed, {
    super.key,
    this.primary = false,
  });
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool primary;

  @override
  Widget build(BuildContext context) => primary
      ? FilledButton.icon(
          onPressed: onPressed,
          icon: Icon(icon, size: 18),
          label: Text(label),
        )
      : OutlinedButton.icon(
          onPressed: onPressed,
          icon: Icon(icon, size: 18),
          label: Text(label),
        );
}

/// One toolbar action: a button on wide screens, a menu item on narrow screens.
class ToolAction {
  const ToolAction(
    this.icon,
    this.label,
    this.onPressed, {
    this.primary = false,
    this.pinned = false,
  });
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool primary;

  /// Narrow screens: show as an icon button, not in the "more" menu.
  final bool pinned;
}

/// Wide: all actions as buttons. Narrow: primary actions as buttons, the rest in a "more" menu.
class Toolbar extends StatelessWidget {
  const Toolbar(this.actions, {super.key});
  final List<ToolAction> actions;

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < 700;
    if (!narrow) {
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final a in actions)
            ToolButton(a.icon, a.label, a.onPressed, primary: a.primary),
        ],
      );
    }
    final main = actions.where((a) => a.primary).toList();
    final pinned = actions.where((a) => !a.primary && a.pinned).toList();
    final rest = actions.where((a) => !a.primary && !a.pinned).toList();
    return Row(
      children: [
        for (final a in pinned)
          IconButton.outlined(
            tooltip: a.label,
            icon: Icon(a.icon),
            onPressed: a.onPressed,
          ),
        if (pinned.isNotEmpty) const SizedBox(width: 8),
        for (final a in main)
          Expanded(
            child: ToolButton(a.icon, a.label, a.onPressed, primary: true),
          ),
        PopupMenuButton<int>(
          tooltip: 'More',
          icon: const Icon(Icons.more_vert),
          itemBuilder: (_) => [
            for (var i = 0; i < rest.length; i++)
              PopupMenuItem(
                value: i,
                enabled: rest[i].onPressed != null,
                child: ListTile(
                  leading: Icon(rest[i].icon),
                  title: Text(rest[i].label),
                  dense: true,
                ),
              ),
          ],
          onSelected: (i) => rest[i].onPressed?.call(),
        ),
      ],
    );
  }
}
