"""Download all firmware files from the SnatchPark OTA server into the firmware store.

API (see monarsh/Mainboard-OTA-Firmware docs/FLASHER_API.md):
  GET <base>/api/flasher/firmwares            list of all files, newest first
  GET <base>/api/flasher/firmwares/<id>/file  one file (X-Firmware-SHA256 header)
Every request sends "Authorization: Bearer spf_...".

Files keep the server file name. A file with the same name is overwritten.
Other files in the folder stay. The server data of each file (kind, version,
display type, ...) goes into firmware_index.json, so the flasher
can list a file with any name under the correct region and board.

Internal configs (HEX only): GET <base>/api/flasher/configs lists the mainboard configs (mb_id),
GET <base>/api/flasher/configs/<mb_id>/hex gives InternalConfig-<mb_id>.hex
(X-Config-CRC16 header). They go into InternalConfigs.

Since v1.1.0-rc4 the folder is the hidden, encrypted store (firmware_store.py): each file
is "<name>.spf", the index too. The names in the index and the log are the server names.
"""
import hashlib
import json
import os
import re
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

import firmware_store as store

# FLASHER_API.md: production base is /mbfirmware. The old path /firmware answers 308 to it.
OLD_BASE_URL = "https://fware.snatchpark.com/firmware"
BASE_URL = os.environ.get("SNATCHPARK_FIRMWARE_URL", "https://fware.snatchpark.com/mbfirmware")


def server_base(url):
    """The base URL to use: the old default path is changed to /mbfirmware."""
    u = (url or "").strip().rstrip("/")
    if not u:
        return BASE_URL.rstrip("/")
    return "https://fware.snatchpark.com/mbfirmware" if u == OLD_BASE_URL else u
INDEX_NAME = "firmware_index.json"
CONFIG_DIR = "InternalConfigs"
USER_AGENT = "SnatchPark-Mainboard-Flasher"
INDEX_KEYS = ("id", "kind", "version", "format", "file_size", "crc16", "sha256",
              "system", "display_type", "ota", "uploaded_at")

HTTP_MESSAGES = {
    400: "bad filter",
    401: "API key is wrong or deleted",
    404: "no firmware with this id, or its file is missing on the server",
    429: "too many wrong keys from this address. Wait 15 minutes",
    500: "the file on the server does not match its checksum",
    502: "the server could not read the file from S3. Try again",
}


class DownloadError(Exception):
    def __init__(self, message, status=None):
        super().__init__(message)
        self.status = status


def crc16_modbus(data):
    crc = 0xFFFF
    for b in data:
        crc ^= b
        for _ in range(8):
            crc = (crc >> 1) ^ 0xA001 if crc & 1 else crc >> 1
    return crc


def _get(url, key, timeout=120):
    req = urllib.request.Request(url, headers={
        "Authorization": f"Bearer {key}",
        "User-Agent": USER_AGENT,
        "Accept": "application/json, application/octet-stream",
    })
    try:
        with urllib.request.urlopen(req, timeout=timeout) as res:
            return res.read(), res.headers
    except urllib.error.HTTPError as e:
        try:
            detail = json.loads(e.read().decode(errors="replace")).get("error", "")
        except Exception:
            detail = ""
        msg = HTTP_MESSAGES.get(e.code, "server error")
        raise DownloadError(f"HTTP {e.code}: {msg}" + (f" ({detail})" if detail else ""), e.code) from None
    except urllib.error.URLError as e:
        raise DownloadError(f"cannot connect to {urllib.parse.urlsplit(url).netloc}: {e.reason}") from None
    except TimeoutError:
        raise DownloadError("the server did not answer in time") from None


def list_firmwares(key, base=BASE_URL, **filters):
    q = urllib.parse.urlencode({k: v for k, v in filters.items() if v})
    body, _ = _get(f"{base.rstrip('/')}/api/flasher/firmwares" + (f"?{q}" if q else ""), key)
    try:
        items = json.loads(body)
    except ValueError:
        raise DownloadError("the server answer is not JSON") from None
    if not isinstance(items, list):
        raise DownloadError("the server answer is not a list")
    return items


def safe_name(name):
    """File name only (no folder), with no characters that Windows refuses."""
    name = Path(str(name)).name
    name = re.sub(r'[<>:"/\\|?*\x00-\x1f]', "_", name).strip(" .")
    return name


def load_index(folder):
    raw = store.read_named(folder, INDEX_NAME)
    try:
        data = json.loads(raw.decode("utf-8")) if raw is not None else {}
        return data if isinstance(data, dict) else {}
    except ValueError:
        return {}


def _save_index(folder, index):
    store.write_file(folder, INDEX_NAME, json.dumps(index, indent=2, sort_keys=True).encode("utf-8"))


def _sha256_named(folder, name):
    """SHA-256 of the decrypted store file folder/<name>.spf, or "" if missing or not readable."""
    data = store.read_named(folder, name)
    return "" if data is None else hashlib.sha256(data).hexdigest()


KEEP_VERSIONS = 5   # newest versions kept per kind and board (user decision 2026-12-16)


def _version_numbers(v):
    return [int(x) for x in re.findall(r"\d+", v)] or [0]


def newest_firmwares(items, keep=KEEP_VERSIONS):
    """The files of the keep newest versions for each kind and board (same as Dart newestFirmwares).

    Group = kind, display type and system. All formats (.hex, .bin) of a kept version are kept.
    Newest = highest version number; the same number: the newer upload (the list is newest
    upload first). An item that is not a dict is kept. The order of items stays.
    """
    def text(v):
        return "" if v is None else str(v).strip()

    def group(m):
        return (text(m.get("kind")), text(m.get("display_type")), text(m.get("system")))

    versions = {}
    for it in items:
        if isinstance(it, dict):
            lst = versions.setdefault(group(it), [])
            v = text(it.get("version"))
            if v not in lst:
                lst.append(v)
    kept = {}
    for g, lst in versions.items():
        order = sorted(range(len(lst)), key=lambda i: ([-x for x in _version_numbers(lst[i])], i))
        kept[g] = {lst[i] for i in order[:keep]}
    return [it for it in items
            if not isinstance(it, dict) or text(it.get("version")) in kept[group(it)]]


def download_all(key, folder, base=BASE_URL, log=print, progress=None, should_stop=None):
    """Download the files of the 5 newest versions per kind and board. Returns (downloaded, same, failed).

    A file that is already in the folder with the same SHA-256 is not downloaded again.
    A file with the same name and other data is overwritten. When all files are OK (no failure,
    not stopped), the files in the index that are not kept now are deleted.
    """
    folder = Path(folder)
    folder.mkdir(parents=True, exist_ok=True)
    all_items = list_firmwares(key, base)
    items = newest_firmwares(all_items)
    log(f"Server has {len(all_items)} firmware file(s). The {KEEP_VERSIONS} newest versions per kind "
        f"and board: {len(items)} file(s).")
    stopped = False
    kept_names = set()
    index = load_index(folder)
    downloaded = same = failed = 0
    for n, fw in enumerate(items, 1):
        if should_stop and should_stop():
            log("Stopped.")
            stopped = True
            break
        if progress:
            progress(n - 1, len(items))
        name = safe_name("" if fw.get("file_name") is None else fw.get("file_name"))
        fid = fw.get("id")
        want = str(fw.get("sha256", "")).lower()
        if not name or fid is None:
            log(f"SKIP  file without a name or id: {fw!r}")
            failed += 1
            continue
        entry = {k: fw.get(k) for k in INDEX_KEYS}
        kept_names.add(name)
        try:
            if want and _sha256_named(folder, name) == want:
                index[name] = entry
                same += 1
                log(f"SAME  {name} (v{fw.get('version')})")
                continue
            body, headers = _get(f"{base.rstrip('/')}/api/flasher/firmwares/{int(fid)}/file", key)
            got = hashlib.sha256(body).hexdigest()
            head = (headers.get("X-Firmware-SHA256") or "").lower()
            if head and got != head:
                raise DownloadError("SHA-256 does not match X-Firmware-SHA256")
            if want and got != want:
                raise DownloadError("SHA-256 does not match the file list")
            crc = headers.get("X-Firmware-CRC16") or fw.get("crc16")
            if crc and int(str(crc), 16) != crc16_modbus(body):
                raise DownloadError("CRC16 does not match")
            store.write_file(folder, name, body)       # overwrite a file with the same name
            index[name] = entry
            downloaded += 1
            log(f"OK    {name} (v{fw.get('version')}, {fw.get('kind')}, "
                f"{fw.get('display_type') or '-'}, {len(body)} bytes)")
        except DownloadError as e:
            failed += 1
            log(f"FAIL  {name}: {e}")
            if e.status in (401, 429):
                raise
        except OSError as e:
            failed += 1
            log(f"FAIL  {name}: {e}")
    if failed == 0 and not stopped:
        # Delete the older files: only the kept versions stay in the store.
        for name in sorted(index):
            if name in kept_names:
                continue
            try:
                (folder / (name + store.EXT)).unlink(missing_ok=True)
                del index[name]
                log(f"DEL   {name} (older version)")
            except OSError as e:
                log(f"FAIL  delete {name}: {e}")
    elif any(n not in kept_names for n in index):
        log("Older files are not deleted: a download failed or was stopped.")
    _save_index(folder, index)
    if progress:
        progress(len(items), len(items))
    return downloaded, same, failed


def list_configs(key, base=BASE_URL):
    body, _ = _get(f"{base.rstrip('/')}/api/flasher/configs", key)
    try:
        items = json.loads(body)
    except ValueError:
        raise DownloadError("the server answer is not JSON") from None
    if not isinstance(items, list):
        raise DownloadError("the server answer is not a list")
    return items


def download_configs(key, folder, base=BASE_URL, log=print, progress=None, should_stop=None):
    """Download the internal config HEX of every mainboard (mb_id) into folder. Returns (downloaded, same, failed).

    Only InternalConfig-<mb_id>.hex is downloaded (no config-<ID>.txt).
    A file with the same bytes is not written again. Other files stay.
    """
    folder = Path(folder)
    folder.mkdir(parents=True, exist_ok=True)
    items = list_configs(key, base)
    log(f"Server has {len(items)} internal config(s).")
    downloaded = same = failed = 0
    for n, cfg in enumerate(items, 1):
        if should_stop and should_stop():
            log("Stopped.")
            break
        if progress:
            progress(n - 1, len(items))
        # Server v2.0.0+: mb_id (Mainboard ID). Older servers: pole_id.
        mb = None
        if isinstance(cfg, dict):
            mb = cfg.get("mb_id") if cfg.get("mb_id") is not None else cfg.get("pole_id")
        mb = "" if mb is None else str(mb).strip()
        if not mb or safe_name(mb) != mb:
            log(f"SKIP  config without a valid mb_id: {cfg!r}")
            failed += 1
            continue
        name = f"InternalConfig-{mb}.hex"
        try:
            body, headers = _get(f"{base.rstrip('/')}/api/flasher/configs/{urllib.parse.quote(mb)}/hex", key)
            crc = headers.get("X-Config-CRC16")
            if crc and int(str(crc), 16) != crc16_modbus(body):
                raise DownloadError("CRC16 does not match")
            if store.read_named(folder, name) == body:
                same += 1
                log(f"SAME  {name}")
                continue
            store.write_file(folder, name, body)
            downloaded += 1
            log(f"OK    {name} ({len(body)} bytes)")
        except DownloadError as e:
            failed += 1
            log(f"FAIL  {name}: {e}")
            if e.status in (401, 429):
                raise
        except OSError as e:
            failed += 1
            log(f"FAIL  {name}: {e}")
    if progress:
        progress(len(items), len(items))
    return downloaded, same, failed
