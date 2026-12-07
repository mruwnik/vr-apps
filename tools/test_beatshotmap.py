import json
from pathlib import Path

import pytest

import beatshotflow
import beatshotmap

MAPS = Path(__file__).resolve().parent.parent / "apps" / "beatshot" / "maps"
BPM = 120.0
# One energy per 16-beat phrase: quiet intro, verses, choruses, a breakdown, an outro.
PHRASE_ENERGY = [0.3, 0.55, 0.9, 0.5, 1.0, 0.03, 0.6, 0.95, 0.85, 0.35]


def song(bpm=BPM, energies=PHRASE_ENERGY):
    bs = 60.0 / bpm
    beats = [round(1.0 + i * bs, 3) for i in range(16 * len(energies))]
    duration = beats[-1] + 2.0
    energy = [[round(0.5 * k, 3), energies[min(max(int((0.5 * k - 1.0) / (16 * bs)), 0), len(energies) - 1)]]
              for k in range(int(duration / 0.5))]
    onsets = sorted(beats + [round(b + bs / 2, 3) for b in beats])
    return {"slug": "synthetic", "bpm": bpm, "duration": duration, "beats": beats, "downbeats": beats[::4], "onsets": onsets,
            "energy": energy}


@pytest.fixture(scope="module", params=list(beatshotmap.DIFFICULTY))
def generated(request):
    return beatshotmap.generate(song(), request.param)


def test_generated_maps_are_valid_and_flow(generated):
    assert beatshotflow.validate(generated) == []
    assert beatshotflow.report(generated)["issues"] == []


def test_density_follows_the_music(generated):
    r = beatshotflow.report(generated)
    assert r["intensity"] >= 0.7
    dense = {p["energy"]: sum(p["t"] <= e["t"] < p["end"] for e in generated["events"] if e["kind"] in beatshotflow.TARGETS)
             for p in generated["phrases"]}
    assert dense[0.03] == 0, "silence stays empty"
    assert dense[1.0] > dense[0.3]


def test_hands_alternate(generated):
    assert beatshotflow.report(generated)["alternation"] >= 0.5


@pytest.mark.parametrize("difficulty", list(beatshotmap.DIFFICULTY))
def test_everything_stays_in_front_and_most_targets_move(difficulty):
    r = beatshotflow.report(beatshotmap.generate(song(), difficulty))
    assert -60 <= r["arc"][0] and r["arc"][1] <= 60
    moving = sum(n for mv, n in r["moves"].items() if mv.split("-")[0] in ("step", "strafe", "advance"))
    assert moving / r["targets"] >= 0.5


def test_harder_levels_have_more_to_shoot():
    counts = [beatshotflow.report(beatshotmap.generate(song(), d))["targets"] for d in ("easy", "normal", "hard")]
    assert counts == sorted(counts) and counts[0] < counts[2]


@pytest.mark.parametrize("bpm", [70.0, 175.0])
def test_slow_and_fast_songs_still_flow(bpm):
    for d in beatshotmap.DIFFICULTY:
        m = beatshotmap.generate(song(bpm), d)
        assert beatshotflow.report(m)["issues"] == [], d


def test_write_names_files_like_slash(tmp_path):
    written = beatshotmap.write(song(), tmp_path, list(beatshotmap.DIFFICULTY))
    assert sorted(p.name for p, _, _ in written) == ["synthetic.easy.json", "synthetic.hard.json", "synthetic.json"]
    assert all(json.loads(p.read_text()) == m for p, m, _ in written)


@pytest.mark.parametrize("path", sorted(MAPS.glob("*.json")), ids=lambda p: p.name)
def test_committed_maps_are_valid_and_flow(path):
    m = json.loads(path.read_text())
    assert beatshotflow.validate(m) == []
    assert beatshotflow.report(m)["issues"] == []
