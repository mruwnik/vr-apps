import json

import numpy as np
import pytest
import soundfile as sf

import addsong
import beatshotflow
import drumsflow
import padflow
import slashflow
import slashmap
import weaveflow

SR = 22050
BPM = 120.0
FIRST_CLICK = 0.25


def write_clicks(path, bpm=BPM, seconds=40):
    y = np.zeros(SR * seconds)
    burst = np.hanning(220) * np.sin(2 * np.pi * 1000 * np.arange(220) / SR)
    for t in np.arange(FIRST_CLICK, seconds - 0.5, 60.0 / bpm):
        i = int(t * SR)
        y[i:i + 220] += burst
    sf.write(path, y, SR)
    return path


@pytest.fixture(scope="module")
def added(tmp_path_factory):
    root = tmp_path_factory.mktemp("repo")
    src = write_clicks(root / "My Click Track.wav")
    return root, addsong.add(src, songs=root / "songs", maps={"slash": root / "maps", "beatshot": root / "bmaps", "weave": root / "wmaps", "pads": root / "pmaps", "drums": root / "dmaps"})


def test_bpm_lands_within_one(added):
    _, result = added
    assert result["bpm"] == pytest.approx(BPM, abs=1.0)


def test_audio_and_beats_land_in_songs_under_a_slug(added):
    root, result = added
    assert result["slug"] == "my-click-track"
    assert (root / "songs" / "my-click-track.ogg").stat().st_size > 0
    assert json.loads((root / "songs" / "my-click-track.beats.json").read_text())["slug"] == "my-click-track"


def test_every_difficulty_is_registered_as_a_map_that_flows(added):
    root, result = added
    names = sorted(p.name for p in (root / "maps").iterdir())
    assert names == ["my-click-track.easy.json", "my-click-track.hard.json", "my-click-track.json"]
    for name in names:
        m = json.loads((root / "maps" / name).read_text())
        assert m["notes"]
        assert slashflow.report(m)["issues"] == []
    assert {(r["game"], r["difficulty"]) for r in result["maps"]} == {(g, d) for g in ("slash", "beatshot", "weave", "pads", "drums") for d in slashmap.DIFFICULTY}


@pytest.mark.parametrize(("folder", "flow"), [("bmaps", beatshotflow), ("wmaps", weaveflow), ("pmaps", padflow), ("dmaps", drumsflow)], ids=["beatshot", "weave", "pads", "drums"])
def test_the_event_games_get_a_valid_map_per_difficulty_that_flows(added, folder, flow):
    root, _ = added
    names = sorted(p.name for p in (root / folder).iterdir())
    assert names == ["my-click-track.easy.json", "my-click-track.hard.json", "my-click-track.json"]
    for name in names:
        m = json.loads((root / folder / name).read_text())
        assert (m.get("events") or m.get("notes")) and flow.validate(m) == []
        assert flow.report(m)["issues"] == []


def test_bpm_and_offset_overrides_replace_the_beat_grid(tmp_path):
    src = write_clicks(tmp_path / "c.wav")
    result = addsong.add(src, songs=tmp_path / "songs", maps={"slash": tmp_path / "maps"}, bpm=60.0, offset=0.5, difficulties=["normal"])
    beats = json.loads((tmp_path / "songs" / "c.beats.json").read_text())
    assert result["bpm"] == 60.0
    assert beats["beats"][:3] == [0.5, 1.5, 2.5]
    assert beats["downbeats"][:2] == [0.5, 4.5]


@pytest.mark.parametrize(
    ("make", "message"),
    [
        (lambda p: p.write_text("not audio"), "could not read"),
        (lambda p: sf.write(p, np.zeros(SR * 10), SR), "no beat"),
    ],
    ids=["unreadable", "silence"],
)
def test_bad_input_fails_with_a_clear_message(tmp_path, make, message):
    src = tmp_path / "bad.wav"
    make(src)
    with pytest.raises(addsong.AddSongError, match=message):
        addsong.add(src, songs=tmp_path / "songs", maps={"slash": tmp_path / "maps"})


def test_missing_ffmpeg_is_named(tmp_path, monkeypatch):
    monkeypatch.setattr(addsong.shutil, "which", lambda _: None)
    with pytest.raises(addsong.AddSongError, match="ffmpeg"):
        addsong.add(write_clicks(tmp_path / "c.wav", seconds=5), songs=tmp_path / "songs", maps={"slash": tmp_path / "maps"})
