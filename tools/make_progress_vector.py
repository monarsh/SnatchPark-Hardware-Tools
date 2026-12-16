#!/usr/bin/env python3
"""Test vector for the progress bar: Python (flasher_core.Progress) = Dart (progress.dart).

Writes tests/progress_vector.json: a list of events (start, command, line, finish) at fixed times,
with the bar value and text after each event. Run after a change of the progress rules:
  python3 tools/make_progress_vector.py
"""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "SnatchPark_Mainboard_Flasher"))
import flasher_core as core  # noqa: E402

BAR = "".join(f"\r[{'=' * (p // 2):<50}] {p:3d}%" for p in (0, 40, 100))
CONNECT = ["-c", "port=SWD", "freq=4000", "mode=NORMAL"]

# Flash with sector 1 (read, then 1 region + sector 1 with verify), then a chip erase that fails.
EVENTS = [
    ("start", 0.0, 7),
    ("command", 0.1, CONNECT + ["-r", "0x08004000", "0x4000", "s1.bin"]),
    ("tick", 1.0),
    ("line", 1.2, "Device ID   : 0x413"),
    ("line", 1.5, BAR),
    ("command", 2.0, CONNECT + ["-e", "[5", "11]", "-w", "a.hex", "-v", "-e", "1", "-w", "s1.bin",
                                "0x08004000", "-v", "-rst"]),
    ("tick", 3.0),
    ("line", 4.0, "Erasing internal memory sectors [5 11]"),
    ("tick", 6.5),
    ("line", 7.0, "Download in Progress:"),
    ("line", 7.5, BAR),
    ("line", 8.0, "File download complete"),
    ("line", 8.1, "Read progress:"),
    ("line", 8.2, "\u2588" * 50),
    ("line", 8.4, "\u2588" * 30),
    ("tick", 9.0),
    ("line", 9.5, "Download verified successfully"),
    ("line", 10.0, "Erasing internal memory sector 1"),
    ("finish", 12.0, True),
    ("start", 20.0, 2),
    ("command", 20.0, CONNECT + ["-r", "0x08004000", "0x4000", "b.bin"]),
    ("command", 21.0, CONNECT + ["-e", "all"]),
    ("line", 21.5, "Mass erase ..."),
    ("tick", 31.5),
    ("finish", 40.0, False),
]

p = core.Progress()
out = []
for ev in EVENTS:
    kind, t = ev[0], ev[1]
    shown = None
    if kind == "start":
        p.start(ev[2], t)
    elif kind == "command":
        p.command(ev[2], t)
    elif kind == "line":
        shown = not p.line(ev[2], t)
    elif kind == "finish":
        p.finish(ev[2])
    out.append({"event": kind, "time": t, "arg": ev[2] if len(ev) > 2 else None,
                "logged": shown, "value": round(p.value(t), 6), "text": p.text(t)})
path = ROOT / "tests" / "progress_vector.json"
path.write_text(json.dumps(out, indent=1) + "\n")
print(f"{path}: {len(out)} events")
