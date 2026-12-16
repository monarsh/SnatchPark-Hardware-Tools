/// Progress of a Flash, Erase Chip or Detect run. Same rules as `Progress` in the Python
/// `flasher_core.py` (PySide6 Flasher).
///
/// Steps: each CLI command (-r read, -e erase, -w write, -v verify; a run without one = connect)
/// is one step. A step ends on a step line of the CLI output, or when the next CLI run starts.
/// In a step, the bar moves by the CLI percent ("[=====   ]  45%"). With no percent (erase,
/// connect), the bar moves by time, up to 90 % of the step.
library;

import 'dart:math' as math;

/// Output lines that close one step.
const stepLines = [
  'Erasing internal memory sector',
  'File download complete',
  'Download verified successfully',
];

final _percent = RegExp(r'(\d{1,3})\s*%');
final _letter = RegExp('[A-Za-z]');

/// The percent of a progress bar line, or null if the line is not only a progress bar.
int? progressPercent(String line) {
  final m = _percent.allMatches(line).toList();
  if (m.isEmpty) return null;
  if (_letter.hasMatch(line.replaceAll(_percent, ''))) return null;
  return int.parse(m.last.group(1)!).clamp(0, 100);
}

/// Windows CLI bar: block characters only, no percent. About 100 blocks = 100 % (in more lines).
const barBlocks = '\u2588\u2593\u2592\u2591\u25a0';

/// The number of blocks of a Windows bar line, or null if the line is not only blocks.
int? blockCount(String line) {
  final t = line.trim();
  if (t.isEmpty || t.split('').any((c) => !barBlocks.contains(c))) return null;
  return t.length;
}

/// The steps (actions) of one CLI run.
List<String> runActions(List<String> args) {
  final out = <String>[];
  for (var i = 0; i < args.length; i++) {
    switch (args[i]) {
      case '-r':
        out.add('Reading');
      case '-e':
        out.add(
          i + 1 < args.length && args[i + 1] == 'all'
              ? 'Erasing the full chip'
              : 'Erasing',
        );
      case '-w':
        out.add('Writing');
      case '-v':
        out.add('Verifying');
    }
  }
  return out.isEmpty ? ['Connecting'] : out;
}

/// The bar never moves back in one operation. Times: [DateTime].
class RunProgress {
  int steps = 1;
  int done = 0;
  int? percent;
  List<String> _actions = const ['Starting'];
  DateTime _begin = DateTime.now();
  DateTime _stepStart = DateTime.now();
  int _runBase = 0;
  double _tau = 3;
  double _shown = 0;
  int _blocks = 0;

  bool get _noRun => _actions.length == 1 && _actions.first == 'Starting';

  /// The action of the running step: from the CLI command, not from the output text.
  String get action =>
      _actions[(done - _runBase).clamp(0, _actions.length - 1)];

  /// A new operation with [total] steps (it grows if a run has more).
  void start(int total, DateTime now) {
    steps = math.max(total, 1);
    done = 0;
    percent = null;
    _actions = const ['Starting'];
    _begin = now;
    _stepStart = now;
    _runBase = 0;
    _tau = 3;
    _shown = 0;
    _blocks = 0;
  }

  /// A CLI run starts: the steps of the run before it are done.
  void command(List<String> args, DateTime now) {
    if (!_noRun) {
      done = math.min(math.max(done, _runBase + _actions.length), steps);
    }
    _actions = runActions(args);
    _runBase = done;
    steps = math.max(steps, _runBase + _actions.length);
    percent = null;
    _blocks = 0;
    _stepStart = now;
    _tau = action == 'Erasing the full chip' ? 10 : 3;
  }

  /// One output line. Returns true if the line is only a progress bar (not for the log).
  bool line(String line, DateTime now) {
    final p = progressPercent(line);
    if (p != null) {
      percent = p;
      return true;
    }
    final b = blockCount(line);
    if (b != null) {
      _blocks += b;
      percent = math.min(_blocks, 100);
      return true;
    }
    if (stepLines.any(line.contains) && !_noRun) {
      done = math.min(math.min(done + 1, _runBase + _actions.length), steps);
      percent = null;
      _blocks = 0;
      _stepStart = now;
    }
    return false;
  }

  /// The end of the operation.
  void finish(bool ok) {
    if (ok) done = steps;
    percent = null;
  }

  double _part(DateTime now) {
    if (percent != null) return percent! / 100;
    final t = now.difference(_stepStart).inMicroseconds / 1e6;
    return 0.9 * (1 - math.exp(-t / _tau));
  }

  /// 0..1 for the bar.
  double value(DateTime now) {
    if (done >= steps) return 1;
    final v = ((done + math.min(_part(now), 0.999)) / steps).clamp(0.0, 0.99);
    _shown = math.max(_shown, v);
    return _shown;
  }

  /// "Step 3 of 7: Writing 45 % (12 s)".
  String text(DateTime now) {
    final s = now.difference(_begin).inSeconds;
    final step = math.min(done + 1, steps);
    final p = percent == null ? '' : ' $percent %';
    return 'Step $step of $steps: $action$p ($s s)';
  }
}
