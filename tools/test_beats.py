import numpy as np
import pytest
import soundfile as sf

import beats

SR = 22050
BPM = 120.0
FIRST_CLICK = 0.1


@pytest.fixture(scope="module")
def click_track(tmp_path_factory):
    path = tmp_path_factory.mktemp("clicks") / "clicks.wav"
    y = np.zeros(SR * 30)
    burst = np.hanning(220) * np.sin(2 * np.pi * 1000 * np.arange(220) / SR)
    for t in np.arange(FIRST_CLICK, 29.5, 60.0 / BPM):
        i = int(t * SR)
        y[i:i + 220] += burst
    sf.write(path, y, SR)
    return beats.analyse(path, "clicks", "clicks", "clicks.ogg")


def test_bpm_within_one_percent(click_track):
    assert click_track["bpm"] == pytest.approx(BPM, rel=0.01)


def test_beats_land_on_the_clicks(click_track):
    grid = FIRST_CLICK + np.arange(60) * 60.0 / BPM
    err = [np.abs(grid - t).min() for t in click_track["beats"]]
    assert len(err) > 50
    assert max(err) < 0.02


def test_downbeats_are_every_fourth_beat(click_track):
    spacing = np.diff(click_track["downbeats"])
    assert spacing == pytest.approx(4 * 60.0 / BPM, abs=0.03)


def test_energy_steps_half_a_second(click_track):
    assert click_track["energy"][1][0] == 0.5
    assert all(0.0 <= v <= 1.0 for _, v in click_track["energy"])
