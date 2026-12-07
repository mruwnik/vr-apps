#!/usr/bin/env python3
"""Flow checker for slash charts: models where each hand is after each cut and scores how naturally the next cut follows.

usage: slashflow.py <map.json>... [--strict loose|normal|strict] [--all]   (default strictness: the map's "strict")

A cut through a block at c along d runs from c - d*SWING_HALF to c + d*SWING_HALF; the hand ends there. The next cut by
that hand costs the time to travel to its start and to turn the swing around, over the time it has. Cost 1.0 means the
hand needs all the time there is; awkward positions add fixed penalties.
"""
import argparse
import json
import math
import sys
from collections import Counter

CELL_M = 0.6
ROW_Y = (0.9, 1.5, 2.1)
# Same order as SlashSim.DIRS: up, down, left, right, up-left, up-right, down-left, down-right (x right, y up).
DIRS = ((0, 1), (0, -1), (-1, 0), (1, 0), (-0.7071068, 0.7071068), (0.7071068, 0.7071068), (-0.7071068, -0.7071068), (0.7071068, -0.7071068))
SWING_HALF = 0.45
# A hand can start or finish its swing anywhere this near the ideal point.
SLACK_M = 0.3
HAND_SPEED = 3.0
SWING_S = 0.1
# Turning the swing back the way it came is free up to this angle; a full same-way-again needs WINDUP_S to recock.
FREE_TURN = 45.0
WINDUP_S = 0.35
CROSS_FROM_M = 0.45
BACKHAND_FROM_M = 0.3
CROSS_WINDOW_S = 0.6
OPPOSITE = {0: 1, 1: 0, 2: 3, 3: 2, 4: 7, 5: 6, 6: 5, 7: 4}
# A same-way-again cut breaks the swing's rhythm even when there is time to recock, unless the hand rested.
RESET_S = 1.5
PENALTY = {"crossover": 1.0, "hands cross": 1.0, "backhand": 0.75, "stack": 1.0, "wind-up": 0.75}
LIMITS = {"loose": 1.0, "normal": 0.75, "strict": 0.5}


def side(hand: str) -> int:
    return 1 if hand == "r" else -1


def center(n: dict) -> tuple:
    return ((n["col"] - 1.5) * CELL_M, ROW_Y[n["row"]])


def along(p: tuple, d: tuple, k: float) -> tuple:
    return (p[0] + d[0] * k, p[1] + d[1] * k)


def turn_deg(prev_d: tuple, d: tuple) -> float:
    """0 when d swings straight back the way prev_d came, 180 when it goes the same way again."""
    dot = -(prev_d[0] * d[0] + prev_d[1] * d[1])
    return math.degrees(math.acos(max(-1.0, min(1.0, dot))))


def resolve(prev: dict | None, n: dict) -> dict:
    """A dot is cut whichever way flows best: straight back from the last cut, or down to start."""
    if n["dir"] >= 0:
        return n
    return n | {"dir": OPPOSITE[prev["dir"]] if prev is not None else 1}


def placement_penalties(n: dict, d: tuple, other: dict | None) -> list:
    s = side(n["hand"])
    c = center(n)
    start = along(c, d, -SWING_HALF)
    out = []
    if c[0] * s < -CROSS_FROM_M:
        out.append(("crossover", f"{n['hand']} hand in column {n['col']}"))
    if d[0] * s > 0.5 and start[0] * s < -BACKHAND_FROM_M:
        out.append(("backhand", "swing outward from across the body"))
    if other is not None and n["t"] - other["t"] <= CROSS_WINDOW_S and (c[0] - center(other)[0]) * s < -0.15:
        out.append(("hands cross", f"{other['hand']} hand at column {other['col']} {n['t'] - other['t']:.2f} s before"))
    return out


def transition(prev: dict | None, n: dict, other: dict | None) -> tuple:
    """(cost, reasons, n with a dot resolved) of cutting n after the same hand's resolved prev; other is the other
    hand's latest cut."""
    n = resolve(prev, n)
    d = DIRS[n["dir"]]
    reasons = placement_penalties(n, d, other)
    cost = sum(PENALTY[k] for k, _ in reasons)
    if prev is None:
        return cost, [f"{k}: {why}" for k, why in reasons], n
    pd = DIRS[prev["dir"]]
    end = along(center(prev), pd, SWING_HALF)
    start = along(center(n), d, -SWING_HALF)
    travel = max(0.0, math.dist(end, start) - SLACK_M)
    turn = turn_deg(pd, d)
    gap = n["t"] - prev["t"]
    windup = WINDUP_S * min(max((turn - FREE_TURN) / (180.0 - FREE_TURN), 0.0), 1.0)
    have = max(gap - SWING_S, 0.05)
    load = (travel / HAND_SPEED + windup) / have
    if turn >= 120 and gap < RESET_S:
        cost += PENALTY["wind-up"]
        reasons.append(("wind-up", f"same way again {gap:.2f} s after the last cut"))
    elif windup > 0:
        reasons.append(("turn", f"{turn:.0f} deg from straight back"))
    if travel / HAND_SPEED > 0.1:
        reasons.append(("jump", f"{travel + SLACK_M:.2f} m to the next start"))
    if load >= 1.0:
        reasons.append(("rushed", f"needs {load * have:.2f} s, has {have:.2f} s"))
    return cost + load, [f"{k}: {why}" for k, why in reasons], n


def stack_problem(first: dict, n: dict) -> str | None:
    """Same hand, same time as the resolved first: one swing takes both only if they point the same way and line up
    along it."""
    if n["dir"] >= 0 and n["dir"] != first["dir"]:
        return "two directions at once"
    d = DIRS[first["dir"]]
    a, b = center(first), center(n)
    if abs(d[0] * (b[1] - a[1]) - d[1] * (b[0] - a[0])) > 0.1:
        return "cells not in line with the swing"
    return None


def report(m: dict, strict: str | None = None) -> dict:
    """strict defaults to the strictness the map was generated for."""
    strict = strict or m.get("strict", "normal")
    limit = LIMITS[strict]
    notes = m["notes"]
    last: dict = {"l": None, "r": None}
    issues = []
    scored = 0
    for i, n in enumerate(notes):
        h = n["hand"]
        prev = last[h]
        other = last["r" if h == "l" else "l"]
        if prev is not None and abs(n["t"] - prev["t"]) < 1e-3:
            why = stack_problem(prev, n)
            if why:
                issues.append({"note": i, "t": n["t"], "hand": h, "cost": PENALTY["stack"], "reasons": [f"stack: {why}"]})
            continue
        cost, reasons, last[h] = transition(prev, n, other)
        scored += 1
        if cost >= limit:
            issues.append({"note": i, "t": n["t"], "hand": h, "cost": round(cost, 2), "reasons": reasons})
    kinds = Counter(r.split(":")[0] for issue in issues for r in issue["reasons"])
    return {
        "strict": strict,
        "limit": limit,
        "cuts": scored,
        "flagged": len(issues),
        "flow": round(100.0 * (1.0 - len(issues) / max(scored, 1)), 1),
        "reasons": kinds,
        "issues": issues,
    }


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("maps", nargs="+")
    p.add_argument("--strict", choices=LIMITS, help="default: the map's own, else normal")
    p.add_argument("--all", action="store_true", help="list every flagged cut, not just the summary")
    a = p.parse_args()
    out = {}
    for path in a.maps:
        with open(path) as f:
            r = report(json.load(f), a.strict)
        out[path] = r if a.all else {k: v for k, v in r.items() if k != "issues"} | {"worst": sorted(r["issues"], key=lambda x: -x["cost"])[:5]}
    json.dump(out if len(out) > 1 else next(iter(out.values())), sys.stdout, indent=1)
    print()


if __name__ == "__main__":
    main()
