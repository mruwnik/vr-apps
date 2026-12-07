#!/usr/bin/env python3
"""Downloads the panoramas in apps/common/backgrounds.json that are missing from assets/backgrounds/<id>/.

Poly Haven HDRIs, CC0. Each file is checked against the md5 the API lists before it is moved into place.
"""
import hashlib
import json
import sys
import urllib.request
from pathlib import Path
from urllib.parse import urlparse

ROOT = Path(__file__).resolve().parent.parent
MANIFEST = ROOT / "apps/common/backgrounds.json"
DEST = ROOT / "assets/backgrounds"
API = "https://api.polyhaven.com/files/"
HOST = "dl.polyhaven.org"
AGENT = {"User-Agent": "vr-backgrounds-fetch"}


def get(url: str):
    return urllib.request.urlopen(urllib.request.Request(url, headers=AGENT), timeout=60)


def path_for(entry: dict) -> Path:
    return DEST / entry["id"] / f"{entry['id']}_{entry['resolution']}.hdr"


def fetch(entry: dict) -> None:
    target = path_for(entry)
    if target.exists():
        return
    info = json.load(get(API + entry["id"]))["hdri"][entry["resolution"]]["hdr"]
    if urlparse(info["url"]).hostname != HOST:
        raise ValueError(f"{entry['id']}: unexpected host in {info['url']}")
    target.parent.mkdir(parents=True, exist_ok=True)
    part = target.with_suffix(".part")
    md5 = hashlib.md5()
    with get(info["url"]) as r, part.open("wb") as f:
        while chunk := r.read(1 << 20):
            md5.update(chunk)
            f.write(chunk)
    if md5.hexdigest() != info["md5"]:
        part.unlink()
        raise ValueError(f"{entry['id']}: md5 mismatch")
    part.rename(target)
    print(f"{entry['id']}: {target.stat().st_size >> 20} MB")


def main() -> int:
    entries = json.loads(MANIFEST.read_text())
    for e in entries:
        fetch(e)
    total = sum(path_for(e).stat().st_size for e in entries)
    print(f"{len(entries)} backgrounds, {total >> 20} MB in {DEST}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
