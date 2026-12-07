#!/usr/bin/env python3
"""Rewrites README.md's app table from each app's app.json (the hub's catalog): app_table.py"""
import re
from pathlib import Path

import hub

README = Path(__file__).resolve().parent.parent / "README.md"
TABLE = re.compile(r"(<!-- apps -->\n).*?(<!-- /apps -->)", re.S)


def table(catalog: list[dict]) -> str:
    rows = [f"| [{a['name']}](apps/{a['id']}/) | {a['summary']} |" for a in catalog]
    return "\n".join(["| app | what |", "|---|---|", *rows]) + "\n"


def render(readme: str, catalog: list[dict]) -> str:
    return TABLE.sub(lambda m: m[1] + table(catalog) + m[2], readme)


if __name__ == "__main__":
    README.write_text(render(README.read_text(), hub.catalog()))
