#!/usr/bin/env python3
"""Validator and flow checker for beatshot maps (format in apps/beatshot/README.md, "Map format").

usage: beatshotflow.py <map.json>... [--difficulty easy|normal|hard] [--all]   (default: the map's own difficulty)

The player glides forward on a rail (or stands still) and every target stays in the front arc. Each target is judged
against the one before it for the same hand (sweep speed, rest), against the arc wherever it is during its life (seen,
landing, leaving, at any rail speed), against how close it gets, and against targets visible with it (stack). The map
as a whole reports how its density follows the music's energy (intensity) and how often hands alternate.
"""
import argparse
import json
import math
import sys
from collections import Counter

import rhythm

FORMAT = "beatshot/3"
TARGETS = ("drone", "gunner", "heavy")
OBSTACLES = ("bar", "wall")
KINDS = TARGETS + OBSTACLES
MOVES = ("in", "rise", "drop", "step-l", "step-r", "strafe-l", "strafe-r", "advance")
RANGES = {"az": (-90.0, 90.0), "el": (-30.0, 60.0), "dist": (4.0, 20.0), "tele": (0.5, 8.0), "y": (0.8, 1.8)}
NEEDS = {"target": ("hand", "az", "el", "dist", "tele", "move"), "bar": ("y",), "wall": ("side",)}
# Same numbers as apps/beatshot/sim.gd: how each move displaces a target from where it lands.
EYE = 1.5
IN_M, RISE_M, DROP_M = 8.0, 3.0, 4.0
STEP_M, STEP_SHARE = 1.6, 0.4
STRAFE_V, ADVANCE_V = 1.2, 1.0
# Beats a target stays after landing (a gunner one more per shot); the game's LINGER_BEATS.
LINGER_BEATS = 2
# Fastest rail the game offers, metres per beat; checks hold from standing still up to this.
RAIL_MAX = 1.5
# Nearer than this a target is on top of the player.
MIN_DIST = 3.0
HEAVY_HP = 2
# Targets this close together in time and angle read as one.
STACK_DEG = 8.0
STACK_BEATS = 0.5
MAX_RUN = 6
# view: half-width of the front arc every target stays in; sweep: aim speed one hand is asked for (deg/s); gap: least
# time between one hand's shots; tele: least time a target is seen before it lands; cross: how far past the middle a
# hand reaches to the other side.
LIMITS = {
    "easy": {"view": 45.0, "sweep": 90.0, "gap": 0.5, "tele": 1.2, "cross": 10.0},
    "normal": {"view": 55.0, "sweep": 160.0, "gap": 0.3, "tele": 0.8, "cross": 20.0},
    "hard": {"view": 60.0, "sweep": 240.0, "gap": 0.2, "tele": 0.6, "cross": 30.0},
}


def aim(az: float, el: float) -> tuple:
    a, e = math.radians(az), math.radians(el)
    return (math.sin(a) * math.cos(e), math.sin(e), -math.cos(a) * math.cos(e))


def angle(p: dict, q: dict) -> float:
    u, v = aim(p["az"], p["el"]), aim(q["az"], q["el"])
    return math.degrees(math.acos(max(-1.0, min(1.0, sum(a * b for a, b in zip(u, v))))))


def beat_s(m: dict) -> float:
    return 60.0 / m["bpm"]


def life(m: dict, e: dict) -> tuple:
    """(seconds before landing it is seen, seconds after landing it stays)."""
    return e["tele"] * beat_s(m), (LINGER_BEATS + e.get("shots", 0)) * beat_s(m)


def rel_pos(e: dict, u: float, tele_s: float, rail: float) -> tuple:
    """Where e is relative to the player u seconds after it lands, the player gliding forward (-z) at rail m/s."""
    a, el = math.radians(e["az"]), math.radians(e["el"])
    out, right = (math.sin(a), 0.0, -math.cos(a)), (math.cos(a), 0.0, math.sin(a))
    land = (out[0] * e["dist"], EYE + e["dist"] * math.tan(el), out[2] * e["dist"])
    s = min(max(-u / tele_s, 0.0), 1.0)
    off = (0.0, 0.0, 0.0)
    mv = e["move"]
    if mv == "in":
        off = tuple(c * IN_M * s ** 3 for c in out)
    elif mv == "rise":
        off = (0.0, -RISE_M * s ** 3, 0.0)
    elif mv == "drop":
        off = (0.0, DROP_M * s ** 3, 0.0)
    elif mv in ("step-l", "step-r"):
        k = min(s / STEP_SHARE, 1.0)
        side = -1.0 if mv == "step-l" else 1.0
        off = tuple(c * side * STEP_M * k * k * (3 - 2 * k) for c in right)
    elif mv in ("strafe-l", "strafe-r"):
        off = tuple(c * (-1.0 if mv == "strafe-l" else 1.0) * STRAFE_V * u for c in right)
    elif mv == "advance":
        off = tuple(c * -ADVANCE_V * u for c in out)
    return (land[0] + off[0], land[1] + off[1], land[2] + off[2] + rail * u)


def shots_needed(m: dict, e: dict) -> list:
    """Times one hand must fire at e."""
    return [e["t"] + k * beat_s(m) for k in range(HEAVY_HP if e["kind"] == "heavy" else 1)]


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
        for key in NEEDS["target" if kind in TARGETS else kind]:
            if key not in e:
                errors.append(f"{where}: {kind} needs {key}")
        for key, (lo, hi) in RANGES.items():
            if key in e and not (isinstance(e[key], (int, float)) and lo <= e[key] <= hi):
                errors.append(f"{where}: {key} {e[key]!r} outside {lo}..{hi}")
        if kind in TARGETS and e.get("hand") not in ("l", "r"):
            errors.append(f"{where}: hand {e.get('hand')!r} must be l or r")
        if kind in TARGETS and "move" in e and e["move"] not in MOVES:
            errors.append(f"{where}: move {e['move']!r} not one of {MOVES}")
        if "shots" in e and not (isinstance(e["shots"], int) and 0 <= e["shots"] <= 4):
            errors.append(f"{where}: shots {e['shots']!r} must be 0..4")
        if kind == "wall" and e.get("side") not in ("l", "r"):
            errors.append(f"{where}: side {e.get('side')!r} must be l or r")
    return errors


def target_reasons(m: dict, e: dict, prev: dict | None, lim: dict) -> list:
    """Why target e is hard to play: prev is the same hand's previous target."""
    out = []
    before, after = life(m, e)
    if before < lim["tele"] - 1e-6:
        out.append(f"telegraph: seen {before:.2f} s before it lands")
    for rail in (0.0, RAIL_MAX / beat_s(m)):
        for when, u in (("appears", -before), ("lands", 0.0), ("leaves", after)):
            x, _, z = rel_pos(e, u, before, rail)
            az = math.degrees(math.atan2(x, -z))
            if abs(az) > lim["view"] + 1e-6:
                out.append(f"out of view: {when} at {az:.0f} deg (rail {rail:.1f} m/s)")
            if when == "leaves" and math.hypot(x, z) < MIN_DIST:
                out.append(f"too close: {math.hypot(x, z):.1f} m away when it leaves (rail {rail:.1f} m/s)")
    rel = e["az"] * (1 if e["hand"] == "l" else -1)
    if rel > lim["cross"]:
        out.append(f"crossed: {e['hand']} hand reaches {rel:.0f} deg to the other side")
    if prev is not None:
        gap = e["t"] - shots_needed(m, prev)[-1]
        if gap < lim["gap"] - 1e-6:
            out.append(f"rushed: {gap:.2f} s after the same hand's last shot")
        elif angle(prev, e) / gap > lim["sweep"]:
            out.append(f"sweep: {angle(prev, e):.0f} deg in {gap:.2f} s")
    return list(dict.fromkeys(out))


def phrase_density(m: dict, targets: list) -> list:
    """(energy, shots per beat) per phrase that has an energy."""
    bs = beat_s(m)
    out = []
    for p in m.get("phrases", []):
        if "energy" not in p or p["end"] <= p["t"]:
            continue
        shots = sum(len(shots_needed(m, e)) for e in targets if p["t"] <= e["t"] < p["end"])
        out.append((p["energy"], shots * bs / (p["end"] - p["t"])))
    return out


def report(m: dict, difficulty: str | None = None) -> dict:
    difficulty = difficulty or m.get("difficulty", "normal")
    lim = LIMITS[difficulty]
    m = m | {"events": sorted(m["events"], key=lambda e: e["t"])}
    bs = beat_s(m)
    targets = [e for e in m["events"] if e["kind"] in TARGETS]
    issues = []
    last: dict = {"l": None, "r": None}
    run_hand, run = None, 0
    seen: list = []
    for i, e in enumerate(m["events"]):
        if e["kind"] not in TARGETS:
            continue
        why = target_reasons(m, e, last[e["hand"]], lim)
        why += [f"stack: {angle(o, e):.0f} deg from the target at {o['t']}" for o in seen
                if e["t"] - o["t"] < STACK_BEATS * bs and angle(o, e) < STACK_DEG]
        seen.append(e)
        double = any(o is not e and abs(o["t"] - e["t"]) < 1e-3 for o in targets)
        run = run + 1 if e["hand"] == run_hand and not double else 1
        run_hand = e["hand"]
        if run > MAX_RUN:
            why.append(f"one-hand run: {run} {e['hand']} targets in a row")
        last[e["hand"]] = e
        if why:
            issues.append({"event": i, "t": e["t"], "kind": e["kind"], "reasons": why})
    switches = [a["hand"] != b["hand"] for a, b in zip(targets, targets[1:]) if b["t"] - a["t"] > 1e-3]
    return {
        "difficulty": difficulty,
        "targets": len(targets),
        "flagged": len(issues),
        "flow": round(100.0 * (1.0 - len(issues) / max(len(targets), 1)), 1),
        "intensity": rhythm.intensity(phrase_density(m, targets)),
        "alternation": round(sum(switches) / len(switches), 2) if switches else None,
        "arc": [min((e["az"] for e in targets), default=0.0), max((e["az"] for e in targets), default=0.0)],
        "moves": Counter(e["move"] for e in targets),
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
        out[path] = r if a.all else {k: v for k, v in r.items() if k != "issues"} | {"first": r["issues"][:5]}
    json.dump(out if len(out) > 1 else next(iter(out.values())), sys.stdout, indent=1)
    print()
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
