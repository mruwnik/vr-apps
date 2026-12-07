import json

import pytest

import circuit
import workouts


def session(app, start, minutes, kcal, active=None):
    return {"app": app, "start": start, "duration_s": minutes * 60, "active_s": (active or minutes) * 60, "kcal": kcal,
            "avg_met": 4.0, "peak_met": 7.0}


def test_read_skips_broken_lines(tmp_path):
    log = tmp_path / "workouts.jsonl"
    log.write_text(json.dumps(session("siege", "2026-12-01T10:00:00", 5, 40)) + "\n{half a line\n\n")
    assert [s["app"] for s in workouts.read(log)] == ["siege"]
    assert workouts.read(tmp_path / "missing.jsonl") == []


def test_per_day_sums_active_minutes_and_kcal_and_fills_gaps():
    sessions = [session("siege", "2026-12-01T10:00:00", 5, 40, active=4),
                session("woodcut", "2026-12-01T18:30:00", 10, 90),
                session("slash", "2026-12-03T09:00:00", 3, 25),
                {"type": "circuit", "start": "2026-12-01T10:00:00", "active_s": 840, "kcal": 130}]
    days = workouts.per_day(sessions, "2026-12-03", 4)
    assert [d["day"] for d in days] == ["2026-11-30", "2026-12-01", "2026-12-02", "2026-12-03"]
    assert days[1] == {"day": "2026-12-01", "minutes": 14.0, "kcal": 130.0, "sessions": 2}
    assert days[0]["sessions"] == 0 and days[2]["minutes"] == 0


# Same rule as the headset's (workout.gd week): last 7 days of active minutes against 150, streak of days with an
# active minute ending today or yesterday; circuit summaries aside.
def zoned(start, moderate_min, vigorous_min, light_min=0):
    secs = {"light": light_min * 60, "moderate": moderate_min * 60, "vigorous": vigorous_min * 60}
    return {"app": "a", "start": start, "duration_s": sum(secs.values()), "zones": secs,
            "active_s": secs["moderate"] + secs["vigorous"], "kcal": 0}


# The WHO week: Monday 00:00 on, moderate minutes plus vigorous ones twice; light ones and circuit summaries don't
# count, and a session over midnight into Monday counts only its share after it.
@pytest.mark.parametrize("log, minutes", [
    ([zoned("2026-12-07T10:00:00", 10, 0)], 10),
    ([zoned("2026-12-07T10:00:00", 10, 5, light_min=30)], 20),
    ([zoned("2026-12-06T22:00:00", 30, 0)], 0),
    ([zoned("2026-12-06T23:50:00", 20, 0)], 10),
    ([zoned("2026-12-13T23:00:00", 30, 0)], 30),
    ([session("a", "2026-12-08T10:00:00", 12, 0)], 12),
    ([{"type": "circuit", "start": "2026-12-08T09:00:00", "duration_s": 600, "active_s": 600}], 0),
])
def test_week_counts_moderate_equivalent_minutes_from_monday(log, minutes):
    assert workouts.week_minutes(log, "2026-12-10") == pytest.approx(minutes)


def test_the_week_restarts_on_monday():
    log = [zoned("2026-12-13T10:00:00", 40, 0)]
    assert workouts.week_minutes(log, "2026-12-13") == 40
    assert workouts.week_minutes(log, "2026-12-14") == 0


def test_week_progress_and_streak():
    log = [session("a", "2026-11-29T10:00:00", 20, 0), session("a", "2026-12-03T10:00:00", 10, 0),
           session("a", "2026-12-05T10:00:00", 15, 0), session("a", "2026-12-06T09:00:00", 5, 0),
           {"type": "circuit", "start": "2026-12-06T09:00:00", "active_s": 300}]
    assert workouts.week(log, "2026-12-07") == {"minutes": 0.0, "today": 0.0, "goal": 150, "streak": 2, "kcal": 0}
    log.append(session("a", "2026-12-07T08:00:00", 2, 0))
    assert workouts.week(log, "2026-12-07")["streak"] == 3
    assert workouts.week(log, "2026-12-07", goal=120)["goal"] == 120
    log.append(zoned("2026-12-08T08:00:00", 10, 0) | {"kcal": 55})
    assert workouts.week(log, "2026-12-08")["kcal"] == 55


def test_page_shows_the_week_sessions_and_circuits():
    sessions = [session("siege", "2026-12-01T10:00:00", 1.75, 40),
                {"type": "circuit", "name": "Quick ten", "start": "2026-12-01T10:00:00", "duration_s": 581,
                 "kcal": 85, "active_s": 400, "steps_done": 2, "steps": 3, "completed": False}]
    page = workouts.page(sessions, "2026-12-01", circuits=[], running=None, message="started Quick ten")
    assert "<svg" in page and "siege" in page and "1:45" in page
    assert "of 150" in page and "streak" in page
    assert "Quick ten" in page and "9:41" in page and "2/3" in page and "stopped" in page
    assert "started Quick ten" in page
    assert ".gd" not in page and "apps/" not in page


def test_start_buttons_hide_while_a_circuit_runs():
    c = circuit.parse("quick", {"name": "Quick", "description": "Ten minutes.", "steps": [
        {"app": "slash", "minutes": 3, "rest_s": 20}, {"app": "siege", "minutes": 3}]}, {"slash", "siege"})
    idle = workouts.page([], "2026-12-01", circuits=[c], running=None)
    assert 'action="/circuit/start?name=quick"' in idle and "Ten minutes." in idle and "slash 3:00" in idle
    running = {"name": "Quick", "state": "running", "step": 1, "steps": 2, "app": "slash", "phase": "work", "left": 90}
    busy = workouts.page([], "2026-12-01", circuits=[c], running=running)
    assert "/circuit/start" not in busy and 'action="/circuit/skip"' in busy and "step 1/2" in busy


# A hub on a test port reads that instance's log (run.sh gives it its own user://), never the live one.
def test_log_path_follows_the_app_port(monkeypatch):
    monkeypatch.delenv("VR_WORKOUTS", raising=False)
    assert workouts.log_path(8081) == workouts.LIVE_LOG
    assert workouts.log_path(8179) == workouts.ROOT / ".testdata/8179/godot/app_userdata/vive-hello/workouts.jsonl"


# Each day's bar carries its value, so a tall bar reads as a number without hovering.
def test_bars_label_their_values():
    days = workouts.per_day([session("siege", "2026-12-01T10:00:00", 1.75, 40)], "2026-12-01", days=2)
    svg = workouts.bars(days, "kcal", "kcal per day", "kcal")
    assert ">40</text>" in svg and ">0</text>" not in svg


# A circuit run is compared with the last run of the same circuit; the week's kcal sit beside its active minutes.
def test_circuit_runs_compare_with_the_last_run_and_the_week_totals():
    def run(start, kcal, secs):
        return {"type": "circuit", "id": "quick", "name": "Quick ten", "start": start, "duration_s": secs, "kcal": kcal,
                "active_s": 300, "steps_done": 3, "steps": 3, "completed": True}

    sessions = [session("siege", "2026-12-01T09:00:00", 5, 100), run("2026-12-01T10:00:00", 40, 600),
                session("slash", "2026-12-02T09:00:00", 5, 60), run("2026-12-02T10:00:00", 46, 590)]
    page = workouts.page(sessions, "2026-12-02", circuits=[], running=None)
    assert "+6 kcal vs last" in page
    assert "160 kcal" in page


@pytest.mark.parametrize("minutes, shown", [(28.5, "29 min"), (9.67, "10 min")])
def test_circuit_length_rounds_like_the_headset(minutes, shown):
    c = circuit.parse("c", {"name": "C", "steps": [{"app": "slash", "minutes": minutes}]}, {"slash"})
    assert shown in workouts.page([], "2026-12-01", circuits=[c], running=None)


# The page leads with the week against the goal (the shared "week_goal" setting, next to the log).
def test_page_shows_the_week_against_the_goal(tmp_path):
    log = [zoned("2026-12-07T10:00:00", 62, 15)]
    page = workouts.page(log, "2026-12-08", circuits=[], running=None, goal=120)
    assert "92 of 120 min this week" in page and 'style="width:77%"' in page
    (tmp_path / "shared.json").write_text(json.dumps({"week_goal": 120}))
    assert workouts.goal(tmp_path / "workouts.jsonl") == 120
    assert workouts.goal(tmp_path / "nowhere" / "workouts.jsonl") == workouts.GOAL
