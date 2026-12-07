#!/usr/bin/env python3
"""Generate drums charts from songs/<slug>.beats.json: apps/drums/maps/<slug>.json (normal), <slug>.easy.json, <slug>.hard.json.

usage: drumsmap.py <slug> [--beats PATH] [--maps DIR] [--difficulty easy|normal|hard]...

The song is cut into 4-bar phrases with a level from their energy (rhythm.phrases). Each phrase gets a station, the
part of the workout it asks for: the chest drum when calm, the side drums (torso turns) from mid, the low drums
(squats) and high drums (reaches) when loud. Notes fall on the beat grid, denser when louder, with off-beats where
the song has an onset. Big two-hand hits mark loud downbeats, the last note of every other bar is a rim, and loud
phrases end in a roll. Every note is checked against drumsflow's body limits before it is placed, with the other
hand or as a single hit when that is what fits, else it is left out.
"""
import argparse
import json
from pathlib import Path

import drumsflow as flow
import rhythm

ROOT = Path(__file__).resolve().parent.parent
FIRST_NOTE_S = 3.0
# step: beats between notes per level (0.5 adds off-beats where the song has an onset); big: which downbeats of loud
# phrases get a two-hand hit ("phrase": the first, "bar": every bar's); roll: beats of the roll that ends a phrase of
# level roll_from or louder; swap_bars: bars between swaps of side (easy turns more slowly).
DIFFICULTY = {
    "easy": {"step": {"calm": 2, "mid": 2, "loud": 1, "peak": 1}, "big": "phrase", "roll": 2, "roll_from": "peak", "swap_bars": 2},
    "normal": {"step": {"calm": 2, "mid": 1, "loud": 1, "peak": 0.5}, "big": "phrase", "roll": 2, "roll_from": "loud", "swap_bars": 1},
    "hard": {"step": {"calm": 2, "mid": 1, "loud": 0.5, "peak": 0.5}, "big": "bar", "roll": 3, "roll_from": "loud", "swap_bars": 1},
}
# The stations quiet levels cycle through, phrase by phrase; loud phrases share one cycle (peaks skip its turns), so
# squats and reaches take turns instead of stacking up.
PROGRAM = {"calm": ["stand"], "mid": ["stand", "turn"]}
LOUD_PROGRAM = ["squat", "reach", "turn"]
LOUD = ("loud", "peak")
PHRASE_BEATS = rhythm.BARS_PER_PHRASE * rhythm.BEATS_PER_BAR
ONSET_NEAR = 0.15
# The first notes of a song are skin hits, the easiest to learn.
OPENING_DONS = 8


def map_name(slug: str, difficulty: str) -> str:
    return f"{slug}.json" if difficulty == "normal" else f"{slug}.{difficulty}.json"


def stations(ps: list) -> list:
    """A station per phrase (None for rest); squat, reach and turn each at least once when the song has the phrases."""
    seen: dict = {}
    out = []
    for p in ps:
        if p["level"] == "rest":
            out.append(None)
            continue
        key = "loud" if p["level"] in LOUD else p["level"]
        cycle = LOUD_PROGRAM if key == "loud" else PROGRAM[key]
        k = seen.get(key, 0)
        if p["level"] == "peak" and cycle[k % len(cycle)] == "turn":
            k += 1
        out.append(cycle[k % len(cycle)])
        seen[key] = k + 1
    for want in ("squat", "reach", "turn"):
        free = sorted((i for i, s in enumerate(out) if s == "stand"), key=lambda i: -ps[i]["energy"])
        if want not in out and free:
            out[free[0]] = want
    return out


# The drum a hand plays at a station; hand "?" (both hands on one drum) and the side drums take the bar's side, which
# swaps every bar and starts on the other side each phrase.
def drum(station: str, hand: str, bar: int) -> str:
    side = hand if hand in "lr" else "lr"[bar % 2]
    return {"stand": "mid", "squat": f"low_{side}", "reach": f"high_{side}", "turn": f"side_{'lr'[bar % 2]}"}[station]


def candidates(song: dict, p: dict, step: float, beat_s: float) -> list:
    """(time, beat in phrase) on the phrase's grid; half steps only where the song has an onset."""
    beats = [b for b in song["beats"] if p["t"] - 1e-3 <= b < p["end"] - 1e-3]
    out = []
    for k, b in enumerate(beats):
        if k % max(int(step), 1) == 0:
            out.append((b, float(k)))
        half = b + beat_s / 2
        if step < 1 and half < p["end"] - 1e-3 and any(abs(o - half) < ONSET_NEAR * beat_s for o in song["onsets"]):
            out.append((half, k + 0.5))
    return out


def phrase_notes(song: dict, p: dict, station: str, level: dict, beat_s: float) -> list:
    """The notes a phrase asks for; singles carry their bar and station until a hand is chosen."""
    grid = candidates(song, p, level["step"][p["level"]], beat_s)
    loud = p["level"] in LOUD
    roll_at = PHRASE_BEATS - level["roll"] - 1 if p["level"] in LOUD[LOUD.index(level["roll_from"]):] else None
    out = []
    for t, k in grid:
        bar = int(k // 4) // level["swap_bars"] + p["index"]
        if roll_at is not None and k >= roll_at:
            if k == roll_at:
                out.append({"t": t, "kind": "roll", "drum": drum(station, "?", bar), "end": t + (level["roll"] - 0.5) * beat_s})
            continue
        if loud and k % 4 == 0 and (k == 0 or level["big"] == "bar"):
            out.append({"t": t, "kind": "big", "drum": drum(station, "?", bar)})
            continue
        last_in_bar = not [j for _, j in grid if j > k and int(j // 4) == int(k // 4)]
        out.append({"t": t, "kind": "rim" if last_in_bar and int(k // 4) % 2 == 1 else "don", "bar": bar, "station": station})
    return out


def place(state: dict, n: dict, lim: dict) -> bool:
    """Adds n's strokes to state if the body can play them after what state has seen."""
    trial = dict(state)
    for s in flow.strokes([n]):
        s["note"] = id(n)
        if flow.problems(trial, s, lim):
            return False
        flow.advance(trial, s, n)
    state.update(trial)
    return True


def generate(song: dict, difficulty: str = "normal") -> dict:
    level = DIFFICULTY[difficulty]
    lim = flow.LIMITS[difficulty]
    beat_s = 60.0 / song["bpm"]
    ps = rhythm.phrases(song)
    notes = []
    state: dict = {}
    hand = "l"
    for i, (p, station) in enumerate(zip(ps, stations(ps))):
        if station is None:
            continue
        # Hands lead with the other side each phrase, so neither side gets the extra notes.
        hand = "lr"[i % 2]
        for n in phrase_notes(song, p | {"index": i}, station, level, beat_s):
            if n["t"] < FIRST_NOTE_S:
                continue
            if len(notes) < OPENING_DONS and n["kind"] != "don":
                n = {"t": n["t"], "kind": "don", "bar": n.get("bar", 0), "station": n.get("station", station)}
            if "station" in n:
                bar, st = n.pop("bar"), n.pop("station")
                tries = [n | {"hand": h, "drum": drum(st, h, bar)} for h in ("r" if hand == "l" else "l", hand)]
            elif n["kind"] == "big":
                tries = [n] + [{"t": n["t"], "kind": "don", "drum": n["drum"], "hand": h} for h in "rl"]
            else:
                tries = [n]
            for c in tries:
                c = {k: round(v, 3) if isinstance(v, float) else v for k, v in c.items()}
                if place(state, c, lim):
                    notes.append(c)
                    hand = c.get("hand", "r")
                    break
    return {"format": flow.FORMAT, "slug": song["slug"], "difficulty": difficulty, "bpm": song["bpm"], "phrases": ps, "notes": notes}


def write(song: dict, maps: Path, difficulties: list) -> list:
    """Writes one chart per difficulty; returns (path, chart, report) for each, the report with addsong's "flow"
    (share of notes not flagged)."""
    maps.mkdir(parents=True, exist_ok=True)
    out = []
    for d in difficulties:
        m = generate(song, d)
        path = maps / map_name(song["slug"], d)
        path.write_text(rhythm.dumps(m, ("format", "slug", "difficulty", "bpm"), ("phrases", "notes")))
        r = flow.report(m)
        out.append((path, m, r | {"flow": round(100.0 * (1.0 - r["flagged"] / max(len(m["notes"]), 1)), 1)}))
    return out


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("slug")
    p.add_argument("--beats", type=Path)
    p.add_argument("--maps", type=Path, default=ROOT / "apps" / "drums" / "maps")
    p.add_argument("--difficulty", choices=DIFFICULTY, action="append", help="repeatable; default all")
    a = p.parse_args()
    beats = a.beats or ROOT / "songs" / f"{a.slug}.beats.json"
    for path, m, r in write(json.loads(beats.read_text()), a.maps, a.difficulty or list(DIFFICULTY)):
        print(f"{path}: {r['notes']} notes {dict(r['kinds'])}, {r['flagged']} flagged, intensity {r['intensity']}, "
              f"effort {r['effort']}, squat {r['squat_s']} s, reach {r['reach_s']} s, turn {r['turn_s']} s")


if __name__ == "__main__":
    main()
