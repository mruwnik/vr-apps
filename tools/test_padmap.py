import copy
from pathlib import Path

import numpy as np
import pytest

import padflow
import padmap

MAPS = Path(__file__).resolve().parent.parent / "apps" / "pads" / "maps"
# One energy per 16-beat phrase: quiet intro, verses, choruses, a breakdown, an outro.
PHRASE_ENERGY = [0.3, 0.55, 0.9, 0.5, 1.0, 0.03, 0.6, 0.95, 0.85, 0.35]


def song(bpm=120.0, energies=PHRASE_ENERGY):
    bs = 60.0 / bpm
    beats = [round(1.0 + i * bs, 3) for i in range(16 * len(energies))]
    duration = beats[-1] + 2.0
    energy = [[round(0.5 * k, 3), energies[min(max(int((0.5 * k - 1.0) / (16 * bs)), 0), len(energies) - 1)]]
              for k in range(int(duration / 0.5))]
    return {"slug": "synthetic", "bpm": bpm, "duration": duration, "beats": beats, "downbeats": beats[::4], "onsets": beats,
            "energy": energy}


def punches(m):
    return [e for e in m["events"] if e["kind"] == "punch"]


def swings(m):
    return [e for e in m["events"] if e["kind"] == "swing"]


def combos(m):
    out = {}
    for p in punches(m):
        out.setdefault(p["combo"], []).append(p)
    return list(out.values())


@pytest.mark.parametrize("bpm", [70.0, 120.0, 175.0])
@pytest.mark.parametrize("difficulty", list(padmap.DIFFICULTY))
def test_generated_maps_are_valid_and_doable(difficulty, bpm):
    m = padmap.generate(song(bpm), difficulty)
    assert padflow.validate(m) == []
    assert padflow.report(m)["issues"] == []
    assert punches(m) and swings(m)


@pytest.mark.parametrize("difficulty", list(padmap.DIFFICULTY))
def test_punches_and_swings_land_on_beats_and_silence_stays_empty(difficulty):
    s = song()
    m = padmap.generate(s, difficulty)
    beats = np.array(s["beats"])
    halves = np.concatenate([beats, beats[:-1] + np.diff(beats) / 2])
    for e in m["events"]:
        assert np.abs(halves - e["t"]).min() < 1e-3, e
    quiet = [p for p in m["phrases"] if p["energy"] == 0.03][0]
    assert not [e for e in m["events"] if quiet["t"] <= e["t"] < quiet["end"]]


def test_harder_means_longer_combos_faster_punches_and_more_defence():
    m = {d: padmap.generate(song(), d) for d in padmap.DIFFICULTY}
    longest = {d: max(len(c) for c in combos(x)) for d, x in m.items()}
    rate = {d: len(punches(x)) for d, x in m.items()}
    defence = {d: len(swings(x)) for d, x in m.items()}
    for lo, hi in [("easy", "normal"), ("normal", "hard")]:
        assert longest[lo] < longest[hi] and rate[lo] < rate[hi] and defence[lo] < defence[hi], (lo, hi)


def test_every_punch_kind_and_every_swing_is_asked_for():
    m = padmap.generate(song(), "normal")
    assert {p["punch"] for p in punches(m)} == set(padflow.PUNCHES)
    assert {s["swing"] for s in swings(m)} == set(padflow.SWINGS)


def test_density_follows_the_music():
    for d in padmap.DIFFICULTY:
        assert padflow.report(padmap.generate(song(), d))["intensity"] >= 0.5, d


# The checker catches each way a combo can be impossible to throw.
@pytest.mark.parametrize(("edit", "reason"), [
    (lambda ps, ss: ps[0].update(at=[-0.1, -0.05, -0.95]), "reach"),
    (lambda ps, ss: ps[0].update(at=[-0.1, -0.05, -0.1]), "reach"),
    (lambda ps, ss: ps[1].update(punch="lead_hook" if padflow.PUNCHES[ps[0]["punch"]][0] == "l" else "rear_hook",
                                 t=ps[0]["t"] + 0.25), "alternation"),
    (lambda ps, ss: ps[1].update(t=ps[0]["t"] + 0.1), "speed"),
    (lambda ps, ss: ss[0].update(t=next(p["t"] for p in ps if p["t"] > ss[0]["t"])), "clash"),
    (lambda ps, ss: ss[0].update(tele=0.5), "telegraph"),
])
def test_the_checker_flags_what_a_body_cannot_do(edit, reason):
    m = copy.deepcopy(padmap.generate(song(), "normal"))
    edit(punches(m), swings(m))
    m["events"].sort(key=lambda e: e["t"])
    assert reason in padflow.report(m)["reasons"]


def test_committed_maps_are_valid_and_doable():
    files = sorted(MAPS.glob("*.json"))
    assert len(files) >= 3
    for f in files:
        m = padflow.load(f)
        assert padflow.validate(m) == [] and padflow.report(m)["issues"] == [], f.name
