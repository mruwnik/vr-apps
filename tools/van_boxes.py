#!/usr/bin/env python3
"""Writes apps/van/assets/van_furniture_boxes.json: the furniture glb's node tree with each mesh reduced to its box.

The van builds its furniture from this when the glb is absent (the public export leaves it out).
Run after changing the glb: tools/van_boxes.py
"""
import json
import struct
from pathlib import Path

ASSETS = Path(__file__).resolve().parent.parent / "apps/van/assets"


def gltf(path: Path) -> dict:
    data = path.read_bytes()
    length = struct.unpack("<I", data[12:16])[0]
    return json.loads(data[20:20 + length])


def box(doc: dict, mesh: int) -> list[float]:
    accessors = [doc["accessors"][p["attributes"]["POSITION"]] for p in doc["meshes"][mesh]["primitives"]]
    lo = [min(a["min"][i] for a in accessors) for i in range(3)]
    hi = [max(a["max"][i] for a in accessors) for i in range(3)]
    return [round(v, 5) for v in lo + [h - l for h, l in zip(hi, lo)]]


def tree(doc: dict, i: int) -> dict:
    node = doc["nodes"][i]
    out = {"name": node["name"]}
    if "mesh" in node:
        out["box"] = box(doc, node["mesh"])
    if "children" in node:
        out["children"] = [tree(doc, c) for c in node["children"]]
    return out


def main() -> None:
    doc = gltf(ASSETS / "van_furniture.glb")
    root = doc["scenes"][doc.get("scene", 0)]["nodes"][0]
    (ASSETS / "van_furniture_boxes.json").write_text(json.dumps(tree(doc, root), indent=1) + "\n")


if __name__ == "__main__":
    main()
