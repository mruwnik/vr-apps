import numpy as np
import pytest

import groove


@pytest.mark.parametrize("slug", groove.TRACKS)
def test_beats_are_the_exact_grid_the_audio_was_built_on(slug):
    audio, song = groove.render(groove.TRACKS[slug], slug)
    beat = 60.0 / song["bpm"]
    assert np.allclose(np.diff(song["beats"]), beat, atol=1e-3)
    assert song["downbeats"] == song["beats"][::4]
    assert song["beats"][-1] < song["duration"] == pytest.approx(len(audio) / groove.SR, abs=1e-3)
    assert np.abs(audio).max() < 1.0


def test_tracks_span_warm_up_to_intense_with_readable_titles():
    bpms = sorted(t["bpm"] for t in groove.TRACKS.values())
    assert bpms[0] <= 100 and bpms[-1] >= 140
    titles = [t["title"] for t in groove.TRACKS.values()]
    assert len(set(titles)) == len(titles)
    assert all(t != slug for slug, t in zip(groove.TRACKS, titles))
