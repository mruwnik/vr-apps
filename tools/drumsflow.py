#!/usr/bin/env python3
"""Validator and playability checker for drums charts (format in apps/drums/README.md, "Chart format").

usage: drumsflow.py <chart.json>... [--difficulty easy|normal|hard] [--all]   (default: the chart's own difficulty)

Every note becomes strokes: one hand for a don or rim, both for a big hit, alternating hands at ROLL_HZ through a
roll. Each stroke is checked against the level's body: notes no closer than its hit rate, a hand never asked to
strike again before it can (it should have alternated), a hand's travel between drums smooth enough for an arm, and
the body's squat and torso turn changing no faster than a person does. Nothing else may sound during a roll.
"""
import argparse
import json
import math
import sys
from collections import Counter
from pathlib import Path

import rhythm

FORMAT = "drums/1"
KINDS = ("don", "big", "roll", "rim")
LAYOUT = json.loads((Path(__file__).resolve().parent.parent / "apps" / "drums" / "layout.json").read_text())
DRUMS = LAYOUT["drums"]
# A roll counts when it gets this many hits a second (apps/drums/world.gd ROLL_MIN_HZ); the checker plays it at that.
ROLL_HZ = 4.0
# How far the head drops for a squat drum, and how far the torso turns: whatever of a drum's angle the arms and a
# turned head do not cover.
SQUAT_M = 0.45
FREE_YAW = 30.0
# Effort of a hit by the pose it asks for, for the report's `effort`.
EFFORT = {"stand": 1.0, "turn": 1.5, "reach": 2.0, "squat": 2.5}
# rate: most notes a second; hand_hz: most strokes a second for one hand; hand_accel: m/s^2 a hand moving between
# drums peaks at; head_speed: m/s the head drops or rises (squats); yaw_speed: deg/s the torso turns.
LIMITS = {
    "easy": {"rate": 3.0, "hand_hz": 2.5, "hand_accel": 20.0, "head_speed": 0.6, "yaw_speed": 120.0},
    "normal": {"rate": 5.0, "hand_hz": 3.5, "hand_accel": 35.0, "head_speed": 0.9, "yaw_speed": 180.0},
    "hard": {"rate": 8.0, "hand_hz": 5.0, "hand_accel": 55.0, "head_speed": 1.2, "yaw_speed": 240.0},
}
# A smooth (minimum-jerk) move of length L in time T peaks at JERK_PEAK * L / T^2. A hand moving between drums also
# needs STROKE_S for the strokes at either end.
JERK_PEAK = 5.774
STROKE_S = 0.1
SLACK = 1e-6


def centre(drum: str) -> tuple:
    d = DRUMS[drum]
    a = math.radians(d["az"])
    return (math.sin(a) * d["dist"], d["y"], -math.cos(a) * d["dist"])


def body(drum: str) -> tuple:
    """(head drop, torso yaw) a drum asks for."""
    d = DRUMS[drum]
    return (SQUAT_M if d["pose"] == "squat" else 0.0, math.copysign(max(abs(d["az"]) - FREE_YAW, 0.0), d["az"]))


def travel_s(a: str, b: str, lim: dict) -> float:
    return math.sqrt(JERK_PEAK * math.dist(centre(a), centre(b)) / lim["hand_accel"])


def strokes(notes: list) -> list:
    out = []
    for i, n in enumerate(notes):
        if n["kind"] == "big":
            out += [{"t": n["t"], "hand": h, "drum": n["drum"], "note": i} for h in "lr"]
        elif n["kind"] == "roll":
            k = 0
            while n["t"] + k / ROLL_HZ <= n["end"] + SLACK:
                out.append({"t": round(n["t"] + k / ROLL_HZ, 4), "hand": "rl"[k % 2], "drum": n["drum"], "note": i, "roll": True})
                k += 1
        else:
            out.append({"t": n["t"], "hand": n["hand"], "drum": n["drum"], "note": i})
    return sorted(out, key=lambda s: s["t"])


def problems(state: dict, s: dict, lim: dict) -> list:
    """Why stroke `s` cannot follow the strokes `state` has seen."""
    why = []
    prev, last = state.get("prev"), state.get(s["hand"])
    if prev and prev["note"] != s["note"] and 0 < s["t"] - prev["t"] < 1.0 / lim["rate"] - SLACK:
        why.append("rate")
    if last:
        dt = s["t"] - last["t"]
        if dt < 1.0 / lim["hand_hz"] - SLACK:
            why.append("alternate")
        elif last["drum"] != s["drum"] and dt < STROKE_S + travel_s(last["drum"], s["drum"], lim) - SLACK:
            why.append("travel")
    if prev and s["t"] > prev["t"]:
        dt = s["t"] - prev["t"]
        (h0, y0), (h1, y1) = body(prev["drum"]), body(s["drum"])
        if abs(h1 - h0) > lim["head_speed"] * dt + SLACK or abs(y1 - y0) > lim["yaw_speed"] * dt + SLACK:
            why.append("body")
    roll = state.get("roll")
    if roll and roll["note"] != s["note"] and s["t"] <= roll["end"] + SLACK:
        why.append("roll")
    return why


def advance(state: dict, s: dict, note: dict) -> None:
    state[s["hand"]] = s
    state["prev"] = s
    if note["kind"] == "roll":
        state["roll"] = {"note": s["note"], "end": note["end"]}


def issues(m: dict, lim: dict) -> list:
    state: dict = {}
    out = []
    for s in strokes(m["notes"]):
        n = m["notes"][s["note"]]
        out += [{"note": s["note"], "t": n["t"], "kind": n["kind"], "why": w} for w in problems(state, s, lim)]
        advance(state, s, n)
    return list({(i["note"], i["why"]): i for i in out}.values())


def validate(m: dict) -> list:
    errors = [] if m.get("format") == FORMAT else [f"format {m.get('format')!r}, expected {FORMAT}"]
    last = -math.inf
    for i, n in enumerate(m.get("notes", [])):
        where = f"note {i} at {n.get('t')}"
        if n.get("kind") not in KINDS:
            errors.append(f"{where}: kind {n.get('kind')!r}")
        if n.get("drum") not in DRUMS:
            errors.append(f"{where}: drum {n.get('drum')!r}")
        if n.get("kind") in ("don", "rim") and n.get("hand") not in ("l", "r"):
            errors.append(f"{where}: hand {n.get('hand')!r}")
        if n.get("kind") == "roll" and not n.get("end", -math.inf) > n["t"]:
            errors.append(f"{where}: end {n.get('end')} not after t")
        if n.get("t", -math.inf) < last:
            errors.append(f"{where}: out of order")
        last = n.get("t", last)
    return errors


def pose_seconds(m: dict, beat_s: float) -> Counter:
    notes = m["notes"]
    out: Counter = Counter()
    for n, nxt in zip(notes, notes[1:] + [None]):
        span = n["end"] - n["t"] if n["kind"] == "roll" else min((nxt["t"] if nxt else n["t"]) - n["t"], 2 * beat_s)
        out[DRUMS[n["drum"]]["pose"]] += span
    return out


def phrase_load(m: dict, beat_s: float, weight) -> list:
    pairs = []
    for p in m["phrases"]:
        inside = [n for n in m["notes"] if p["t"] <= n["t"] < p["end"]]
        pairs.append((p["energy"], sum(weight(n) for n in inside) / max((p["end"] - p["t"]) / beat_s, 1.0)))
    return pairs


def left_share(notes: list) -> float:
    """Of the notes on the drums that come in pairs, the share on the left ones (0.5 when there are none)."""
    sides = [n["drum"][-1] for n in notes if n["drum"][-2:] in ("_l", "_r")]
    return round(sides.count("l") / len(sides), 3) if sides else 0.5


def report(m: dict, difficulty: str | None = None) -> dict:
    difficulty = difficulty or m.get("difficulty", "normal")
    found = issues(m, LIMITS[difficulty])
    beat_s = 60.0 / m["bpm"]
    poses = pose_seconds(m, beat_s)
    return {
        "difficulty": difficulty,
        "notes": len(m["notes"]),
        "kinds": Counter(n["kind"] for n in m["notes"]),
        "flagged": len({i["note"] for i in found}),
        "intensity": rhythm.intensity(phrase_load(m, beat_s, lambda n: 1.0)),
        "effort": rhythm.intensity(phrase_load(m, beat_s, lambda n: EFFORT[DRUMS[n["drum"]]["pose"]])),
        **{f"{p}_s": round(poses[p], 1) for p in EFFORT},
        "left_share": left_share(m["notes"]),
        "reasons": Counter(i["why"] for i in found),
        "issues": found,
    }


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("charts", nargs="+")
    p.add_argument("--difficulty", choices=LIMITS, help="default: the chart's own")
    p.add_argument("--all", action="store_true", help="list every flagged note, not just the first few")
    a = p.parse_args()
    out = {}
    bad = False
    for path in a.charts:
        m = json.loads(Path(path).read_text())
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
