import pytest

import drumsflow
import drumsmap
from test_weavemap import song

DIFFICULTIES = list(drumsflow.LIMITS)


def chart(notes, difficulty="normal"):
    return {"format": drumsflow.FORMAT, "slug": "t", "difficulty": difficulty, "bpm": 120.0, "phrases": [], "notes": notes}


def don(t, drum="mid", hand="r", kind="don"):
    return {"t": t, "kind": kind, "drum": drum, "hand": hand}


def test_a_playable_chart_has_no_issues():
    m = chart([don(4.0, hand="r"), don(4.25, hand="l"), don(5.0, "low_r", "r"), {"t": 6.0, "kind": "big", "drum": "mid"},
               {"t": 7.0, "kind": "roll", "drum": "mid", "end": 8.0}, don(9.0, "side_l", "l", "rim")])
    assert drumsflow.validate(m) == []
    assert drumsflow.report(m)["issues"] == []


@pytest.mark.parametrize(("notes", "why"), [
    ([don(4.0, hand="r"), don(4.1, hand="r")], "alternate"),
    ([don(4.0 + 0.1 * i, hand="lr"[i % 2]) for i in range(4)], "rate"),
    ([don(4.0, "side_l", "l"), don(4.25, "side_r", "l")], "travel"),
    ([don(4.0, "low_l", "l"), don(4.3, "high_r", "r")], "body"),
    ([{"t": 4.0, "kind": "roll", "drum": "mid", "end": 5.0}, don(4.5)], "roll"),
], ids=["same hand", "too fast", "far for one hand", "squat to reach", "note inside a roll"])
def test_the_checker_flags_what_a_body_cannot_play(notes, why):
    issues = drumsflow.report(chart(notes, "hard"))["issues"]
    assert why in {i["why"] for i in issues}, issues


@pytest.mark.parametrize(("note", "why"), [
    ({"t": 4.0, "kind": "bonk", "drum": "mid"}, "kind"),
    ({"t": 4.0, "kind": "don", "drum": "gong", "hand": "r"}, "drum"),
    ({"t": 4.0, "kind": "don", "drum": "mid"}, "hand"),
    ({"t": 4.0, "kind": "roll", "drum": "mid", "end": 3.0}, "end"),
])
def test_validate_names_what_is_wrong(note, why):
    assert any(why in e for e in drumsflow.validate(chart([note]))), drumsflow.validate(chart([note]))


@pytest.fixture(scope="module", params=DIFFICULTIES)
def generated(request):
    return drumsmap.generate(song(), request.param)


def test_generated_charts_are_valid_and_playable(generated):
    assert drumsflow.validate(generated) == []
    assert drumsflow.report(generated)["issues"] == []


@pytest.mark.parametrize("bpm", [70.0, 175.0])
def test_slow_and_fast_songs_are_playable_too(bpm):
    for d in DIFFICULTIES:
        m = drumsmap.generate(song(bpm), d)
        assert drumsflow.validate(m) == [] and drumsflow.report(m)["issues"] == [], d


# A fitness chart: loud music asks for squats and reaches, quiet music stands at the chest drum, silence is empty.
def test_the_workout_follows_the_music(generated):
    r = drumsflow.report(generated)
    assert r["squat_s"] > 0 and r["reach_s"] > 0 and r["turn_s"] > 0, r
    assert r["intensity"] >= 0.6 and r["effort"] >= 0.6, r
    quiet = [p for p in generated["phrases"] if p["energy"] == 0.03][0]
    assert not [n for n in generated["notes"] if quiet["t"] <= n["t"] < quiet["end"]], "silence stays empty"
    loudest = max(generated["phrases"], key=lambda p: p["energy"])
    poses = {drumsflow.LAYOUT["drums"][n["drum"]]["pose"] for n in generated["notes"] if loudest["t"] <= n["t"] < loudest["end"]}
    assert poses & {"squat", "reach"}, poses


def test_harder_charts_have_more_notes_and_every_kind():
    charts = {d: drumsmap.generate(song(), d) for d in DIFFICULTIES}
    counts = [len(charts[d]["notes"]) for d in DIFFICULTIES]
    assert counts == sorted(counts) and len(set(counts)) == 3, counts
    for d in ("normal", "hard"):
        assert {n["kind"] for n in charts[d]["notes"]} == set(drumsflow.KINDS), d


# A daily workout shouldn't train one side more: left and right drums (and hands) get about the same number of notes.
def test_left_and_right_get_the_same_work(generated):
    assert abs(drumsflow.report(generated)["left_share"] - 0.5) <= 0.075, drumsflow.report(generated)["left_share"]


# A song opens with plain skin hits, the easiest cue to learn.
def test_a_chart_opens_with_skin_hits(generated):
    assert [n["kind"] for n in generated["notes"][:drumsmap.OPENING_DONS]] == ["don"] * drumsmap.OPENING_DONS
