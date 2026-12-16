/// ST-LINK test page of the Android Flasher (USB OTG). Opened with the Tests button.
/// ST-LINK Tests page (Android): "Detect Board", "Read Sector 1" (read only) and
/// "Erase/Write Test" (sector 1: erase, then write the same data back).
library;

import 'package:crypto/crypto.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snatchpark_core/snatchpark_core.dart';

import 'flasher_state.dart' show modes, freqs;
import 'main.dart' show logButtons;

class PhonePage extends StatefulWidget {
  const PhonePage(
    this.programmer, {
    super.key,
    required this.title,
    this.logFolder,
  });
  final Programmer programmer;
  final String title;

  /// Folder for Save Log (the app folder). Null: no log buttons.
  final String? logFolder;
  @override
  State<PhonePage> createState() => _PhonePageState();
}

class _PhonePageState extends State<PhonePage> {
  String mode = modes.first;
  int freq = freqs.first;
  bool busy = false;
  String label = 'Board: not detected';
  String? board;
  final log = <String>[];

  Future<void> _detect() async {
    setState(() {
      busy = true;
      log.add('--- Detect Board ($mode, $freq kHz)');
    });
    final r = await widget.programmer.connect(Connection(mode, freq));
    final d = r.device;
    setState(() {
      busy = false;
      log.addAll(r.output.trimRight().split('\n'));
      label = d.label;
      board = d.id == null ? null : boardForDevice(d.id!);
      if (!r.ok && d.isMainboard) {
        log.add('Result: The ST-LINK reported an error. See the log.');
      } else if (!r.ok || !d.isMainboard) {
        log.add('Result: ${checkFailedMessage(d.id)}');
      } else {
        log.add('Result: OK${board == null ? '' : ' ($board)'}');
      }
    });
  }

  /// Read sector 1 (16 KB at 0x08004000). Read only. Log the SHA-256 to compare with a
  /// CLI read (STM32_Programmer_CLI -r 0x08004000 0x4000 file.bin).
  Future<void> _readSector1() async {
    setState(() {
      busy = true;
      log.add('--- Read Sector 1 ($mode, $freq kHz)');
    });
    final r = await widget.programmer.readSector1(
      Connection(mode, freq),
      'read',
    );
    final d = r.step.device;
    final data = r.data;
    setState(() {
      busy = false;
      log.addAll(r.step.output.trimRight().split('\n'));
      if (d.id != null) {
        label = d.label;
        board = boardForDevice(d.id!);
      }
      if (r.step.ok && data != null) {
        final empty = data.every((b) => b == 0xFF);
        log.add('SHA-256         : ${sha256.convert(data)}');
        final cfg = sector1ConfigProblem(data);
        final empty4 = data.sublist(0, 4).every((b) => b == 0xFF);
        log.add(
          'Config          : ${cfg != null ? 'BAD ($cfg)' : (empty4 ? 'empty' : 'OK (CRC good)')}',
        );
        log.add(
          empty
              ? 'Sector 1        : empty (all 0xFF)'
              : 'App metadata    : ${readMetadata(data)}',
        );
        log.add(
          'Result: OK. Sector 1 read (${data.length} bytes). Nothing was changed.',
        );
      } else {
        log.add('Result: Read failed. See the log. Nothing was changed.');
      }
    });
  }

  /// Erase/Write Test: erase sector 1 and write its data back (the board data stays the same).
  Future<void> _writeTest() async {
    final p = widget.programmer;
    if (p is! UsbProgrammer) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Erase/Write Test'),
        content: const Text(
          'This test changes the flash of the board:\n\n'
          '1. Read sector 1 (0x08004000, 16 KB) 2 times and save a backup.\n'
          '2. Erase sector 1 and check that it is empty.\n'
          '3. Write the backup back and check it.\n'
          '4. Reset the board.\n\n'
          'Sector 1 has the internal config. Do not disconnect the cable or the power '
          'during the test. Continue?',
        ),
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
    );
    if (yes != true) return;
    setState(() {
      busy = true;
      log.add('--- Erase/Write Test, sector 1 ($mode, $freq kHz)');
    });
    final r = await p.sector1WriteTest(Connection(mode, freq));
    setState(() {
      busy = false;
      log.addAll(r.output.trimRight().split('\n'));
      log.add(
        r.ok
            ? 'Result: OK. Sector 1 was erased and written back. The data is the same.'
            : 'Result: FAILED. See the log.',
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final ok = board != null;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'ST-LINK tests: Detect Board, Read Sector 1 (read only) and the Erase/Write Test '
            'of sector 1 (the data stays the same). Connect the ST-LINK/V2 with a USB OTG '
            'cable. To flash firmware, use the main screen.',
          ),
          const SizedBox(height: 16),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('Mode: '),
              DropdownButton<String>(
                value: mode,
                items: [
                  for (final m in modes)
                    DropdownMenuItem(value: m, child: Text(m)),
                ],
                onChanged: busy ? null : (v) => setState(() => mode = v!),
              ),
              const SizedBox(width: 16),
              const Text('kHz: '),
              DropdownButton<int>(
                value: freq,
                items: [
                  for (final f in freqs)
                    DropdownMenuItem(value: f, child: Text('$f')),
                ],
                onChanged: busy ? null : (v) => setState(() => freq = v!),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton(
                onPressed: busy ? null : _detect,
                child: const Text('Detect Board'),
              ),
              OutlinedButton(
                onPressed: busy ? null : _readSector1,
                child: const Text('Read Sector 1'),
              ),
              if (widget.programmer is UsbProgrammer)
                OutlinedButton(
                  onPressed: busy ? null : _writeTest,
                  child: const Text('Erase/Write Test'),
                ),
            ],
          ),
          if (busy) ...[
            const SizedBox(height: 8),
            const LinearProgressIndicator(),
          ],
          const SizedBox(height: 12),
          Text(
            ok ? '$label\n$board' : label,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: ok ? const Color(0xFF1A7F37) : null,
            ),
          ),
          const SizedBox(height: 12),
          if (widget.logFolder == null)
            const Text('Log:')
          else
            logButtons(
              context,
              'Log:',
              log,
              widget.logFolder!,
              (l) => setState(() => log.add(l)),
              onClear: busy ? null : () => setState(log.clear),
            ),
          Container(
            margin: const EdgeInsets.only(top: 4),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(border: Border.all(color: Colors.grey)),
            child: SelectableText(
              log.join('\n'),
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}
