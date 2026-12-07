#!/usr/bin/env python3
"""Downloads the PBR textures in every apps/<app>/textures.json that are missing from assets/textures/<id>/.

Poly Haven, CC0: albedo, OpenGL normal and roughness JPGs per texture, each checked against the md5 the API lists.
"""
import hashlib
import json
import sys
import urllib.request
from pathlib import Path
from urllib.parse import urlparse

ROOT = Path(__file__).resolve().parent.parent
MANIFESTS = sorted((ROOT / "apps").glob("*/textures.json"))
DEST = ROOT / "assets/textures"
API = "https://api.polyhaven.com/files/"
HOST = "dl.polyhaven.org"
AGENT = {"User-Agent": "vr-textures-fetch"}
# File name suffix -> the API's map name; "albedo" comes from the entry.
MAPS = {"normal": "nor_gl", "rough": "Rough"}


def get(url: str):
    return urllib.request.urlopen(urllib.request.Request(url, headers=AGENT), timeout=60)


def path_for(entry: dict, kind: str) -> Path:
    return DEST / entry["id"] / f"{entry['id']}_{kind}_{entry['resolution']}.jpg"


def maps(entry: dict) -> dict:
    return {"albedo": entry["albedo"], **MAPS}


def fetch(entry: dict) -> None:
    todo = {k: m for k, m in maps(entry).items() if not path_for(entry, k).exists()}
    if not todo:
        return
    files = json.load(get(API + entry["id"]))
    for kind, name in todo.items():
        info = files[name][entry["resolution"]]["jpg"]
        if urlparse(info["url"]).hostname != HOST:
            raise ValueError(f"{entry['id']}: unexpected host in {info['url']}")
        target = path_for(entry, kind)
        target.parent.mkdir(parents=True, exist_ok=True)
        data = get(info["url"]).read()
        if hashlib.md5(data).hexdigest() != info["md5"]:
            raise ValueError(f"{entry['id']} {kind}: md5 mismatch")
        target.write_bytes(data)
        print(f"{target.name}: {len(data) >> 10} KB")


def main() -> int:
    entries = list({e["id"]: e for m in MANIFESTS for e in json.loads(m.read_text())}.values())
    for e in entries:
        fetch(e)
    total = sum(path_for(e, k).stat().st_size for e in entries for k in maps(e))
    print(f"{len(entries)} textures, {total >> 20} MB in {DEST}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
