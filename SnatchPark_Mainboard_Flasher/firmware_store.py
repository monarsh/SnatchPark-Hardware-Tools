"""Encrypted firmware store: downloaded firmware and config files, in a hidden folder.

Same format, key and folder as the Flutter Flasher (snatchpark_core firmware_store.dart).

Folder (per user, not next to the program):
  Windows  %LOCALAPPDATA%\\SnatchPark\\Flasher\\FirmwareFiles
  Linux    $XDG_DATA_HOME (or ~/.local/share)/SnatchPark/Flasher/FirmwareFiles
  macOS    ~/Library/Application Support/SnatchPark/Flasher/FirmwareFiles
Each file is "<name>.spf": b"SPF1" + nonce (12 bytes) + AES-256-GCM ciphertext + tag (16 bytes).
The associated data is b"SPF1" + the file name (UTF-8), so a renamed file does not open.

Key = SHA-256(b"SnatchPark-Flasher-store-v1" 0 secret 0 machine-ID).
  secret: from the CI secret FIRMWARE_STORE_KEY (store_secret.py, written by CI). "dev" in a local run.
  machine-ID: Windows MachineGuid, Linux /etc/machine-id, macOS IOPlatformUUID (lower case).
So a copied store does not open on another PC. This stops copying, not an expert with the program.
"""
import hashlib
import os
import re
import subprocess
import sys
from pathlib import Path

# cryptography is imported only when a file is encrypted or decrypted, so the fixture tools
# (tools/make_fixtures.py, plain python3 in CI) can import flasher_core without it.

try:
    from store_secret import SECRET          # written by CI from the secret FIRMWARE_STORE_KEY
except ImportError:
    SECRET = "dev"

EXT = ".spf"
MAGIC = b"SPF1"
STORE_DIR = ("SnatchPark", "Flasher", "FirmwareFiles")


class StoreError(Exception):
    pass


def _run(args):
    try:
        flags = getattr(subprocess, "CREATE_NO_WINDOW", 0)
        return subprocess.run(args, capture_output=True, text=True, timeout=10, creationflags=flags).stdout
    except (OSError, subprocess.SubprocessError):
        return ""


def machine_id():
    """ID of this PC (lower case, no spaces), or "" if not found."""
    if sys.platform == "win32":
        try:
            import winreg
            with winreg.OpenKey(winreg.HKEY_LOCAL_MACHINE, r"SOFTWARE\Microsoft\Cryptography", 0,
                                winreg.KEY_READ | winreg.KEY_WOW64_64KEY) as k:
                return str(winreg.QueryValueEx(k, "MachineGuid")[0]).strip().lower()
        except OSError:
            return ""
    if sys.platform == "darwin":
        m = re.search(r'"IOPlatformUUID"\s*=\s*"([^"]+)"', _run(["ioreg", "-rd1", "-c", "IOPlatformExpertDevice"]))
        return m.group(1).strip().lower() if m else ""
    for p in ("/etc/machine-id", "/var/lib/dbus/machine-id"):
        try:
            v = Path(p).read_text().strip().lower()
            if v:
                return v
        except OSError:
            pass
    return ""


def make_key(secret, mid):
    return hashlib.sha256(b"SnatchPark-Flasher-store-v1\0" + secret.encode() + b"\0" + mid.encode()).digest()


_key = None


def key():
    global _key
    if _key is None:
        _key = make_key(SECRET, machine_id())
    return _key


def store_dir():
    """The hidden folder of the encrypted firmware files (made if needed)."""
    if sys.platform == "win32":
        base = Path(os.environ.get("LOCALAPPDATA") or Path.home() / "AppData" / "Local")
    elif sys.platform == "darwin":
        base = Path.home() / "Library" / "Application Support"
    else:
        base = Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local" / "share")
    d = base.joinpath(*STORE_DIR)
    d.mkdir(parents=True, exist_ok=True)
    return d


def is_encrypted(path):
    return str(path).lower().endswith(EXT)


def plain_name(path):
    """File name without ".spf" (the name that the flasher shows and checks)."""
    n = Path(path).name
    return n[:-len(EXT)] if n.lower().endswith(EXT) else n


def plain_path(path):
    """Same folder, file name without ".spf" (for suffix, stem and name checks)."""
    p = Path(path)
    return p.with_name(plain_name(p))


def encrypt(name, data, k=None, nonce=None):
    from cryptography.hazmat.primitives.ciphers.aead import AESGCM
    nonce = nonce or os.urandom(12)
    return MAGIC + nonce + AESGCM(k or key()).encrypt(nonce, bytes(data), MAGIC + name.encode())


def decrypt(name, blob, k=None):
    if len(blob) < 4 + 12 + 16 or blob[:4] != MAGIC:
        raise StoreError(f"{name}: not a SnatchPark store file")
    from cryptography.exceptions import InvalidTag
    from cryptography.hazmat.primitives.ciphers.aead import AESGCM
    try:
        return AESGCM(k or key()).decrypt(blob[4:16], blob[16:], MAGIC + name.encode())
    except InvalidTag:
        raise StoreError(f"{name}: cannot open (made on another PC or by another build). "
                         "Download the firmwares again.") from None


def read_file(path):
    """Bytes of a file: decrypted if it is a store file (.spf), else as it is. OSError if missing."""
    p = Path(path)
    data = p.read_bytes()
    if is_encrypted(p):
        try:
            return decrypt(plain_name(p), data)
        except StoreError as e:
            raise OSError(str(e)) from None
    return data


def write_file(folder, name, data):
    """Write data as folder/<name>.spf (encrypted), in one step (temporary file, then rename)."""
    target = Path(folder) / (name + EXT)
    tmp = target.with_name(target.name + ".part")
    tmp.write_bytes(encrypt(name, data))
    os.replace(tmp, target)
    return target


def read_named(folder, name):
    """Decrypted bytes of folder/<name>.spf, or None if missing or not readable."""
    try:
        return read_file(Path(folder) / (name + EXT))
    except OSError:
        return None
