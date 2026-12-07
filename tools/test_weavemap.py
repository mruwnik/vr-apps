import json
from pathlib import Path

import numpy as np
import pytest

import weaveflow
import weavemap

MAPS = Path(__file__).resolve().parent.parent / "apps" / "weave" / "maps"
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


@pytest.fixture(scope="module", params=list(weavemap.DIFFICULTY))
def generated(request):
    return weavemap.generate(song(), request.param)


def test_generated_maps_are_valid_and_every_threat_is_dodgeable(generated):
    assert weaveflow.validate(generated) == []
    assert weaveflow.report(generated)["issues"] == []


@pytest.mark.parametrize("bpm", [70.0, 175.0])
def test_slow_and_fast_songs_are_dodgeable_too(bpm):
    for d in weavemap.DIFFICULTY:
        m = weavemap.generate(song(bpm), d)
        assert weaveflow.validate(m) == [] and weaveflow.report(m)["issues"] == [], d


def test_density_follows_the_music(generated):
    assert weaveflow.report(generated)["intensity"] >= 0.6
    quiet = [p for p in generated["phrases"] if p["energy"] == 0.03][0]
    assert not [e for e in generated["events"] if quiet["t"] <= e["t"] < quiet["end"]], "silence stays empty"


# Enemies fire on the beat and their bullets arrive on a later beat, so the dodge is part of the rhythm too.
def test_bullets_are_fired_and_arrive_on_beats(generated):
    beats = np.array(song()["beats"])
    for b in weaveflow.bullets(generated):
        assert np.abs(beats - b["t"]).min() < 1e-3 and np.abs(beats - b["at"]).min() < 1e-3


# The level makes you move: there is no spot among the head positions the level uses where you could stand still all
# song and be hit only once, and it asks for leans both ways and for ducks.
def test_no_spot_is_safe_to_camp_and_every_kind_of_dodge_is_asked_for(generated):
    poses = np.array(list(weavemap.POSES[generated["difficulty"]].values()))
    spots = weaveflow.grid(weaveflow.LIMITS[generated["difficulty"]])
    spots = spots[(np.abs(spots[:, 0]) <= np.abs(poses[:, 0]).max()) & (spots[:, 1] >= poses[:, 1].min())]
    shots = weaveflow.bullets(generated)
    obstacles = [e for e in generated["events"] if e["kind"] in weaveflow.OBSTACLES]
    hits = sum(weaveflow.line_dist(b, spots) < weaveflow.HEAD_R + weaveflow.BULLET_R for b in shots)
    hits = hits + sum(weaveflow.obstacle_hits(e, spots) for e in obstacles)
    assert hits.min() >= 2, spots[hits.argmin()]
    assert {"bar", "wall"} <= {e["kind"] for e in obstacles}
    assert {"l", "r"} <= {e["side"] for e in obstacles if e["kind"] == "wall"}


def test_every_shooter_fires_and_there_is_something_to_shoot_on_quiet_beats_too(generated):
    enemies = [e for e in generated["events"] if e["kind"] in weaveflow.ENEMIES]
    assert all(e["shots"] for e in enemies if e["kind"] in weaveflow.SHOOTERS)
    assert any(e["kind"] == "wisp" for e in enemies)


def test_harder_levels_have_more_to_dodge_and_shoot():
    reports = [weaveflow.report(weavemap.generate(song(), d)) for d in ("easy", "normal", "hard")]
    for key in ("bullets", "enemies"):
        counts = [r[key] for r in reports]
        assert counts == sorted(counts) and counts[0] < counts[2], key


def test_write_names_files_like_the_other_rhythm_games(tmp_path):
    written = weavemap.write(song(), tmp_path, list(weavemap.DIFFICULTY))
    assert sorted(p.name for p, _, _ in written) == ["synthetic.easy.json", "synthetic.hard.json", "synthetic.json"]
    assert all(json.loads(p.read_text()) == m for p, m, _ in written)


@pytest.mark.parametrize("path", sorted(MAPS.glob("*.json")), ids=lambda p: p.name)
def test_committed_maps_are_valid_and_dodgeable(path):
    m = json.loads(path.read_text())
    assert weaveflow.validate(m) == []
    assert weaveflow.report(m)["issues"] == []
