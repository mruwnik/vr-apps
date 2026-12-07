import json
import urllib.parse

import pytest

import circuit

APPS = {"slash", "woodcut", "siege"}


def test_parse_reads_steps_with_defaults():
    c = circuit.parse("quick", {"name": "Quick", "steps": [
        {"app": "slash", "minutes": 3, "settings": {"difficulty": "easy"}, "act": [["game", "start"]], "rest_s": 20},
        {"app": "woodcut", "minutes": 2.5}]}, APPS)
    assert c.id == "quick" and c.name == "Quick"
    assert c.steps[0] == circuit.Step("slash", 3, 20, {"difficulty": "easy"}, [("game", "start")])
    assert c.steps[1] == circuit.Step("woodcut", 2.5, 0, {}, [])
    assert c.minutes() == pytest.approx(3 + 20 / 60 + 2.5)


@pytest.mark.parametrize("bad", [
    {"steps": []},
    {"steps": [{"app": "nope", "minutes": 1}]},
    {"steps": [{"app": "slash", "minutes": 0}]},
    {"steps": [{"app": "slash", "minutes": 1, "rest_s": -5}]},
    {"steps": [{"minutes": 1}]},
])
def test_parse_rejects_bad_circuits(bad):
    with pytest.raises(ValueError):
        circuit.parse("x", bad, APPS)


# Every circuit file parses against the apps that exist (load_all skips a broken one silently, so this is where it fails).
@pytest.mark.parametrize("path", sorted(circuit.CIRCUITS.glob("*.json")), ids=lambda p: p.stem)
def test_every_shipped_circuit_parses(path):
    apps = {p.parent.name for p in (circuit.ROOT / "apps").glob("*/*.tscn") if p.stem == p.parent.name}
    assert circuit.parse(path.stem, json.loads(path.read_text()), apps).steps


class Fake:
    """A clock that sleeping advances, a switcher and an app that record what the runner did."""

    def __init__(self):
        self.t = 0.0
        self.log = []
        self.on_sleep = None

    def clock(self):
        return self.t

    def sleep(self, s):
        self.t += s
        if self.on_sleep:
            self.on_sleep(self)

    def switch(self, app):
        self.t += 5
        self.log.append(("switch", app))

    def app(self, path):
        self.log.append(("app", path))
        if path.startswith("/workout/split"):
            return {"app": "x", "kcal": 10.0, "duration_s": 60.0, "active_s": 40.0}
        return None

    def pushes(self):
        return [p for kind, p in self.log if kind == "app" and p.startswith("/workout/circuit")]


def two_steps():
    return circuit.parse("c", {"steps": [
        {"app": "slash", "minutes": 1, "settings": {"difficulty": "easy"}, "act": [["game", "start"]], "rest_s": 10},
        {"app": "woodcut", "minutes": 0.5, "rest_s": 10}]}, APPS)


def runner(fake, c, records=None):
    return circuit.Runner(c, fake.switch, fake.app, clock=fake.clock, sleep=fake.sleep,
                          record=(records if records is not None else []).append)


def run(fake, c, records=None):
    r = runner(fake, c, records)
    r.run()
    return r


# Each step: switch, set up the app, work for its minutes counted from when the app is ready, rest, next.
# The last step's rest is skipped, and the headset's banner is cleared at the end.
def test_runner_sequences_steps_and_rests():
    fake = Fake()
    r = run(fake, two_steps())
    switches = [e for e in fake.log if e[0] == "switch"]
    assert switches == [("switch", "slash"), ("switch", "woodcut")]
    i = fake.log.index(("switch", "slash"))
    assert fake.log[i + 1:i + 4] == [("app", "/settings"), ("app", "/settings?difficulty=easy"),
                                     ("app", "/act?key=game&v=start")]
    assert fake.t == pytest.approx(5 + 60 + 10 + 5 + 30)
    pushes = fake.pushes()
    assert any("phase=rest" in p and "next=woodcut" in p for p in pushes)
    assert not any("phase=rest" in p and "app=woodcut" in p for p in pushes)
    assert "phase=done" in pushes[-1]
    assert r.status()["state"] == "done"


def test_skip_ends_the_current_step_and_stop_ends_the_circuit():
    fake = Fake()
    holder = {}

    def act(f):
        if f.t == pytest.approx(5 + 3):
            holder["r"].skip()
        if ("switch", "woodcut") in f.log and f.t > 30:
            holder["r"].stop()

    fake.on_sleep = act
    holder["r"] = r = runner(fake, two_steps())
    r.run()
    assert [e for e in fake.log if e[0] == "switch"] == [("switch", "slash"), ("switch", "woodcut")]
    assert fake.t < 60
    assert "phase=done" in fake.pushes()[-1]
    assert r.status()["state"] == "stopped"


# Each step starts its app's game itself; the step's clock starts when play does, after the count-in.
def test_a_step_starts_the_game_and_counts_from_play():
    fake = Fake()
    answer = fake.app
    fake.app = lambda path: answer(path) or ({"count_in": 2.0} if path == "/workout/go" else None)
    run(fake, two_steps())
    i = fake.log.index(("switch", "woodcut"))
    assert fake.log[i + 1] == ("app", "/workout/go")
    assert fake.t == pytest.approx(5 + 2 + 60 + 10 + 5 + 2 + 30)


# A song playing at the step's end plays out, up to OVERRUN more; the break then falls between songs.
@pytest.mark.parametrize("song_s, worked", [(0, 60), (25, 85), (500, 60 + circuit.OVERRUN)])
def test_a_song_playing_at_the_end_of_work_plays_out(song_s, worked):
    fake = Fake()
    answer = fake.app
    fake.app = lambda path: {"song": fake.t < 5 + 60 + song_s} if "phase=work" in path and "app=slash" in path \
        else answer(path)
    run(fake, two_steps())
    rests = [i for i, (kind, p) in enumerate(fake.log) if kind == "app" and "phase=rest" in p]
    assert rests
    assert fake.t - 5 - 10 - 5 - 30 == pytest.approx(worked, abs=1)


# A step's settings hold for the step only: the wearer's own come back before the next app.
def test_step_settings_are_restored_after_the_step():
    fake = Fake()
    answer = fake.app
    fake.app = lambda path: answer(path) or ({"values": {"difficulty": "hard", "song": "x"}} if path == "/settings" else None)
    run(fake, two_steps())
    paths = [p for kind, p in fake.log if kind == "app"]
    split = next(i for i, p in enumerate(paths) if p.startswith("/workout/split"))
    assert paths.index("/settings") < paths.index("/settings?difficulty=easy")
    assert paths.index("/settings?difficulty=hard") > split
    assert fake.log.index(("app", "/settings?difficulty=hard")) < fake.log.index(("switch", "woodcut"))


# Skipping work goes straight to the next app: whoever skips wants to move on, not stand through a break.
def test_skipping_work_skips_its_break():
    fake = Fake()
    holder = {}
    fake.on_sleep = lambda f: f.t == pytest.approx(5 + 3) and holder["r"].skip()
    holder["r"] = runner(fake, two_steps())
    holder["r"].run()
    assert not any("phase=rest" in p and "app=slash" in p for p in fake.pushes())
    assert fake.t == pytest.approx(5 + 3 + 5 + 30)


def test_status_says_where_the_circuit_is():
    fake = Fake()
    seen = []
    holder = {}
    fake.on_sleep = lambda f: seen.append(holder["r"].status())
    holder["r"] = runner(fake, two_steps())
    holder["r"].run()
    first = seen[0]
    assert first["state"] == "running" and first["step"] == 1 and first["steps"] == 2
    assert first["app"] == "slash" and first["next"] == "woodcut" and first["phase"] == "work"
    assert 0 < first["left"] <= 60
    assert json.dumps(first)


# Each step's session is closed and logged by its app before the switch, rest included, however short; the circuit
# then logs one summary with the totals and shows it in the headset.
def test_circuit_summary_totals_its_steps():
    fake, records = Fake(), []
    run(fake, two_steps(), records)
    splits = [p for kind, p in fake.log if kind == "app" and p.startswith("/workout/split")]
    assert len(splits) == 2
    assert fake.log.index(("app", splits[0])) < fake.log.index(("switch", "woodcut"))
    assert len(records) == 1
    s = records[0]
    assert s["type"] == "circuit" and s["id"] == "c" and s["completed"] is True
    assert s["kcal"] == 20.0 and s["active_s"] == 80.0 and s["steps_done"] == 2 and s["steps"] == 2
    assert s["duration_s"] == pytest.approx(5 + 60 + 10 + 5 + 30)
    assert "kcal=20" in fake.pushes()[-1]
    per = json.loads(urllib.parse.parse_qs(urllib.parse.urlsplit(fake.pushes()[-1]).query)["per"][0])
    assert per == [{"app": "x", "duration_s": 60.0, "kcal": 10.0}] * 2
    assert any("app=woodcut" in p and "kcal_done=10.0" in p and "s_done=60.0" in p for p in fake.pushes())


@pytest.mark.parametrize("argv, port, scale, godot", [
    (["quick"], 8081, 1.0, []),
    (["quick", "--port", "8179", "--scale", "0.1", "--", "--xr-mode", "off"], 8179, 0.1, ["--xr-mode", "off"]),
])
def test_cli_arguments(argv, port, scale, godot):
    a = circuit.parse_args(argv)
    assert (a.circuit, a.port, a.scale, a.godot) == ("quick", port, scale, godot)


def test_scaled_circuits_shrink_work_and_rest():
    c = circuit.scaled(two_steps(), 0.1)
    assert [(s.minutes, s.rest_s) for s in c.steps] == [(pytest.approx(0.1), pytest.approx(1.0)), (pytest.approx(0.05), pytest.approx(1.0))]
