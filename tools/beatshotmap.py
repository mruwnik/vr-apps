#!/usr/bin/env python3
"""Generate beatshot maps from songs/<slug>.beats.json: apps/beatshot/maps/<slug>.json (normal), <slug>.easy.json, <slug>.hard.json.

usage: beatshotmap.py <slug> [--beats PATH] [--maps DIR] [--difficulty easy|normal|hard]...

The song is cut into 4-bar phrases. Each phrase gets a level from its energy (rest, calm, mid, loud, peak) that sets
how many targets it has, how they move and a pattern that places them in the front arc. Every target is checked with
beatshotflow (at every rail speed the game offers) before it is placed; a slot with no target that passes stays empty.
"""
import argparse
import json
import math
import random
import zlib
from pathlib import Path

import beatshotflow as flow
import rhythm
from rhythm import LEVELS

ROOT = Path(__file__).resolve().parent.parent
EYE = 1.5
GUNNER_Y = 1.1
BAR_Y = 1.3
LEAD_IN_S = 1.0
OFFBEAT_FROM_BEAT = 0.2
CANDIDATES = 40
# tele: beats a target is seen before it lands; every: beats between targets per level (0.5: on every beat and halfway to the next); offbeats: lowest level that also takes the onsets between beats;
# double/gunner/heavy: chances per slot in loud and peak phrases (gunners also in mid).
DIFFICULTY = {
    "easy": {"tele": 3.0, "every": {"calm": 4, "mid": 2, "loud": 1, "peak": 1},
             "offbeats": None, "double": 0.0, "gunner": 0.1, "heavy": 0.0, "shots": 1},
    "normal": {"tele": 2.0, "every": {"calm": 2, "mid": 1, "loud": 1, "peak": 1},
               "offbeats": "peak", "double": 0.12, "gunner": 0.25, "heavy": 0.1, "shots": 2},
    "hard": {"tele": 1.5, "every": {"calm": 2, "mid": 1, "loud": 1, "peak": 0.5},
             "offbeats": "loud", "double": 0.2, "gunner": 0.35, "heavy": 0.15, "shots": 2},
}
# Obstacles arrive on this beat of every other mid+ phrase.
OBSTACLE_BEAT = 8
# Moves per kind and level, with weights: gunners walk (step out of cover, strafe, advance), drones fly in or strafe,
# heavies advance. Strafes and steps get their side picked by the flow check.
MOVES = {
    "drone": {"calm": {"in": 1, "strafe": 2}, "mid": {"in": 1, "rise": 1, "drop": 1, "strafe": 3},
              "loud": {"rise": 1, "drop": 1, "strafe": 3, "advance": 1}, "peak": {"drop": 1, "strafe": 3, "advance": 2}},
    "gunner": {"mid": {"step": 3, "strafe": 1, "advance": 1}, "loud": {"step": 2, "strafe": 2, "advance": 1},
               "peak": {"step": 2, "strafe": 2, "advance": 2}},
    "heavy": {"loud": {"advance": 2, "in": 1}, "peak": {"advance": 2, "in": 1}},
}
DIST = {"calm": (11.0, 13.0), "mid": (9.0, 11.0), "loud": (8.0, 10.0), "peak": (7.0, 9.0)}
PATTERNS = {"calm": ("pairs", "ladder"), "mid": ("pairs", "ladder", "sweep"), "loud": ("sweep", "pairs", "scatter"),
            "peak": ("scatter", "sweep", "pairs")}


def map_name(slug: str, difficulty: str) -> str:
    return f"{slug}.json" if difficulty == "normal" else f"{slug}.{difficulty}.json"


def slot_times(song: dict, p: dict, level: dict) -> list:
    if p["level"] == "rest":
        return []
    beats = [b for b in song["beats"] if p["t"] - 1e-3 <= b < p["end"] - 1e-3]
    every = level["every"][p["level"]]
    out = [(b, True) for b in beats[::max(int(every), 1)]]
    if every < 1:
        out += [((a + b) / 2, False) for a, b in zip(beats, beats[1:])]
    if level["offbeats"] and LEVELS.index(p["level"]) >= LEVELS.index(level["offbeats"]):
        bs = 60.0 / song["bpm"]
        out += [(t, False) for t in song["onsets"] if p["t"] <= t < p["end"] and min(abs(t - b) for b in beats) > OFFBEAT_FROM_BEAT * bs]
    return sorted(out)


def suggestion(pattern: str, n: int, hand: str, lim: dict, rng: random.Random) -> tuple:
    """(hand, az, el) the pattern wants for its n-th target; hand is the one due next."""
    s = lim["view"] / 90.0
    sign = -1 if hand == "l" else 1
    if pattern == "pairs":
        return hand, sign * (20, 35, 28, 42)[n // 2 % 4] * s, (5, 12, 0, 18)[n % 4]
    if pattern == "ladder":
        return hand, sign * 25 * s, (-2, 8, 18, 28, 18, 8)[n % 6]
    if pattern == "sweep":
        reach, step = 0.75 * lim["view"], 12.0 * s
        span = int(2 * reach / step)
        k = n % (2 * span)
        rel = -reach + step * (k if k <= span else 2 * span - k)
        return ("l" if rel < -1 else "r" if rel > 1 else hand), rel, 6 + 6 * math.sin(n / 2)
    rel = rng.uniform(-0.8, 0.8) * lim["view"]
    return ("l" if rel < 0 else "r"), rel, rng.uniform(-4, 24)


def target(t: float, kind: str, hand: str, az: float, el: float, dist: float, tele: float, move: str, shots: int) -> dict:
    e = {"t": round(t, 3), "kind": kind, "hand": hand, "az": round(az, 1), "el": round(el, 1), "dist": round(dist, 1), "tele": tele, "move": move}
    return e | {"shots": shots} if kind == "gunner" else e


def choose_moves(rng: random.Random, kind: str, level: str) -> list:
    """Moves to try in order: one drawn by weight first (its side either way), then the rest as fallbacks."""
    weights = MOVES[kind].get(level) or MOVES[kind][min(MOVES[kind], key=lambda k: LEVELS.index(k))]
    first = rng.choices(list(weights), list(weights.values()))[0]
    sides = lambda m: [f"{m}-{d}" for d in rng.sample("lr", 2)] if m in ("step", "strafe") else [m]
    return sides(first) + [x for m in weights if m != first for x in sides(m)]


def generate(song: dict, difficulty: str = "normal") -> dict:
    rng = random.Random(zlib.crc32(f"{song['slug']}/{difficulty}".encode()))
    level = DIFFICULTY[difficulty]
    lim = flow.LIMITS[difficulty]
    bs = 60.0 / song["bpm"]
    tele = max(level["tele"], math.ceil(lim["tele"] * 1.05 / bs * 2) / 2)
    ps = rhythm.phrases(song)
    m = {"format": flow.FORMAT, "slug": song["slug"], "difficulty": difficulty, "bpm": song["bpm"], "phrases": ps, "events": []}
    obstacles = []
    for k, p in enumerate(ps):
        at = p["t"] + OBSTACLE_BEAT * bs
        if k % 2 == 1 and p["level"] in ("mid", "loud", "peak") and at < p["end"] - bs:
            n = len(obstacles)
            obstacles.append({"t": round(at, 3), "kind": "bar", "y": BAR_Y} if n % 2 == 0 else
                             {"t": round(at, 3), "kind": "wall", "side": "lr"[n // 2 % 2]})
    placed: list = []
    last: dict = {"l": None, "r": None}
    run = {"hand": None, "n": 0}

    def fits(e: dict, double: bool) -> bool:
        if not double and run["hand"] == e["hand"] and run["n"] >= flow.MAX_RUN:
            return False
        if flow.target_reasons(m, e, last[e["hand"]], lim):
            return False
        return not any(e["t"] - o["t"] < flow.STACK_BEATS * bs and flow.angle(o, e) < flow.STACK_DEG for o in placed[-6:])

    def place(t: float, p: dict, n: int, want_hand: str, kind: str, mirror_of: dict | None = None) -> dict | None:
        if mirror_of is not None:
            rel0 = -mirror_of["az"]
            hand0, el0 = want_hand, mirror_of["el"]
        else:
            hand0, rel0, el0 = suggestion(p["pattern"], n, want_hand, lim, rng)
            if run["hand"] == hand0 and run["n"] >= flow.MAX_RUN - 1:
                hand0, rel0 = ("r" if hand0 == "l" else "l"), -rel0
        tries = [(hand0, rel0, el0)]
        for _ in range(CANDIDATES):
            rel = rel0 + rng.uniform(-25, 25)
            tries.append(("l" if rel < 0 else "r", rel, el0 + rng.uniform(-8, 8)))
        if mirror_of is not None:
            tries = [x for x in tries if x[0] == want_hand]
        lo, hi = DIST[p["level"]]
        for hand, rel, el in tries:
            dist = rng.uniform(lo, hi) + (1.0 if kind == "heavy" else 0.0)
            if kind == "gunner":
                el = math.degrees(math.atan2(GUNNER_Y - EYE, dist))
            el = max(-6.0, min(30.0, el))
            shots = 1 + (p["level"] == "peak" and rng.random() < 0.5) * (level["shots"] - 1)
            for move in choose_moves(rng, kind, p["level"]):
                e = target(t, kind, hand, rel, el, dist, tele, move, shots)
                if abs(e["az"]) <= lim["view"] and fits(e, mirror_of is not None):
                    return e
        return None

    def commit(e: dict, double: bool) -> None:
        placed.append(e)
        last[e["hand"]] = e
        run.update(hand=e["hand"], n=run["n"] + 1 if e["hand"] == run["hand"] and not double else 1)

    hand = "l"
    for p in ps:
        p["pattern"] = rng.choice(PATTERNS.get(p["level"], ("pairs",)))
        hot = p["level"] in ("loud", "peak")
        for n, (t, on_beat) in enumerate(slot_times(song, p, level)):
            if t - tele * bs < LEAD_IN_S or any(abs(t - o["t"]) < bs for o in obstacles):
                continue
            roll = rng.random()
            downbeat = any(abs(t - d) < 1e-3 for d in song["downbeats"])
            kind = ("heavy" if hot and downbeat and roll < level["heavy"] else
                    "gunner" if p["level"] != "calm" and roll < level["heavy"] + level["gunner"] else "drone")
            e = place(t, p, n, hand, kind)
            if e is None:
                continue
            commit(e, False)
            if on_beat and hot and kind != "heavy" and rng.random() < level["double"]:
                pair = place(t, p, n, "r" if e["hand"] == "l" else "l", "drone", mirror_of=e)
                if pair is not None:
                    commit(pair, True)
            hand = "r" if e["hand"] == "l" else "l"
    m["events"] = sorted(obstacles + placed, key=lambda e: e["t"])
    return m


def write(song: dict, maps: Path, difficulties: list) -> list:
    """Writes one map per difficulty; returns (path, map, flow report) for each."""
    maps.mkdir(parents=True, exist_ok=True)
    out = []
    for d in difficulties:
        m = generate(song, d)
        path = maps / map_name(song["slug"], d)
        path.write_text(rhythm.dumps(m, ("format", "slug", "difficulty", "bpm"), ("phrases", "events")))
        out.append((path, m, flow.report(m)))
    return out


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("slug")
    p.add_argument("--beats", type=Path)
    p.add_argument("--maps", type=Path, default=ROOT / "apps" / "beatshot" / "maps")
    p.add_argument("--difficulty", choices=DIFFICULTY, action="append", help="repeatable; default all")
    a = p.parse_args()
    beats = a.beats or ROOT / "songs" / f"{a.slug}.beats.json"
    for path, m, r in write(json.loads(beats.read_text()), a.maps, a.difficulty or list(DIFFICULTY)):
        print(f"{path}: {r['targets']} targets, flow {r['flow']}%, intensity {r['intensity']}, alternation {r['alternation']}, "
              f"arc {r['arc']}, moves {dict(r['moves'])}")


if __name__ == "__main__":
    main()
