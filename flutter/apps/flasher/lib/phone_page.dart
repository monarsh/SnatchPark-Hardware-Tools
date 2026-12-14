/// Android Flasher, phase 6a: "Detect Board" over an ST-LINK/V2 (USB OTG). Go/no-go test.
/// Read, erase and write come in phases 6b-6d.
library;

import 'package:material_ui/material_ui.dart';
import 'package:snatchpark_core/snatchpark_core.dart';

import 'flasher_state.dart' show modes, freqs;

class PhonePage extends StatefulWidget {
  const PhonePage(this.programmer, {super.key, required this.title});
  final Programmer programmer;
  final String title;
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

  @override
  Widget build(BuildContext context) {
    final ok = board != null;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Test build (phase 6a): Detect Board only. Connect the ST-LINK/V2 with a USB OTG '
            'cable. Flashing from a phone comes later: use the desktop Flasher.',
          ),
          const SizedBox(height: 16),
          Row(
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
          FilledButton(
            onPressed: busy ? null : _detect,
            child: Text(busy ? 'Detecting...' : 'Detect Board'),
          ),
          const SizedBox(height: 12),
          Text(
            ok ? '$label\n$board' : label,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: ok ? const Color(0xFF1A7F37) : null,
            ),
          ),
          const SizedBox(height: 12),
          const Text('Log:'),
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
