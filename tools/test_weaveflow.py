import pytest

import weaveflow as wf

BPM = 120.0


def wmap(events, difficulty="hard"):
    return {"format": wf.FORMAT, "slug": "x", "difficulty": difficulty, "bpm": BPM, "phrases": [], "events": events}


def sentry(t, aims, az=0.0, flight=2.0, **extra):
    """A sentry landing at t that fires one bullet per aim, each arriving `flight` s after it is fired, a beat apart."""
    shots = [{"t": t + 0.5 * k, "at": t + 0.5 * k + flight, "aim": list(a)} for k, a in enumerate(aims)]
    return {"t": t, "kind": "sentry", "az": az, "el": 0.0, "dist": 9.0, "tele": 2.0, "shots": shots} | extra


def flags(events, difficulty="hard"):
    return [r.split(":")[0] for x in wf.report(wmap(events, difficulty))["issues"] for r in x["reasons"]]


def test_a_valid_map_has_no_errors():
    assert wf.validate(wmap([sentry(4.0, [(0, 0)]), {"t": 8.0, "kind": "bar", "y": -0.2},
                             {"t": 9.0, "kind": "wall", "side": "l", "x": 0.1},
                             {"t": 10.0, "kind": "wisp", "az": 10.0, "el": 5.0, "dist": 10.0, "tele": 2.0}])) == []


@pytest.mark.parametrize(
    ("event", "message"),
    [
        ({"t": 1.0, "kind": "tank"}, "kind"),
        ({"t": 1.0, "kind": "wall", "side": "up", "x": 0.0}, "side"),
        ({"t": 1.0, "kind": "bar"}, "needs y"),
        (sentry(4.0, [(0, 0)], az=120.0), "az"),
        (sentry(4.0, [(0, 0)]) | {"shots": [{"t": 3.0, "at": 5.0, "aim": [0, 0]}]}, "before it lands"),
        (sentry(4.0, [(0, 0)]) | {"shots": [{"t": 4.0, "at": 3.9, "aim": [0, 0]}]}, "arrives before"),
        (sentry(4.0, [(2.0, 0)]), "aim"),
    ],
)
def test_validate_names_what_is_wrong(event, message):
    errors = wf.validate(wmap([event]))
    assert any(message in e for e in errors), errors


def test_one_bullet_at_the_head_with_time_to_lean_is_dodgeable():
    assert flags([sentry(4.0, [(0, 0)])]) == []


# Bullets come in a straight line from the enemy, so one from the side crosses the head plane at a slant: aimed
# 0.25 m beside the head it still hits a player who stands still, while one from straight ahead passes.
@pytest.mark.parametrize(("az", "hits"), [(0.0, False), (60.0, True)])
def test_slanted_bullets_reach_further_across_the_head_plane(az, hits):
    shot = wf.bullets(wmap([sentry(4.0, [(-0.25, 0)], az=az)]))[0]
    assert wf.bullet_hits(shot, (0.0, 0.0)) == hits


def test_a_wall_of_bullets_across_the_whole_play_space_is_not_dodgeable():
    aims = [(x / 10, y / 10) for x in range(-5, 6, 2) for y in range(-6, 1, 2)]
    events = [sentry(4.0, [a], az=-40.0 + 4 * i) | {"shots": [{"t": 4.0, "at": 6.0, "aim": list(a)}]} for i, a in enumerate(aims)]
    assert "dodge" in flags(sorted(events, key=lambda e: e["t"]))


# Leaning from one side to the other: walls 0.4 m apart in time ask for more than a human's lean speed when close
# together, and the comfortable limits of the easier levels flag it sooner.
@pytest.mark.parametrize(
    ("gap", "difficulty", "flagged"),
    [(0.15, "hard", True), (0.6, "hard", False), (0.6, "easy", True), (1.5, "easy", False)],
)
def test_lean_speed_limits_side_to_side_dodges(gap, difficulty, flagged):
    events = [{"t": 4.0, "kind": "wall", "side": "l", "x": 0.05}, {"t": 4.0 + gap, "kind": "wall", "side": "r", "x": -0.05}]
    assert ("dodge" in flags(events, difficulty)) == flagged


# A bar's `y` is its underside below the standing eye, and the crown sits HEAD_TOP above the eye.
@pytest.mark.parametrize(("y", "difficulty", "flagged"), [(-0.2, "easy", False), (-0.3, "easy", True), (-0.4, "hard", False), (-0.5, "hard", True)])
def test_a_bar_asks_for_no_deeper_duck_than_the_level_allows(y, difficulty, flagged):
    assert ("dodge" in flags([{"t": 4.0, "kind": "bar", "y": y}], difficulty)) == flagged


def test_bullets_too_fast_or_seen_too_briefly_are_flagged():
    fast = sentry(4.0, [(0, 0)], flight=1.0)
    assert {"speed", "flight"} <= set(flags([fast], "normal"))


def test_enemies_outside_the_front_arc_are_flagged():
    assert "out of view" in flags([sentry(4.0, [(0, 0)], az=70.0)])


# The checker plans like a player who knows the whole level; what makes a dodge readable is that the bullet is
# in the air long enough. A duck under a bar into a bullet aimed low is still possible by leaning instead.
def test_a_duck_and_a_low_bullet_together_leave_a_lean():
    events = [sentry(4.0, [(0.0, -0.35)]), {"t": 6.0, "kind": "bar", "y": -0.2}]
    assert flags(events, "hard") == []
    shot = wf.bullets(wmap(events))[0]
    assert wf.bullet_hits(shot, (0.0, -0.35)) and not wf.bullet_hits(shot, (0.3, -0.35))
