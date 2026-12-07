import pytest

import slashflow

UP, DOWN, LEFT, RIGHT, UP_LEFT, UP_RIGHT, DOWN_LEFT, DOWN_RIGHT = range(8)
DOT = -1


def n(t, col, row, hand, d):
    return {"t": t, "col": col, "row": row, "hand": hand, "dir": d}


def flagged_reasons(notes, strict="normal", bpm=120.0):
    report = slashflow.report({"bpm": bpm, "notes": notes}, strict)
    return [r.split(":")[0] for issue in report["issues"] for r in issue["reasons"]]


GOOD = {
    "down up on the beat": [n(0.0, 2, 1, "r", DOWN), n(0.5, 2, 1, "r", UP), n(1.0, 2, 1, "r", DOWN), n(1.5, 2, 1, "r", UP)],
    "down up on half beats": [n(0.0, 2, 1, "r", DOWN), n(0.25, 2, 1, "r", UP), n(0.5, 2, 1, "r", DOWN)],
    "diagonal pendulum": [n(0.0, 3, 2, "r", DOWN_LEFT), n(0.5, 2, 1, "r", UP_RIGHT), n(1.0, 3, 2, "r", DOWN_LEFT)],
    "side to side": [n(0.0, 3, 1, "r", LEFT), n(0.5, 2, 1, "r", RIGHT), n(1.0, 3, 1, "r", LEFT)],
    "same way again after a rest": [n(0.0, 2, 1, "r", DOWN), n(2.0, 2, 1, "r", DOWN)],
    "alternating hands": [n(0.0, 1, 1, "l", DOWN), n(0.25, 2, 1, "r", DOWN), n(0.5, 1, 1, "l", UP), n(0.75, 2, 1, "r", UP)],
    "double on its own sides": [n(0.0, 0, 1, "l", DOWN), n(0.0, 3, 1, "r", DOWN), n(0.5, 0, 1, "l", UP), n(0.5, 3, 1, "r", UP)],
    "vertical stack in one swing": [n(0.0, 2, 1, "r", UP), n(0.0, 2, 2, "r", UP)],
    "dot takes the flow": [n(0.0, 2, 1, "r", DOWN), n(0.5, 2, 1, "r", DOT), n(1.0, 2, 1, "r", DOWN)],
    "reach one column across": [n(0.0, 1, 1, "r", DOWN), n(0.5, 1, 1, "r", UP)],
}

BAD = {
    "down down on the beat": ([n(0.0, 2, 1, "r", DOWN), n(0.5, 2, 1, "r", DOWN)], "wind-up"),
    "left left on the beat": ([n(0.0, 3, 1, "r", LEFT), n(0.5, 3, 1, "r", LEFT)], "wind-up"),
    "down down on half beats": ([n(0.0, 2, 1, "r", DOWN), n(0.25, 2, 1, "r", DOWN)], "wind-up"),
    "jump across the grid on a half beat": ([n(0.0, 3, 2, "r", DOWN_RIGHT), n(0.25, 1, 0, "r", DOWN_LEFT)], "jump"),
    "right hand on the far left": ([n(0.0, 0, 1, "r", DOWN)], "crossover"),
    "hands crossed": ([n(0.0, 2, 1, "l", DOWN), n(0.0, 1, 1, "r", DOWN)], "hands cross"),
    "backhand from across the body": ([n(0.0, 1, 1, "r", RIGHT)], "backhand"),
    "left backhand from across the body": ([n(0.0, 2, 1, "l", LEFT)], "backhand"),
    "stack across the swing": ([n(0.0, 2, 1, "r", DOWN), n(0.0, 3, 1, "r", DOWN)], "stack"),
    "stack in two directions": ([n(0.0, 2, 1, "r", DOWN), n(0.0, 2, 2, "r", UP)], "stack"),
}


@pytest.mark.parametrize("notes", GOOD.values(), ids=GOOD.keys())
def test_natural_sequences_are_not_flagged_even_when_strict(notes):
    assert flagged_reasons(notes, "strict") == []


@pytest.mark.parametrize(("notes", "reason"), BAD.values(), ids=BAD.keys())
def test_awkward_sequences_are_flagged_with_their_reason(notes, reason):
    assert reason in flagged_reasons(notes)


def test_strictness_orders_the_flags():
    sideways = [n(0.0, 2, 1, "r", DOWN), n(0.5, 3, 1, "r", LEFT), n(0.75, 2, 2, "r", DOWN)]
    counts = [len(flagged_reasons(sideways, s)) for s in ("loose", "normal", "strict")]
    assert counts == sorted(counts) and counts[0] < counts[-1]


def test_cost_grows_as_the_gap_shrinks():
    costs = [slashflow.transition(n(0.0, 2, 1, "r", DOWN), n(dt, 2, 1, "r", DOWN), None)[0] for dt in (1.0, 0.5, 0.3)]
    assert costs == sorted(costs) and costs[0] < costs[-1]
