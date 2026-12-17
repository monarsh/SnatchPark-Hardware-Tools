#!/usr/bin/env python3
"""Make tests/fixtures from the Python/bash tools. The Dart tests must give the same bytes.

The bash scripts give the same output as the PySide6 GUI (tested, see the handover).
Run on Linux or macOS (bash 4+):  python3 tools/make_fixtures.py
Check only (CI):                  python3 tools/make_fixtures.py --check

Layout:
  tests/fixtures/config/<case>/input.csv           SD Card input
  tests/fixtures/config/<case>/expected/*.txt|.hex SD script output (+ -x Internal HEX)
  tests/fixtures/internal/<case>/input/*.txt       Internal input
  tests/fixtures/internal/<case>/address.txt       base address
  tests/fixtures/internal/<case>/expected/*.hex    Internal script output (empty = all refused)
  tests/fixtures/flasher/...                       Python flasher_core results (tools/flasher_fixtures.py)
"""
import filecmp
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

import flasher_fixtures

ROOT = Path(__file__).resolve().parent.parent
CG = ROOT / "SnatchPark_Mainboard_Config_Generator"
SD_SH = CG / "SnatchPark_Mainboard_SDCard_Config_Generator.sh"
INT_SH = CG / "SnatchPark_Mainboard_Internal_Config_Generator.sh"
OUT = ROOT / "tests" / "fixtures"

HEADER = ["Mainboard ID", "UDP Port Type", "Language", "System", "Controller Location",
          "Controller Image Location", "DHCP Enabled", "IP Address", "Subnet Mask",
          "Default Gateway", "Primary DNS", "Begate Domain", "Controller Domain",
          "Controller Image Domain", "Firmware Domain", "Gated Log Domain", "Begate TCP Port",
          "Controller TCP Port", "Controller Image TCP Port", "Firmware TCP Port", "Gated Log TCP Port"]


def rows_of(csv_bytes):
    lines = csv_bytes.decode().replace("\r\n", "\n").split("\n")
    return [l.split(",") for l in lines if l]


def to_csv(rows, eol="\r\n"):
    return (eol.join(",".join(r) for r in rows) + eol).encode()


def config_cases():
    cur = (CG / "list.csv").read_bytes()
    # 35-pole list.csv from git 20000b1 (CI checkout is shallow, so it is a file here).
    old35 = (ROOT / "tools" / "fixture_inputs" / "list_35_poles.csv").read_bytes()
    rows = rows_of(old35)
    head, body = rows[0], rows[1:]
    cases = {
        "list_current": cur,
        "list_35_poles": old35,
        "lf_line_ends": to_csv(rows, "\n"),
        "hash_header_and_comments": to_csv([["#" + head[0]] + head[1:], ["# comment row"]] + body[:3]
                                           + [[""] * len(head)] + body[3:5]),
    }
    # Reverse column order.
    order = list(reversed(range(len(head))))
    cases["columns_reversed"] = to_csv([[r[i] for i in order] for r in rows[:6]])
    # Only some columns: the rest get the default values.
    keep = [0, 2, 7, 11]
    cases["missing_columns"] = to_csv([[r[i] for i in keep] for r in rows[:6]])
    # v4.0 names Master * -> Begate *.
    h2 = ["Master Domain" if c == "Begate Domain" else "Master TCP Port" if c == "Begate TCP Port" else c
          for c in head]
    cases["v4_master_alias"] = to_csv([h2] + body[:3])
    # Before v1.1.0-rc28 the first column was "Pole ID": still read.
    cases["old_pole_id_header"] = to_csv([["Pole ID"] + head[1:]] + body[:3])
    # No header: GUI column order.
    cases["no_header"] = to_csv(body[:4])
    # Unknown column, spaces, quotes, upper case UDP type, bad values, duplicate ID, no ID.
    r = [list(x) for x in body[:5]]
    r[0][1] = "B"
    r[1][0] = ' "' + r[1][0] + '" '
    r[1][2] = " my "
    r[2][7] = "300.1.1.1"
    r[2][16] = "70000"
    r[2][3] = "other"
    r[3][0] = r[0][0]
    r[4][0] = ""
    cases["edge_values"] = to_csv([head + ["Note"]] + [x + ["n"] for x in r])
    return cases


def internal_cases(tmp):
    """Return {case: (address, {file name: bytes})}."""
    base = b"LANGUAGE=en\r\nSYSTEM=anpr\r\nID=2016\r\nUDP_PORT_TYPE=a\r\n"
    long_text = b"".join(b"KEY%04d=%s\r\n" % (i, b"x" * 40) for i in range(120)) + b"ID=9001\r\n"
    return {
        "basic_crlf": ("0x08004000", {"config-2016.txt": base}),
        "lf_no_final_newline": ("0x08004000", {"config-2017.txt": base.replace(b"\r\n", b"\n").rstrip(b"\n")}),
        "lone_cr": ("0x08004000", {"config-2018.txt": b"ID=2018\rSYSTEM=gated\r\n"}),
        "no_id": ("0x08004000", {"config-x.txt": b"LANGUAGE=en\r\n"}),
        "unsafe_id": ("0x08004000", {"config-y.txt": b"ID= ab/c d*1 \r\nX=1\r\n"}),
        "non_ascii_refused": ("0x08004000", {"config-z.txt": "ID=1\r\nNAME=café\r\n".encode()}),
        "empty_file": ("0x08004000", {"config-e.txt": b""}),
        "crosses_64k": ("0x0800FFF0", {"config-9001.txt": long_text}),
        "address_0x08004004": ("0x08004004", {"config-2016.txt": base}),
    }


def run(cmd, cwd):
    p = subprocess.run(["bash"] + cmd, cwd=cwd, capture_output=True, text=True)
    return p.returncode, p.stdout


def build(dest):
    with tempfile.TemporaryDirectory() as t:
        t = Path(t)
        for name, data in config_cases().items():
            d = dest / "config" / name
            (d / "expected").mkdir(parents=True)
            (d / "input.csv").write_bytes(data)
            work = t / ("c_" + name)
            work.mkdir()
            run([str(SD_SH), "-y", "-x", "-o", str(work / "out"), str(d / "input.csv")], work)
            for f in sorted((work / "out").glob("*")) if (work / "out").is_dir() else []:
                shutil.copy(f, d / "expected" / f.name)
        for name, (addr, files) in internal_cases(t).items():
            d = dest / "internal" / name
            (d / "input").mkdir(parents=True)
            (d / "expected").mkdir()
            (d / "address.txt").write_text(addr + "\n")
            for fn, data in files.items():
                (d / "input" / fn).write_bytes(data)
            work = t / ("i_" + name)
            work.mkdir()
            run([str(INT_SH), "-y", "-a", addr, "-o", str(work / "out"),
                 *[str(d / "input" / fn) for fn in files]], work)
            for f in sorted((work / "out").glob("*")) if (work / "out").is_dir() else []:
                shutil.copy(f, d / "expected" / f.name)
    flasher_fixtures.build(dest)


# Not built here (frozen): flasher_flow was made by the removed tools/make_flow_fixture.py (PySide6
# Flasher, before v1.1.0-rc20); baylock holds the sample Baylock config-11.txt from the user (v1.1.0-rc29).
OWN_TOOL = ["flasher_flow", "baylock"]


def same_tree(a, b):
    c = filecmp.dircmp(a, b, ignore=OWN_TOOL)
    # Git does not store empty folders (for example expected/ of a refused input).
    def real(base, names):
        return [n for n in names if not ((base / n).is_dir() and not any((base / n).rglob("*")))]
    if real(a, c.left_only) or real(b, c.right_only) or c.diff_files or c.funny_files:
        for n in real(a, c.left_only) + real(b, c.right_only) + c.diff_files + c.funny_files:
            print("differs:", a / n)
        return False
    _, mismatch, errors = filecmp.cmpfiles(a, b, c.common_files, shallow=False)
    for n in mismatch + errors:
        print("differs:", a / n)
    return not mismatch and not errors and all(same_tree(a / s, b / s) for s in c.common_dirs)


def main():
    if "--check" in sys.argv:
        with tempfile.TemporaryDirectory() as t:
            build(Path(t))
            if not same_tree(Path(t), OUT):
                print("tests/fixtures is not the same as the Python/bash output. Run tools/make_fixtures.py.")
                sys.exit(1)
        print("fixtures OK")
        return
    OUT.mkdir(parents=True, exist_ok=True)
    for old in OUT.iterdir():
        if old.name not in OWN_TOOL:
            shutil.rmtree(old) if old.is_dir() else old.unlink()
    build(OUT)
    n = sum(1 for _ in OUT.rglob("*") if _.is_file())
    print(f"wrote {n} files to {OUT.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
