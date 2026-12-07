#!/usr/bin/env python3
"""Validator and dodge checker for weave maps (format in apps/weave/README.md, "Map format").

usage: weaveflow.py <map.json>... [--difficulty easy|normal|hard] [--all]   (default: the map's own difficulty)

Every bullet and obstacle must be dodgeable: the checker follows the set of head positions a player could be in,
starting at the standing stance, growing it at the level's head speed between threats and cutting out what each
threat hits when it passes, inside a play space as wide as the level lets the head lean and as deep as it lets it
duck. A threat that leaves no reachable safe position is flagged ("dodge"). Bullets are also flagged when they are
faster than the level's speed or in the air too briefly to read, and enemies when they stand outside the front arc.
"""
import argparse
import json
import math
import sys
from collections import Counter

import numpy as np

import rhythm

FORMAT = "weave/1"
ENEMIES = ("sentry", "brute", "wisp")
SHOOTERS = ("sentry", "brute")
OBSTACLES = ("bar", "wall")
KINDS = ENEMIES + OBSTACLES
HP = {"sentry": 1, "brute": 2, "wisp": 1}
RANGES = {"az": (-90.0, 90.0), "el": (-20.0, 40.0), "dist": (5.0, 25.0), "tele": (1.0, 8.0), "y": (-0.7, 0.2), "x": (-0.4, 0.4)}
AIM_RANGE = ((-0.6, 0.6), (-0.8, 0.3))
NEEDS = {"enemy": ("az", "el", "dist", "tele"), "bar": ("y",), "wall": ("side", "x")}
# Same numbers as apps/weave/sim.gd. The head is a ball HEAD_R round the eye for bullets (BULLET_R more for the
# bullet's own size); its crown is HEAD_TOP above the eye and its sides HEAD_SIDE out from it for obstacles.
HEAD_R = 0.11
BULLET_R = 0.07
HEAD_TOP = 0.12
HEAD_SIDE = 0.1
# Room for a head that is still moving while the threat passes, and for the checker's grid.
MARGIN = 0.03
CELL = 0.025
# speed: how fast the head is asked to move (m/s; 1.5 is a quick human lean); reach: how far it leans or steps
# from the stance (1x1 m play space: 0.5); duck: how deep below the standing eye (a deep duck: 0.6); bullet: the
# speeds bullets fly at (m/s); flight: least time a bullet is in the air; view: half-width of the front arc.
LIMITS = {
    "easy": {"speed": 0.5, "reach": 0.35, "duck": 0.4, "bullet": (2.5, 4.5), "flight": 2.0, "view": 45.0},
    "normal": {"speed": 0.9, "reach": 0.42, "duck": 0.5, "bullet": (3.0, 5.5), "flight": 1.5, "view": 55.0},
    "hard": {"speed": 1.5, "reach": 0.5, "duck": 0.6, "bullet": (3.0, 6.5), "flight": 1.2, "view": 60.0},
}


def polar(az: float, el: float, dist: float) -> np.ndarray:
    """Where an enemy stands relative to the stance eye: az clockwise from forward (-z), el above the horizontal."""
    a = math.radians(az)
    return np.array([math.sin(a) * dist, dist * math.tan(math.radians(el)), -math.cos(a) * dist])


def bullets(m: dict) -> list:
    """Every bullet the map fires, as {t, at, from, to, enemy}: it flies in a straight line from its enemy to `to`
    in the head plane (z = 0) of the stance, getting there at `at`."""
    out = []
    for i, e in enumerate(m["events"]):
        for s in e.get("shots", []):
            out.append({"t": s["t"], "at": s["at"], "from": polar(e["az"], e["el"], e["dist"]),
                        "to": np.array([s["aim"][0], s["aim"][1], 0.0]), "enemy": i})
    return out


def line_dist(b: dict, points: np.ndarray) -> np.ndarray:
    """Distance from each (x, y) head position in the stance's head plane to the bullet's line."""
    d = b["to"] - b["from"]
    d = d / np.linalg.norm(d)
    p = np.atleast_2d(points)
    rel = np.column_stack([p[:, 0], p[:, 1], np.zeros(len(p))]) - b["to"]
    return np.linalg.norm(rel - np.outer(rel @ d, d), axis=1)


def bullet_hits(b: dict, head: tuple, margin: float = 0.0) -> bool:
    return bool(line_dist(b, np.array([head]))[0] < HEAD_R + BULLET_R + margin)


def obstacle_hits(e: dict, heads: np.ndarray, margin: float = 0.0) -> np.ndarray:
    p = np.atleast_2d(heads)
    if e["kind"] == "bar":
        return p[:, 1] + HEAD_TOP + margin > e["y"]
    if e["side"] == "l":
        return p[:, 0] - HEAD_SIDE - margin < e["x"]
    return p[:, 0] + HEAD_SIDE + margin > e["x"]


def validate(m: dict) -> list:
    errors = []
    if m.get("format") != FORMAT:
        errors.append(f"format is {m.get('format')!r}, want {FORMAT!r}")
    if m.get("difficulty") not in LIMITS:
        errors.append(f"difficulty {m.get('difficulty')!r} not one of {list(LIMITS)}")
    if not isinstance(m.get("bpm"), (int, float)) or m["bpm"] <= 0:
        errors.append(f"bpm {m.get('bpm')!r} must be positive")
    last = -math.inf
    for i, e in enumerate(m.get("events", [])):
        where = f"event {i} (t={e.get('t')})"
        if not isinstance(e.get("t"), (int, float)):
            errors.append(f"{where}: no time")
            continue
        if e["t"] < last:
            errors.append(f"{where}: out of order")
        last = e["t"]
        kind = e.get("kind")
        if kind not in KINDS:
            errors.append(f"{where}: kind {kind!r} not one of {KINDS}")
            continue
        missing = [k for k in NEEDS["enemy" if kind in ENEMIES else kind] if k not in e]
        errors += [f"{where}: {kind} needs {k}" for k in missing]
        for key, (lo, hi) in RANGES.items():
            if key in e and not (isinstance(e[key], (int, float)) and lo <= e[key] <= hi):
                errors.append(f"{where}: {key} {e[key]!r} outside {lo}..{hi}")
        if kind == "wall" and e.get("side") not in ("l", "r"):
            errors.append(f"{where}: side {e.get('side')!r} must be l or r")
        if kind not in SHOOTERS and e.get("shots"):
            errors.append(f"{where}: a {kind} does not shoot")
        for s in e.get("shots", []):
            if not all(isinstance(s.get(k), (int, float)) for k in ("t", "at")):
                errors.append(f"{where}: a shot needs t and at")
                continue
            if s["t"] < e["t"] - 1e-6:
                errors.append(f"{where}: shot at {s['t']} before it lands")
            if s["at"] <= s["t"]:
                errors.append(f"{where}: shot at {s['t']} arrives before it is fired")
            aim = s.get("aim")
            if not (isinstance(aim, list) and len(aim) == 2 and all(lo <= v <= hi for v, (lo, hi) in zip(aim, AIM_RANGE))):
                errors.append(f"{where}: aim {aim!r} outside {AIM_RANGE}")
    return errors


def grid(lim: dict) -> np.ndarray:
    xs = np.arange(-lim["reach"], lim["reach"] + 1e-9, CELL)
    ys = np.arange(-lim["duck"], 1e-9, CELL)
    return np.array([(x, y) for x in xs for y in ys])


def threats(m: dict) -> list:
    """(time, event index, what) for every bullet and obstacle, in time order."""
    out = [(b["at"], b["enemy"], ("bullet", b)) for b in bullets(m)]
    out += [(e["t"], i, ("obstacle", e)) for i, e in enumerate(m["events"]) if e["kind"] in OBSTACLES]
    return sorted(out, key=lambda x: x[0])


def dodge_issues(m: dict, lim: dict) -> dict:
    """{event index: reason} for the threats that leave the player no reachable safe head position."""
    cells = grid(lim)
    dist = np.linalg.norm(cells[:, None, :] - cells[None, :, :], axis=2)
    reach = np.all(np.abs(cells) < CELL / 2, axis=1)
    out = {}
    now = 0.0
    group: list = []
    pending = threats(m)
    for k, th in enumerate(pending):
        group.append(th)
        if k + 1 < len(pending) and pending[k + 1][0] - th[0] < 1e-6:
            continue
        t = th[0]
        reach = (dist[:, reach] <= lim["speed"] * (t - now) + 1e-9).any(axis=1)
        now = t
        hit = np.zeros(len(cells), dtype=bool)
        for _, _, (what, x) in group:
            hit |= line_dist(x, cells) < HEAD_R + BULLET_R + MARGIN if what == "bullet" else obstacle_hits(x, cells, MARGIN)
        if (reach & ~hit).any():
            reach &= ~hit
        else:
            for _, i, _ in group:
                out[i] = f"dodge: no safe head position within reach at {t:.2f} s"
            reach = ~hit if (~hit).any() else reach
        group = []
    return out


def enemy_reasons(m: dict, e: dict, lim: dict) -> list:
    out = []
    if abs(e["az"]) > lim["view"] + 1e-6:
        out.append(f"out of view: at {e['az']:.0f} deg")
    lo, hi = lim["bullet"]
    for s in e.get("shots", []):
        flight = s["at"] - s["t"]
        speed = float(np.linalg.norm(np.array([s["aim"][0], s["aim"][1], 0.0]) - polar(e["az"], e["el"], e["dist"]))) / flight
        if not lo - 1e-6 <= speed <= hi + 1e-6:
            out.append(f"speed: bullet at {s['t']} flies {speed:.1f} m/s")
        if flight < lim["flight"] - 1e-6:
            out.append(f"flight: bullet at {s['t']} in the air {flight:.2f} s")
    return out


def phrase_density(m: dict) -> list:
    """(energy, things to shoot or dodge per beat) per phrase."""
    bs = 60.0 / m["bpm"]
    when = [e["t"] for e in m["events"] if e["kind"] in ENEMIES] + [th[0] for th in threats(m)]
    return [(p["energy"], sum(p["t"] <= t < p["end"] for t in when) * bs / (p["end"] - p["t"]))
            for p in m.get("phrases", []) if "energy" in p and p["end"] > p["t"]]


def report(m: dict, difficulty: str | None = None) -> dict:
    difficulty = difficulty or m.get("difficulty", "normal")
    lim = LIMITS[difficulty]
    events = m["events"]
    reasons = {i: enemy_reasons(m, e, lim) for i, e in enumerate(events) if e["kind"] in ENEMIES}
    for i, why in dodge_issues(m, lim).items():
        reasons.setdefault(i, []).append(why)
    issues = [{"event": i, "t": events[i]["t"], "kind": events[i]["kind"], "reasons": list(dict.fromkeys(r))}
              for i, r in sorted(reasons.items()) if r]
    shots = bullets(m)
    speeds = [float(np.linalg.norm(b["to"] - b["from"])) / (b["at"] - b["t"]) for b in shots]
    enemies = [e for e in events if e["kind"] in ENEMIES]
    return {
        "difficulty": difficulty,
        "enemies": len(enemies),
        "bullets": len(shots),
        "obstacles": sum(e["kind"] in OBSTACLES for e in events),
        "flagged": len(issues),
        "intensity": rhythm.intensity(phrase_density(m)),
        "speeds": [round(min(speeds), 1), round(max(speeds), 1)] if speeds else None,
        "arc": [min((e["az"] for e in enemies), default=0.0), max((e["az"] for e in enemies), default=0.0)],
        "kinds": Counter(e["kind"] for e in events),
        "reasons": Counter(r.split(":")[0] for x in issues for r in x["reasons"]),
        "issues": issues,
    }


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("maps", nargs="+")
    p.add_argument("--difficulty", choices=LIMITS, help="default: the map's own")
    p.add_argument("--all", action="store_true", help="list every flagged event, not just the first few")
    a = p.parse_args()
    out = {}
    bad = False
    for path in a.maps:
        with open(path) as f:
            m = json.load(f)
        errors = validate(m)
        if errors:
            bad = True
            out[path] = {"errors": errors}
            continue
        r = report(m, a.difficulty)
        bad |= r["flagged"] > 0
        out[path] = r if a.all else {k: v for k, v in r.items() if k != "issues"} | {"first": r["issues"][:5]}
    json.dump(out if len(out) > 1 else next(iter(out.values())), sys.stdout, indent=1)
    print()
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
