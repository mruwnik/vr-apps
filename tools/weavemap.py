#!/usr/bin/env python3
"""Generate weave maps from songs/<slug>.beats.json: apps/weave/maps/<slug>.json (normal), <slug>.easy.json, <slug>.hard.json.

usage: weavemap.py <slug> [--beats PATH] [--maps DIR] [--difficulty easy|normal|hard]...

The song is cut into 4-bar phrases with a level from their energy (rhythm.phrases). First a dance: the head poses
the player takes (stand, lean left or right, duck, duck and lean), changing on the beat, more often in louder
phrases, at a comfortable speed. Then the threats that ask for it: each change gets a bullet aimed where the head
was, or a bar or wall that only the new pose clears. Louder phrases add bullets that fence off another pose and
bullets that whizz past. Each bullet needs an enemy: one that is already up and has a free beat takes it, else a new
one lands on the beat it fires. Wisps that do not shoot fill quiet beats with something to hit. Every threat is
checked against the dance before it is placed, and the whole map against weaveflow's dodge check.
"""
import argparse
import json
import math
import random
import zlib
from pathlib import Path

import numpy as np

import rhythm
import weaveflow as flow

ROOT = Path(__file__).resolve().parent.parent
LEAD_IN_S = 1.0
FIRST_THREAT_S = 4.0
# The dance moves at this share of the level's head speed, so the checker's limit has room to spare.
COMFORT = 0.6
# How far a pose clears the threat that asks for it, beyond the head's size.
CLEAR = 0.06
# Head poses as (x, y) of the eye from the standing eye, per level.
POSES = {
    "easy": {"C": (0.0, 0.0), "L": (-0.3, -0.03), "R": (0.3, -0.03), "D": (0.0, -0.26)},
    "normal": {"C": (0.0, 0.0), "L": (-0.32, -0.04), "R": (0.32, -0.04), "D": (0.0, -0.3), "DL": (-0.26, -0.3), "DR": (0.26, -0.3)},
    "hard": {"C": (0.0, 0.0), "L": (-0.33, -0.04), "R": (0.33, -0.04), "D": (0.0, -0.36), "DL": (-0.28, -0.34), "DR": (0.28, -0.34),
             "LL": (-0.44, -0.06), "RR": (0.44, -0.06)},
}
# change: beats between pose changes per phrase level; shoot: beats between things to shoot; fence/whizz: chance of
# a second bullet at a change, and of a bullet past the head on a beat between changes; brute: chance that an enemy
# with more than one bullet to fire is a brute; obstacle: least beats between obstacles; speed: bullet m/s aimed for;
# shots: most bullets one enemy fires.
DIFFICULTY = {
    "easy": {"tele": 3.0, "change": {"calm": 8, "mid": 4, "loud": 4, "peak": 4}, "shoot": {"calm": 4, "mid": 2, "loud": 2, "peak": 1},
             "fence": 0.0, "whizz": {"mid": 0.08, "loud": 0.15, "peak": 0.2}, "brute": 0.0, "obstacle": 16, "speed": 3.5, "shots": 2},
    "normal": {"tele": 2.0, "change": {"calm": 4, "mid": 4, "loud": 2, "peak": 2}, "shoot": {"calm": 2, "mid": 2, "loud": 1, "peak": 1},
               "fence": 0.25, "whizz": {"mid": 0.1, "loud": 0.2, "peak": 0.35}, "brute": 0.2, "obstacle": 8, "speed": 4.3, "shots": 3},
    "hard": {"tele": 2.0, "change": {"calm": 4, "mid": 2, "loud": 2, "peak": 1}, "shoot": {"calm": 2, "mid": 1, "loud": 1, "peak": 1},
             "fence": 0.45, "whizz": {"mid": 0.2, "loud": 0.35, "peak": 0.5}, "brute": 0.3, "obstacle": 8, "speed": 5.2, "shots": 3},
}
DIST = (8.0, 15.0)
SHOT_GAP_BEATS = 2
# An enemy stays up this many beats past its last bullet waiting for another; the game's LINGER_BEATS.
LINGER_BEATS = 2
STACK_DEG = 10.0
CANDIDATES = 24


def map_name(slug: str, difficulty: str) -> str:
    return f"{slug}.json" if difficulty == "normal" else f"{slug}.{difficulty}.json"


def dance(song: dict, ps: list, difficulty: str, rng: random.Random) -> list:
    """The witness path: [(t0, pose0, t1, pose1)] moves, the head holding still between them; it starts standing."""
    poses = POSES[difficulty]
    lim = flow.LIMITS[difficulty]
    level = DIFFICULTY[difficulty]
    beats = song["beats"]
    speed = COMFORT * lim["speed"]
    moves = []
    pose, free = "C", 0.0
    for p in ps:
        idx = [i for i, b in enumerate(beats) if p["t"] - 1e-3 <= b < p["end"] - 1e-3]
        if p["level"] == "rest" or not idx:
            if pose != "C":
                d = math.dist(poses[pose], poses["C"])
                moves.append((p["t"], pose, p["t"] + d / speed, "C"))
                pose, free = "C", p["t"] + d / speed
            continue
        every = level["change"][p["level"]]
        for i in idx[every::every]:
            b = beats[i]
            if b < FIRST_THREAT_S:
                continue
            window = b - max(free, beats[i - every])
            options = [q for q in poses if q != pose and math.dist(poses[q], poses[pose]) / speed <= 0.8 * window]
            if not options:
                continue
            # Back to standing between excursions half the time, so the dance reads as moves away and back.
            nxt = "C" if pose != "C" and "C" in options and rng.random() < 0.5 else rng.choice(options)
            d = math.dist(poses[pose], poses[nxt])
            moves.append((b - d / speed, pose, b, nxt))
            pose, free = nxt, b
    return moves


def head_at(moves: list, poses: dict, t: float) -> np.ndarray:
    at = poses["C"]
    for t0, p0, t1, p1 in moves:
        if t < t0:
            break
        if t <= t1:
            u = (t - t0) / max(t1 - t0, 1e-9)
            return np.array(poses[p0]) * (1 - u) + np.array(poses[p1]) * u
        at = poses[p1]
    return np.array(at)


def generate(song: dict, difficulty: str = "normal") -> dict:
    rng = random.Random(zlib.crc32(f"{song['slug']}/{difficulty}".encode()))
    level = DIFFICULTY[difficulty]
    lim = flow.LIMITS[difficulty]
    poses = POSES[difficulty]
    beats = song["beats"]
    bs = 60.0 / song["bpm"]
    tele = max(level["tele"], math.ceil(1.2 / bs * 2) / 2)
    ps = rhythm.phrases(song)
    moves = dance(song, ps, difficulty, rng)
    m = {"format": flow.FORMAT, "slug": song["slug"], "difficulty": difficulty, "bpm": song["bpm"], "phrases": ps, "events": []}
    enemies: list = []
    obstacles: list = []
    side = {"n": 0}

    def level_at(t: float) -> str:
        return next((p["level"] for p in ps if p["t"] <= t < p["end"]), "rest")

    def beat_index(t: float) -> int:
        return min(range(len(beats)), key=lambda i: abs(beats[i] - t))

    def safe(threat: tuple, t: float) -> bool:
        """The dance clears the threat when it passes, with CLEAR to spare."""
        head = head_at(moves, poses, t)
        what, x = threat
        if what == "bullet":
            return not flow.bullet_hits(x, tuple(head), CLEAR)
        return not flow.obstacle_hits(x, np.array([head]), CLEAR / 2)[0]

    def bullet(e: dict, fire: float, at: float, aim: tuple) -> dict:
        return {"t": fire, "at": at, "from": flow.polar(e["az"], e["el"], e["dist"]), "to": np.array([aim[0], aim[1], 0.0])}

    def speed_ok(e: dict, fire: float, at: float, aim: tuple) -> bool:
        b = bullet(e, fire, at, aim)
        v = float(np.linalg.norm(b["to"] - b["from"])) / (at - fire)
        lo, hi = lim["bullet"]
        return lo <= v <= hi and at - fire >= lim["flight"]

    def leave(e: dict) -> float:
        return max([e["t"]] + [s["t"] for s in e["shots"]]) + LINGER_BEATS * bs

    def crowded(e: dict) -> bool:
        return any(abs(o["t"] - e["t"]) < bs and flow_angle(o, e) < STACK_DEG for o in enemies)

    def new_enemy(fire: float, aim: tuple, at: float) -> dict | None:
        """An enemy landing at `fire` whose bullet reaches `aim` at `at`, from where the dance clears it."""
        for _ in range(CANDIDATES):
            side["n"] += 1
            sign = -1 if side["n"] % 2 else 1
            az = sign * rng.uniform(8.0, 0.85 * lim["view"])
            flight = at - fire
            dist = max(DIST[0], min(DIST[1], level["speed"] * flight))
            e = {"t": round(fire, 3), "kind": "sentry", "az": round(az, 1), "el": round(rng.uniform(-4.0, 14.0), 1),
                 "dist": round(dist, 1), "tele": tele, "shots": []}
            if fire - tele * bs < LEAD_IN_S or level_at(fire) == "rest" or crowded(e) or not speed_ok(e, fire, at, aim):
                continue
            if safe(("bullet", bullet(e, fire, at, aim)), at):
                return e
        return None

    def add_bullet(at: float, aim: tuple) -> bool:
        """A bullet reaching aim at beat `at`: from an enemy that is up and free, else from a new one."""
        i = beat_index(at)
        flight_beats = [n for n in range(1, 16) if n * bs >= lim["flight"] and i - n >= 0]
        for e in enemies:
            if e["kind"] == "wisp" or len(e["shots"]) >= level["shots"]:
                continue
            for n in flight_beats:
                fire = beats[i - n]
                if fire < e["t"] - 1e-6 or fire > leave(e) or level_at(fire) == "rest" or any(abs(s["t"] - fire) < SHOT_GAP_BEATS * bs - 1e-6 for s in e["shots"]):
                    continue
                if speed_ok(e, fire, at, aim) and safe(("bullet", bullet(e, fire, at, aim)), at):
                    e["shots"].append({"t": round(fire, 3), "at": round(at, 3), "aim": [round(aim[0], 3), round(aim[1], 3)]})
                    return True
        n = max(math.ceil(lim["flight"] / bs - 1e-9), round(sum(DIST) / 2 / (level["speed"] * bs)))
        if i - n < 0:
            return False
        e = new_enemy(beats[i - n], aim, at)
        if e is None:
            return False
        e["shots"].append({"t": e["t"], "at": round(at, 3), "aim": [round(aim[0], 3), round(aim[1], 3)]})
        enemies.append(e)
        return True

    def add_obstacle(b: float, a: tuple, z: tuple) -> bool:
        """A bar or wall at b that the pose z clears and the pose a does not; False when none fits."""
        if obstacles and b - obstacles[-1]["t"] < level["obstacle"] * bs:
            return False
        options = []
        if a[1] - z[1] >= 2 * CLEAR:
            options.append({"t": round(b, 3), "kind": "bar", "y": round(z[1] + flow.HEAD_TOP + CLEAR, 3)})
        if abs(z[0] - a[0]) >= 2 * CLEAR and abs(z[0]) > 0.1:
            x = z[0] - flow.HEAD_SIDE - CLEAR if z[0] > 0 else z[0] + flow.HEAD_SIDE + CLEAR
            options.append({"t": round(b, 3), "kind": "wall", "side": "l" if z[0] > 0 else "r", "x": round(x, 3)})
        options = [o for o in options if flow.RANGES["y"][0] <= o.get("y", 0) <= flow.RANGES["y"][1] and safe(("obstacle", o), b)]
        if not options:
            return False
        obstacles.append(rng.choice(options))
        return True

    def aim_near(head: np.ndarray) -> tuple:
        """A point a bullet can pass through close beside the head without touching it. Under a standing head half the
        time, low enough to catch whoever crouches through the song."""
        r = flow.HEAD_R + flow.BULLET_R + CLEAR + rng.uniform(0.02, 0.1)
        if head[1] > -0.15 and rng.random() < 0.5:
            return (float(head[0] + rng.uniform(-0.1, 0.1)), float(max(head[1] - r - rng.uniform(0.0, 0.2), -lim["duck"])))
        a = rng.uniform(0, 2 * math.pi)
        return (float(np.clip(head[0] + r * math.cos(a), -0.55, 0.55)), float(np.clip(head[1] + r * math.sin(a), -0.75, 0.25)))

    changes = {round(t1, 3): (p0, p1) for t0, p0, t1, p1 in moves}
    for t1, (p0, p1) in changes.items():
        lv = level_at(t1)
        if lv == "rest" or t1 < FIRST_THREAT_S:
            continue
        a, z = poses[p0], poses[p1]
        if not (rng.random() < 0.5 and add_obstacle(t1, a, z)):
            add_bullet(t1, a)
        if rng.random() < level["fence"]:
            others = [q for q in poses if q not in (p0, p1)]
            add_bullet(t1, poses[rng.choice(others)])
    for i, b in enumerate(beats):
        lv = level_at(b)
        if b < FIRST_THREAT_S or lv == "rest" or round(b, 3) in changes or rng.random() >= level["whizz"].get(lv, 0.0):
            continue
        add_bullet(b, aim_near(head_at(moves, poses, b)))
    # Wisps fill the beats where nothing lands, so there is always something to shoot on the beat.
    for p in ps:
        if p["level"] == "rest":
            continue
        every = level["shoot"][p["level"]]
        for i in [i for i, b in enumerate(beats) if p["t"] - 1e-3 <= b < p["end"] - 1e-3][::every]:
            b = beats[i]
            if b - tele * bs < LEAD_IN_S or any(abs(e["t"] - b) < 0.5 * bs for e in enemies):
                continue
            for _ in range(CANDIDATES // 4):
                side["n"] += 1
                sign = -1 if side["n"] % 2 else 1
                e = {"t": round(b, 3), "kind": "wisp", "az": round(sign * rng.uniform(5.0, 0.8 * lim["view"]), 1),
                     "el": round(rng.uniform(-2.0, 20.0), 1), "dist": round(rng.uniform(*DIST), 1), "tele": tele}
                if not crowded(e):
                    enemies.append(e)
                    break
    for e in enemies:
        if len(e.get("shots", [])) > 1 and rng.random() < level["brute"]:
            e["kind"] = "brute"
        if e["kind"] == "wisp":
            e.pop("shots", None)
    m["events"] = sorted(enemies + obstacles, key=lambda e: e["t"])
    return m


def flow_angle(p: dict, q: dict) -> float:
    u, v = flow.polar(p["az"], p["el"], 1.0), flow.polar(q["az"], q["el"], 1.0)
    return math.degrees(math.acos(max(-1.0, min(1.0, float(u @ v) / float(np.linalg.norm(u) * np.linalg.norm(v))))))


def write(song: dict, maps: Path, difficulties: list) -> list:
    """Writes one map per difficulty; returns (path, map, flow report) for each, the report with addsong's "flow"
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
    p.add_argument("--maps", type=Path, default=ROOT / "apps" / "weave" / "maps")
    p.add_argument("--difficulty", choices=DIFFICULTY, action="append", help="repeatable; default all")
    a = p.parse_args()
    beats = a.beats or ROOT / "songs" / f"{a.slug}.beats.json"
    for path, m, r in write(json.loads(beats.read_text()), a.maps, a.difficulty or list(DIFFICULTY)):
        print(f"{path}: {r['enemies']} enemies, {r['bullets']} bullets ({r['speeds']} m/s), {r['obstacles']} obstacles, "
              f"{r['flagged']} flagged, intensity {r['intensity']}, arc {r['arc']}")


if __name__ == "__main__":
    main()
