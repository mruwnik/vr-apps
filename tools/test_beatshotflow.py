import pytest

import beatshotflow

BPM = 120.0


def tgt(t, az, hand, el=5.0, dist=9.0, tele=2.0, kind="drone", move="in", **extra):
    return {"t": t, "kind": kind, "hand": hand, "az": az, "el": el, "dist": dist, "tele": tele, "move": move} | extra


def bshot(events, difficulty="normal"):
    return {"format": beatshotflow.FORMAT, "slug": "x", "difficulty": difficulty, "bpm": BPM, "phrases": [], "events": events}


def reasons(events, difficulty="normal"):
    report = beatshotflow.report(bshot(events, difficulty))
    return sorted({r.split(":")[0] for issue in report["issues"] for r in issue["reasons"]})


GOOD = {
    "alternating pairs on the beat": [tgt(2.0, -20, "l"), tgt(2.5, 20, "r"), tgt(3.0, -30, "l"), tgt(3.5, 30, "r")],
    "a double on either side": [tgt(2.0, -30, "l"), tgt(2.0, 30, "r")],
    "slow sweep with one hand": [tgt(2.0, 0, "r"), tgt(2.5, 10, "r"), tgt(3.0, 20, "r"), tgt(3.5, 30, "r")],
    "heavy gets the next beat to itself": [tgt(2.0, 20, "r", kind="heavy"), tgt(3.0, 25, "r")],
    "every move near the middle": [tgt(2.0 + i, (-15, 15)[i % 2], "lr"[i % 2], move=mv) for i, mv in enumerate(
        ("in", "rise", "drop", "step-l", "step-r", "strafe-l", "strafe-r", "advance"))],
    "gunner shooting back": [tgt(2.0, 20, "r", kind="gunner", el=-2.5, move="step-l", shots=2)],
}

BAD = {
    "jump across the arc on a short gap": ([tgt(2.0, -15, "r"), tgt(2.4, 55, "r")], "sweep"),
    "same hand twice too fast": ([tgt(2.0, 20, "r"), tgt(2.1, 22, "r")], "rushed"),
    "left hand far right": ([tgt(2.0, 45, "l")], "crossed"),
    "outside the front arc": ([tgt(2.0, 70, "r")], "out of view"),
    "strafes out of the arc": ([tgt(2.0, 45, "r", move="strafe-r", dist=6.0)], "out of view"),
    "steps out from beyond the arc": ([tgt(2.0, 50, "r", move="step-r", dist=5.0)], "out of view"),
    "the rail carries the player past it": ([tgt(2.0, 40, "r", dist=4.5)], "out of view"),
    "advances onto the player": ([tgt(2.0, 0, "r", move="advance", dist=4.0, kind="gunner", shots=3)], "too close"),
    "appears too late to read": ([tgt(2.0, 20, "r", tele=1.0)], "telegraph"),
    "two targets on one spot": ([tgt(2.0, 20, "r"), tgt(2.0, 22, "l")], "stack"),
    "heavy with no room for its second shot": ([tgt(2.0, 20, "r", kind="heavy"), tgt(2.5, 25, "r")], "rushed"),
    "one hand all phrase": ([tgt(2.0 + 0.5 * i, 20 + (i % 2) * 5, "r") for i in range(8)], "one-hand run"),
}


@pytest.mark.parametrize("events", GOOD.values(), ids=GOOD.keys())
def test_playable_layouts_pass(events):
    assert reasons(events) == []


@pytest.mark.parametrize(("events", "reason"), BAD.values(), ids=BAD.keys())
def test_unplayable_layouts_are_flagged_with_their_reason(events, reason):
    assert reason in reasons(events)


def test_easy_is_stricter_than_hard():
    events = [tgt(2.0, -15, "r"), tgt(2.5, 40, "r")]
    assert reasons(events, "hard") == []
    assert "sweep" in reasons(events, "easy")


def test_intensity_follows_phrase_energy():
    phrases = [{"t": 0.0, "end": 8.0, "face": 0, "energy": 0.2}, {"t": 8.0, "end": 16.0, "face": 0, "energy": 0.9}]
    quiet = [tgt(2.0 + 2 * i, (-20, 20)[i % 2], "lr"[i % 2]) for i in range(3)]
    loud = [tgt(8.0 + 0.5 * i, (-20, 20)[i % 2], "lr"[i % 2]) for i in range(16)]
    assert beatshotflow.report(bshot(quiet + loud) | {"phrases": phrases})["intensity"] > 0.9
    assert beatshotflow.report(bshot(loud[:3] + [e | {"t": e["t"] - 6.0} for e in loud[3:12]]) | {"phrases": phrases})["intensity"] < 0.0


@pytest.mark.parametrize(
    ("change", "error"),
    [
        (lambda m: m | {"format": "beatshot/2"}, "format"),
        (lambda m: m | {"difficulty": "brutal"}, "difficulty"),
        (lambda m: m | {"bpm": 0}, "bpm"),
        (lambda m: m | {"events": m["events"][::-1]}, "order"),
        (lambda m: m | {"events": [m["events"][0] | {"kind": "ghost"}]}, "kind"),
        (lambda m: m | {"events": [m["events"][0] | {"hand": "both"}]}, "hand"),
        (lambda m: m | {"events": [m["events"][0] | {"az": 120}]}, "az"),
        (lambda m: m | {"events": [m["events"][0] | {"dist": 1.0}]}, "dist"),
        (lambda m: m | {"events": [m["events"][0] | {"move": "teleport"}]}, "move"),
        (lambda m: m | {"events": [{k: v for k, v in m["events"][0].items() if k != "tele"}]}, "tele"),
        (lambda m: m | {"events": [m["events"][0] | {"kind": "gunner", "shots": -1}]}, "shots"),
        (lambda m: m | {"events": [{"t": 1.0, "kind": "wall", "side": "up"}]}, "side"),
    ],
    ids=["format", "difficulty", "bpm", "order", "kind", "hand", "az", "dist", "move", "tele", "shots", "side"],
)
def test_validator_names_what_is_wrong(change, error):
    good = bshot([tgt(2.0, -20, "l"), tgt(2.5, 20, "r")])
    assert beatshotflow.validate(good) == []
    errors = beatshotflow.validate(change(good))
    assert errors and error in " ".join(errors)
