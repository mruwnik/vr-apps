#!/usr/bin/env python3
"""Check pads maps: every combo is one a body can throw and every swing one it can see coming.

usage: padflow.py <map.json>... [--all]   (exits 1 when a map does not validate or has flagged events)

Positions are metres from the stance eye (the head where the round started), x right, y up, -z forward, as in
apps/pads/sim.gd. Reasons an event is flagged:
- reach: the mitt is outside the punching shoulder's reach (too far to land, or too close to throw through);
- speed: less than the level's least gap between two punches;
- alternation: the same hand again before it can get back to guard and out to the next mitt, or sooner than the
  level's same-hand gap;
- clash: a punch due within the level's clear time of the coach's swing;
- telegraph: a swing whose wind-up is shorter than the level's least warning.
"""
import argparse
import json
import math
import sys
from collections import Counter
from pathlib import Path

import rhythm

FORMAT = "pads/1"
# Name: (hand, kind). Orthodox: the left hand leads.
PUNCHES = {"jab": ("l", "straight"), "cross": ("r", "straight"), "lead_hook": ("l", "hook"), "rear_hook": ("r", "hook"),
           "lead_upper": ("l", "upper"), "rear_upper": ("r", "upper")}
# Where the coach holds the mitt for each punch.
TARGETS = {"jab": (-0.1, -0.05, -0.5), "cross": (0.04, -0.05, -0.52), "lead_hook": (-0.16, -0.06, -0.38),
           "rear_hook": (0.16, -0.06, -0.38), "lead_upper": (-0.12, -0.28, -0.35), "rear_upper": (0.12, -0.28, -0.35)}
SWINGS = ("hook_l", "hook_r", "straight")
SHOULDER = {"l": (-0.18, -0.22, 0.05), "r": (0.18, -0.22, 0.05)}
GUARD = {"l": (-0.1, -0.12, -0.18), "r": (0.1, -0.12, -0.18)}
# Fist from shoulder: closer than the first leaves no room to throw, further than the second does not land.
REACH = (0.25, 0.68)
# The coach calls a combo this many beats before its first punch.
CALL_BEATS = 2
# min_gap: least time between two punches; same_hand: between two by one hand; hand_speed: mean fist speed back to
# guard and out again; clear: no punch this near a swing; min_tele: least wind-up of a swing, seconds.
LIMITS = {
    "easy": {"min_gap": 0.45, "same_hand": 0.9, "hand_speed": 2.0, "clear": 1.2, "min_tele": 1.2},
    "normal": {"min_gap": 0.3, "same_hand": 0.6, "hand_speed": 2.5, "clear": 0.8, "min_tele": 0.9},
    "hard": {"min_gap": 0.2, "same_hand": 0.45, "hand_speed": 3.0, "clear": 0.6, "min_tele": 0.7},
}


def load(path) -> dict:
    return json.loads(Path(path).read_text())


def validate(m: dict) -> list:
    errors = []
    if m.get("format") != FORMAT:
        errors.append(f"format {m.get('format')!r}, expected {FORMAT}")
    if m.get("difficulty") not in LIMITS:
        errors.append(f"difficulty {m.get('difficulty')!r}")
    if not m.get("bpm", 0) > 0:
        errors.append("bpm")
    times = [e.get("t") for e in m.get("events", [])]
    if times != sorted(times):
        errors.append("events not in time order")
    for i, e in enumerate(m.get("events", [])):
        if e.get("kind") == "punch":
            if e.get("punch") not in PUNCHES or len(e.get("at", [])) != 3 or not isinstance(e.get("combo"), int):
                errors.append(f"event {i}: punch needs punch, at [x, y, z] and combo")
        elif e.get("kind") == "swing":
            if e.get("swing") not in SWINGS or not e.get("tele", 0) > 0:
                errors.append(f"event {i}: swing needs swing and tele")
        else:
            errors.append(f"event {i}: kind {e.get('kind')!r}")
    return errors


def punch_reasons(m: dict, lim: dict) -> dict:
    out = {}
    events = m["events"]
    punches = [(i, e) for i, e in enumerate(events) if e["kind"] == "punch"]
    last = {}
    for k, (i, e) in enumerate(punches):
        hand = PUNCHES[e["punch"]][0]
        why = []
        if not REACH[0] <= math.dist(e["at"], SHOULDER[hand]) <= REACH[1]:
            why.append(f"reach: {math.dist(e['at'], SHOULDER[hand]):.2f} m from the shoulder")
        if k > 0 and e["t"] - punches[k - 1][1]["t"] < lim["min_gap"] - 1e-6:
            why.append(f"speed: {e['t'] - punches[k - 1][1]['t']:.2f} s after the last punch")
        if hand in last:
            prev = last[hand]
            gap = e["t"] - prev["t"]
            need = max(lim["same_hand"], (math.dist(prev["at"], GUARD[hand]) + math.dist(GUARD[hand], e["at"])) / lim["hand_speed"])
            if gap < need - 1e-6:
                why.append(f"alternation: same hand after {gap:.2f} s, needs {need:.2f}")
        last[hand] = e
        out[i] = why
    return out


def swing_reasons(m: dict, lim: dict) -> dict:
    beat_s = 60.0 / m["bpm"]
    times = [e["t"] for e in m["events"] if e["kind"] == "punch"]
    out = {}
    for i, e in enumerate(m["events"]):
        if e["kind"] != "swing":
            continue
        why = []
        near = min((abs(t - e["t"]) for t in times), default=math.inf)
        if near < lim["clear"] - 1e-6:
            why.append(f"clash: a punch {near:.2f} s from the swing")
        if e["tele"] * beat_s < lim["min_tele"] - 1e-6:
            why.append(f"telegraph: {e['tele'] * beat_s:.2f} s of wind-up")
        out[i] = why
    return out


def phrase_density(m: dict) -> list:
    return [(p["energy"], sum(p["t"] <= e["t"] < p["end"] for e in m["events"]) / max(p["end"] - p["t"], 1e-6))
            for p in m.get("phrases", [])]


def report(m: dict) -> dict:
    lim = LIMITS[m["difficulty"]]
    reasons = punch_reasons(m, lim) | swing_reasons(m, lim)
    events = m["events"]
    issues = [{"event": i, "t": events[i]["t"], "kind": events[i]["kind"], "reasons": r} for i, r in sorted(reasons.items()) if r]
    combos = Counter(e["combo"] for e in events if e["kind"] == "punch")
    return {
        "difficulty": m["difficulty"],
        "punches": sum(combos.values()),
        "combos": len(combos),
        "longest": max(combos.values(), default=0),
        "swings": sum(e["kind"] == "swing" for e in events),
        "flagged": len(issues),
        "intensity": rhythm.intensity(phrase_density(m)),
        "reasons": Counter(r.split(":")[0] for x in issues for r in x["reasons"]),
        "issues": issues,
    }


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("maps", nargs="+")
    p.add_argument("--all", action="store_true", help="list every flagged event, not just the first few")
    a = p.parse_args()
    bad = False
    for path in a.maps:
        m = load(path)
        errors = validate(m)
        if errors:
            bad = True
            print(f"{path}: invalid: {'; '.join(errors)}")
            continue
        r = report(m)
        bad |= r["flagged"] > 0
        print(f"{path}: {r['combos']} combos ({r['punches']} punches, longest {r['longest']}), {r['swings']} swings, "
              f"{r['flagged']} flagged, intensity {r['intensity']}")
        for x in r["issues"] if a.all else r["issues"][:5]:
            print(f"  t={x['t']} {x['kind']}: {'; '.join(x['reasons'])}")
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
