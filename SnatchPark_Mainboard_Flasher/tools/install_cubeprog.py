#!/usr/bin/env python3
"""Install STM32CubeProgrammer with no questions, from the ST installer zip.

Usage: install_cubeprog.py <ST installer zip> <work dir>
Prints the STM32CubeProgrammer folder (the folder that holds bin/) on the last line.

ST installers (2.24.0):
- Linux zip:   jre/ + SetupSTM32CubeProgrammer-<ver>.exe (IzPack jar) + .linux launcher
- Windows zip: SetupSTM32CubeProgrammer_<ver>_win64.exe = 7-Zip SFX with the same jre/ + jar
- macOS zip:   Setup...app/Contents/Resources/SetupSTM32CubeProgrammer-<ver>.exe (jar)
The jar runs in IzPack automated mode with auto.xml. The panel ids come from the
installer (resources/panelsOrder). Used by .github/workflows/cli-bundle.yml.
"""

import mmap
import os
import shutil
import subprocess
import sys
import time
import zipfile
from pathlib import Path

P = "com.st.CustomPanels"
AUTO_XML = f"""<?xml version="1.0" encoding="UTF-8" standalone="no"?>
<AutomatedInstallation langpack="eng">
<{P}.CheckedHelloPorgrammerPanel id="Hello.panel"/>
<com.izforge.izpack.panels.info.InfoPanel id="Info.panel"/>
<com.izforge.izpack.panels.licence.LicencePanel id="licence.panel"/>
<{P}.TargetProgrammerPanel id="target.panel"><installpath>{{dest}}</installpath></{P}.TargetProgrammerPanel>
<{P}.AnalyticsPanel id="analytics.panel"/>
<{P}.PacksProgrammerPanel id="Packs.panel"><pack index="0" name="Core Files" selected="true"/><pack index="1" name="STM32CubeProgrammer" selected="true"/></{P}.PacksProgrammerPanel>
<com.izforge.izpack.panels.install.InstallPanel id="Install.panel"/>
<{P}.ShortcutProgrammerPanel id="Shortcut.panel"/>
<{P}.FinishProgrammerPanel id="Finish.panel"/>
</AutomatedInstallation>
"""


def is_izpack(path):
    try:
        with zipfile.ZipFile(path) as z:
            return "resources/panelsOrder" in z.namelist()
    except (zipfile.BadZipFile, OSError):
        return False


def unpack_sfx(exe, out):
    """7-Zip SFX: the 7z archive starts after the stub. 7z extracts it."""
    with open(exe, "rb") as f, mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ) as m:
        i = m.find(b"7z\xbc\xaf\x27\x1c")
        if i < 0:
            return False
        part = out / "sfx.7z"
        with open(part, "wb") as o:
            o.write(m[i:])
    seven = shutil.which("7z") or r"C:\Program Files\7-Zip\7z.exe"
    subprocess.run([seven, "x", "-y", f"-o{out}", str(part)], check=True, stdout=subprocess.DEVNULL)
    part.unlink()
    return True


def find_java(near):
    for d in [near, *near.parents][:4]:
        for j in ("jre/bin/java", "jre/bin/java.exe", "jre/Contents/Home/bin/java"):
            if (d / j).is_file():
                return str(d / j)
    return shutil.which("java")


def main():
    zip_path, work = Path(sys.argv[1]).resolve(), Path(sys.argv[2]).resolve()
    x = work / "x"
    x.mkdir(parents=True, exist_ok=True)
    # unzip keeps file modes and symlinks (the macOS jre needs them). Python zipfile drops them.
    if os.name != "nt" and shutil.which("unzip"):
        subprocess.run(["unzip", "-q", "-o", str(zip_path), "-d", str(x)], check=True)
    else:
        with zipfile.ZipFile(zip_path) as z:
            z.extractall(x)

    def jars():
        return [p for p in sorted(x.rglob("*.exe")) if is_izpack(p)]

    found = jars()
    if not found:
        for exe in sorted(x.rglob("*.exe"), key=lambda p: p.stat().st_size, reverse=True):
            if unpack_sfx(exe, exe.parent):
                break
        found = jars()
    if not found:
        sys.exit("No IzPack installer found in " + str(zip_path))
    jar = found[0]
    java = find_java(jar.parent)
    if not java:
        sys.exit("No Java found")
    if os.name != "nt":
        os.chmod(java, 0o755)

    dest = work / "install"
    auto = work / "auto.xml"
    auto.write_text(AUTO_XML.format(dest=dest.as_posix()), encoding="utf-8")
    print(f"Installer: {jar}\nJava: {java}", flush=True)
    # The installer runs helper scripts that read files next to it (jre/), so start in its folder.
    proc = subprocess.Popen([java, "-Djava.awt.headless=true", "-jar", str(jar), str(auto)], cwd=jar.parent)
    if os.name == "nt":
        # Windows: stlink_winusb_install.bat starts the ST-LINK driver wizard (dpinst) and waits for a click.
        # The bundle does not need the driver. Stop the wizard each time it starts.
        end = time.time() + 1800
        while proc.poll() is None and time.time() < end:
            subprocess.run(["taskkill", "/F", "/T", "/IM", "dpinst_amd64.exe", "/IM", "dpinst_x86.exe"],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            time.sleep(3)
    try:
        code = proc.wait(timeout=1800)
    except subprocess.TimeoutExpired:
        proc.kill()
        code = "timeout"

    names = ("STM32_Programmer_CLI", "STM32_Programmer_CLI.exe")
    cli = [p for p in dest.rglob("STM32_Programmer_CLI*") if p.name in names and p.parent.name == "bin"]
    if not cli:
        sys.exit(f"Installer exit {code}, and no bin/STM32_Programmer_CLI in {dest}")
    if code != 0:
        # A helper step failed (driver, shortcut, jre copy). make_cli_bundle.sh tests the CLI next.
        print(f"WARNING: installer exit {code}, but the CLI files are there. Continue.", flush=True)
    print(cli[0].parent.parent.as_posix())


if __name__ == "__main__":
    main()
