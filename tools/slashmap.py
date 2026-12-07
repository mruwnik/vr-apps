#!/usr/bin/env python3
"""Generate slash maps from songs/<slug>.beats.json: apps/slash/maps/<slug>.json (normal), <slug>.easy.json, <slug>.hard.json.

usage: slashmap.py <slug> [--beats PATH] [--maps DIR] [--difficulty easy|normal|hard]...

Every cut is chosen so slashflow scores its transition under the difficulty's strictness; a beat with no such cut is
left out.
"""
import argparse
import json
import random
import zlib
from pathlib import Path

import rhythm
import slashflow

ROOT = Path(__file__).resolve().parent.parent
HAND_COLS = {"l": (0, 1), "r": (2, 3)}
UP_DIRS, DOWN_DIRS = (0, 4, 5), (1, 6, 7)
FLOW_P = 0.75
# Cardinal cuts read at a glance; diagonals are the seasoning.
DIR_WEIGHT = (2, 2, 2, 2, 1, 1, 1, 1)
# Easy keeps to the beat; harder adds off-beat onsets from quieter sections, more two-hand doubles and lets flow slip.
# offbeat_q: off-beats only where the energy is above this quantile of the song's (None: none at all).
DIFFICULTY = {
    "easy": {"strict": "strict", "offbeat_q": None, "double_p": 0.0},
    "normal": {"strict": "normal", "offbeat_q": 0.5, "double_p": 0.06},
    "hard": {"strict": "loose", "offbeat_q": 0.25, "double_p": 0.15},
}
BOMB_EVERY_BEATS = 16
OBSTACLE_EVERY_DOWNBEATS = 8
OFFBEAT_MIN_FROM_BEAT = 0.2
OFFBEAT_MIN_APART = 0.3
BLOCKED_ROWS = {"wall": (0, 1), "ceiling": (1, 2)}


def preferred_rows(direction: int) -> tuple:
    """Up cuts start low, down cuts start high, sideways cuts sit mid."""
    return (0, 1) if direction in UP_DIRS else (1, 2) if direction in DOWN_DIRS else (1,)


def pick(rng: random.Random, prev: dict | None, options: list) -> dict:
    """options are (cost, note). Mostly the straight-back cut that flows best, otherwise any, cardinals and natural
    rows favoured."""
    if prev is not None and rng.random() < FLOW_P:
        back = [n for _, n in options if n["dir"] == slashflow.OPPOSITE[prev["dir"]]]
        if back:
            return rng.choice(back)
    weights = [DIR_WEIGHT[n["dir"]] * (2 if n["row"] in preferred_rows(n["dir"]) else 1) for _, n in options]
    return rng.choices([n for _, n in options], weights)[0]


def make_obstacles(beats: list, downbeats: list) -> list:
    out = []
    for k, i in enumerate(range(OBSTACLE_EVERY_DOWNBEATS, len(downbeats), OBSTACLE_EVERY_DOWNBEATS)):
        wall = k % 2 == 0
        out.append(
            {
                "t": round(downbeats[i], 3),
                "kind": "wall" if wall else "ceiling",
                "col": (0 if (k // 2) % 2 == 0 else 2) if wall else 0,
                "width": 2 if wall else 4,
                "beats": 1,
            }
        )
    return out


def blocked(obstacles: list, beat_s: float, t: float, col: int, row: int) -> bool:
    return any(
        o["t"] - 0.5 * beat_s < t < o["t"] + o["beats"] * beat_s
        and o["col"] <= col < o["col"] + o["width"]
        and row in BLOCKED_ROWS[o["kind"]]
        for o in obstacles
    )


def map_name(slug: str, difficulty: str) -> str:
    return f"{slug}.json" if difficulty == "normal" else f"{slug}.{difficulty}.json"


def event_times(song: dict, beat_s: float, offbeat_q: float | None) -> list:
    beats = song["beats"]
    if offbeat_q is None:
        return [(b, True) for b in beats]
    energies = sorted(e for _, e in song["energy"])
    floor = energies[int(offbeat_q * (len(energies) - 1))]
    extra = []
    for t in song["onsets"]:
        if rhythm.energy_at(song["energy"], t) < floor:
            continue
        if min(abs(t - b) for b in beats) <= OFFBEAT_MIN_FROM_BEAT * beat_s:
            continue
        if extra and t - extra[-1] < OFFBEAT_MIN_APART * beat_s:
            continue
        extra.append(t)
    return sorted([(b, True) for b in beats] + [(t, False) for t in extra])


def generate(song: dict, difficulty: str = "normal") -> dict:
    rng = random.Random(zlib.crc32(song["slug"].encode()))
    beat_s = 60.0 / song["bpm"]
    level = DIFFICULTY[difficulty]
    limit = slashflow.LIMITS[level["strict"]]
    obstacles = make_obstacles(song["beats"], song["downbeats"])
    notes: list = []
    last: dict = {"l": None, "r": None}
    hand = "l"

    def place(t: float, h: str) -> None:
        recent = [n for n in notes[-8:] if t - n["t"] < beat_s - 1e-3]
        cells = [
            (col, row)
            for row in range(3)
            for col in HAND_COLS[h]
            if not blocked(obstacles, beat_s, t, col, row) and not any((n["col"], n["row"]) == (col, row) for n in recent)
        ]
        options = []
        for d in range(8):
            for col, row in cells:
                n = {"t": round(t, 3), "col": col, "row": row, "hand": h, "dir": d}
                cost = slashflow.transition(last[h], n, last["r" if h == "l" else "l"])[0]
                if cost < limit:
                    options.append((cost, n))
        if not options:
            return
        n = pick(rng, last[h], options) if last[h] is not None else rng.choice([n for _, n in options if n["dir"] == 1] or [n for _, n in options])
        notes.append(n)
        last[h] = n

    for i, (t, on_beat) in enumerate(event_times(song, beat_s, level["offbeat_q"])):
        if on_beat and i > 8 and rng.random() < level["double_p"]:
            place(t, "l")
            place(t, "r")
            continue
        place(t, hand)
        hand = "r" if hand == "l" else "l"

    bombs = []
    for i in range(BOMB_EVERY_BEATS // 2, len(song["beats"]), BOMB_EVERY_BEATS):
        t = song["beats"][i]
        cells = [(c, r) for c in range(4) for r in range(3)]
        rng.shuffle(cells)
        for col, row in cells:
            if blocked(obstacles, beat_s, t, col, row):
                continue
            if any((n["col"], n["row"]) == (col, row) and abs(n["t"] - t) < beat_s for n in notes):
                continue
            bombs.append({"t": round(t, 3), "col": col, "row": row})
            break

    return {"slug": song["slug"], "difficulty": difficulty, "strict": level["strict"], "bpm": song["bpm"],
            "notes": notes, "obstacles": obstacles, "bombs": bombs}


def write(song: dict, maps: Path, difficulties: list) -> list:
    """Writes one map per difficulty; returns (path, map, flow report) for each."""
    out = []
    for d in difficulties:
        m = generate(song, d)
        path = maps / map_name(song["slug"], d)
        path.write_text(rhythm.dumps(m, ("slug", "difficulty", "strict", "bpm"), ("notes", "obstacles", "bombs")))
        out.append((path, m, slashflow.report(m, DIFFICULTY[d]["strict"])))
    return out


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("slug")
    p.add_argument("--beats", type=Path)
    p.add_argument("--maps", type=Path, default=ROOT / "apps" / "slash" / "maps")
    p.add_argument("--difficulty", choices=DIFFICULTY, action="append", help="repeatable; default all")
    a = p.parse_args()
    beats = a.beats or ROOT / "songs" / f"{a.slug}.beats.json"
    for path, m, flow in write(json.loads(beats.read_text()), a.maps, a.difficulty or list(DIFFICULTY)):
        print(f"{path}: {len(m['notes'])} notes, {len(m['obstacles'])} obstacles, {len(m['bombs'])} bombs, flow {flow['flow']}% ({flow['strict']})")


if __name__ == "__main__":
    main()
