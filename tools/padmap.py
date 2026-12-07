#!/usr/bin/env python3
"""Generate pads maps from songs/<slug>.beats.json: apps/pads/maps/<slug>.json (normal), <slug>.easy.json, <slug>.hard.json.

usage: padmap.py <slug> [--beats PATH] [--maps DIR] [--difficulty easy|normal|hard]...

The song is cut into 4-bar phrases with a level from their energy (rhythm.phrases). Through each phrase the coach
calls a combo, the punches land on the beat (on half beats in hard's loud phrases), and after some combos the coach
swings back on a beat: a hook from either side to duck or roll under, or a straight to slip. Difficulty sets the
combo length, the punch tempo and how often the coach swings. Every map passes tools/padflow.py.
"""
import argparse
import json
import math
import random
import zlib
from pathlib import Path

import padflow as flow
import rhythm

ROOT = Path(__file__).resolve().parent.parent
LEAD_IN_S = 2.0
# length: combo length range per phrase level; step: beats between punches; gap: beats from a combo's last punch to
# the next one's first (the call comes in between); defence: chance of a swing after a combo; tele: wind-up beats.
DIFFICULTY = {
    "easy": {"length": {"calm": (1, 1), "mid": (1, 2), "loud": (2, 2), "peak": (2, 2)},
             "step": {"calm": 2, "mid": 2, "loud": 1, "peak": 1}, "gap": 6, "defence": {"calm": 0.1, "mid": 0.2, "loud": 0.3, "peak": 0.4}, "tele": 3},
    "normal": {"length": {"calm": (2, 2), "mid": (2, 3), "loud": (3, 4), "peak": (3, 4)},
               "step": {"calm": 1, "mid": 1, "loud": 1, "peak": 1}, "gap": 4, "defence": {"calm": 0.3, "mid": 0.45, "loud": 0.55, "peak": 0.6},
               "tele": 2},
    "hard": {"length": {"calm": (2, 3), "mid": (3, 4), "loud": (4, 5), "peak": (4, 6)},
             "step": {"calm": 1, "mid": 1, "loud": 0.5, "peak": 0.5}, "gap": 3, "defence": {"calm": 0.5, "mid": 0.7, "loud": 0.8, "peak": 0.9},
             "tele": 2},
}
OPENERS = {"jab": 0.7, "cross": 0.15, "lead_hook": 0.15}
# Kind of each punch after the opener, which switches hands.
KINDS = {"straight": 0.45, "hook": 0.35, "upper": 0.2}
DOUBLE_JAB = 0.25
BY_HAND_KIND = {v: k for k, v in flow.PUNCHES.items()}


def map_name(slug: str, difficulty: str) -> str:
    return f"{slug}.json" if difficulty == "normal" else f"{slug}.{difficulty}.json"


def beat_time(beats: list, k: float) -> float:
    i = int(math.floor(k))
    if k == i:
        return beats[i]
    return beats[i] + (k - i) * (beats[i + 1] - beats[i])


def pick(rng: random.Random, weights: dict) -> str:
    return rng.choices(list(weights), list(weights.values()))[0]


def combo(rng: random.Random, n: int, step_s: float, lim: dict) -> list:
    """n punch names: an opener, then the other hand each time, except a double jab when the tempo allows one."""
    seq = [pick(rng, OPENERS)]
    while len(seq) < n:
        prev = seq[-1]
        if prev == "jab" and step_s >= lim["same_hand"] and rng.random() < DOUBLE_JAB:
            seq.append("jab")
            continue
        hand = "r" if flow.PUNCHES[prev][0] == "l" else "l"
        seq.append(BY_HAND_KIND[(hand, pick(rng, KINDS))])
    return seq


def step_beats(level_step: float, beat_s: float, lim: dict) -> float:
    """The level's step, slowed to whole beats (then more) until punches, and a hand's every other punch, are far
    enough apart."""
    step = level_step
    while step * beat_s < lim["min_gap"] - 1e-6 or 2 * step * beat_s < lim["same_hand"] - 1e-6:
        step = 1.0 if step < 1.0 else step + 1.0
    return step


def generate(song: dict, difficulty: str = "normal") -> dict:
    level = DIFFICULTY[difficulty]
    lim = flow.LIMITS[difficulty]
    rng = random.Random(zlib.crc32(f"{song['slug']}:{difficulty}".encode()))
    beats = song["beats"]
    beat_s = 60.0 / song["bpm"]
    ps = rhythm.phrases(song)
    clear = math.ceil(lim["clear"] / beat_s - 1e-6)
    tele = max(level["tele"], math.ceil(lim["min_tele"] / beat_s - 1e-6))
    events = []
    swings = []
    combo_id = 0
    cursor = next(i for i, b in enumerate(beats) if b >= LEAD_IN_S)
    for n_phrase, p in enumerate(ps):
        idx = [i for i, b in enumerate(beats) if p["t"] - 1e-3 <= b < p["end"] - 1e-3]
        if p["level"] == "rest" or not idx:
            continue
        end = idx[-1] + 1
        # A swing may spill into the following phrases up to the next rest.
        quiet = next((q["t"] for q in ps[n_phrase + 1:] if q["level"] == "rest"), song["duration"])
        open_end = sum(b < quiet - 1e-3 for b in beats)
        k = max(cursor, idx[0])
        while True:
            n = rng.randint(*level["length"][p["level"]])
            step = step_beats(level["step"][p["level"]], beat_s, lim)
            first = math.ceil(k + flow.CALL_BEATS)
            last = first + (n - 1) * step
            if last > end - 1:
                break
            for j, name in enumerate(combo(rng, n, step * beat_s, lim)):
                events.append({"t": round(beat_time(beats, first + j * step), 3), "kind": "punch", "punch": name,
                               "at": list(flow.TARGETS[name]), "combo": combo_id})
            combo_id += 1
            k = last + level["gap"] - flow.CALL_BEATS
            swing = math.ceil(last + max(tele, clear))
            if rng.random() < level["defence"].get(p["level"], 0.0) and swing < open_end:
                if not swings:
                    swings = rng.sample(flow.SWINGS, len(flow.SWINGS))
                events.append({"t": round(beats[swing], 3), "kind": "swing", "swing": swings.pop(), "tele": float(tele)})
                k = max(k, swing + clear - flow.CALL_BEATS)
        cursor = k
    events.sort(key=lambda e: e["t"])
    return {"format": flow.FORMAT, "slug": song["slug"], "difficulty": difficulty, "bpm": song["bpm"], "phrases": ps, "events": events}


def write(song: dict, maps: Path, difficulties: list) -> list:
    """Writes one map per difficulty; returns (path, map, check report) for each, the report with addsong's "flow"
    (share of events not flagged)."""
    maps.mkdir(parents=True, exist_ok=True)
    out = []
    for d in difficulties:
        m = generate(song, d)
        path = maps / map_name(song["slug"], d)
        path.write_text(rhythm.dumps(m, ("format", "slug", "difficulty", "bpm"), ("phrases", "events")))
        r = flow.report(m)
        out.append((path, m, r | {"flow": round(100.0 * (1.0 - r["flagged"] / max(len(m["events"]), 1)), 1)}))
    return out


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("slug")
    p.add_argument("--beats", type=Path)
    p.add_argument("--maps", type=Path, default=ROOT / "apps" / "pads" / "maps")
    p.add_argument("--difficulty", choices=DIFFICULTY, action="append", help="repeatable; default all")
    a = p.parse_args()
    beats = a.beats or ROOT / "songs" / f"{a.slug}.beats.json"
    for path, _, r in write(json.loads(beats.read_text()), a.maps, a.difficulty or list(DIFFICULTY)):
        print(f"{path}: {r['combos']} combos ({r['punches']} punches, longest {r['longest']}), {r['swings']} swings, "
              f"{r['flagged']} flagged, intensity {r['intensity']}")


if __name__ == "__main__":
    main()
