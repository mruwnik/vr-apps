"""Workout circuits: apps/common/circuits/<id>.json, run by the hub (hub.py /circuit/...).

Format: {"name", "description", "steps": [{"app", "minutes", "rest_s": 0, "settings": {key: value}, "act": [[key, value]]}]}
A step switches to its app, applies its settings (/settings; the wearer's own are put back after the step) and presses its actions (/act),
starts the app's game (/workout/go: a count-in, then play), works for its minutes counted from play (a song playing at
the end plays out, up to OVERRUN), then rests rest_s in the same app (none after the last step, none after a skip). The
runner pushes its state to the app every second (/workout/circuit, workout.gd shows "next: …" and the rest countdown).
"""
import argparse
import dataclasses
import datetime
import json
import sys
import threading
import time
import urllib.parse
import urllib.request
from dataclasses import dataclass, field
from pathlib import Path

import switch
import workouts

ROOT = Path(__file__).resolve().parent.parent
CIRCUITS = ROOT / "apps" / "common" / "circuits"
TICK = 1.0
# A song still playing when work time is up plays out for up to this long (the app says so in its reply to the push).
OVERRUN = 60.0


@dataclass
class Step:
    app: str
    minutes: float
    rest_s: float = 0
    settings: dict = field(default_factory=dict)
    act: list = field(default_factory=list)


@dataclass
class Circuit:
    id: str
    name: str
    description: str
    steps: list

    def minutes(self) -> float:
        return sum(s.minutes for s in self.steps) + sum(s.rest_s for s in self.steps[:-1]) / 60


def parse(cid: str, d: dict, apps: set) -> Circuit:
    steps = d.get("steps") or []
    if not steps:
        raise ValueError(f"{cid}: no steps")

    def step(i: int, s: dict) -> Step:
        if s.get("app") not in apps:
            raise ValueError(f"{cid} step {i + 1}: unknown app {s.get('app')!r}")
        if not float(s.get("minutes", 0)) > 0 or float(s.get("rest_s", 0)) < 0:
            raise ValueError(f"{cid} step {i + 1}: minutes must be > 0 and rest_s >= 0")
        return Step(s["app"], s["minutes"], s.get("rest_s", 0), dict(s.get("settings", {})),
                    [tuple(a) for a in s.get("act", [])])

    return Circuit(cid, d.get("name", cid), d.get("description", ""), [step(i, s) for i, s in enumerate(steps)])


def load_all(directory: Path, apps: set) -> dict:
    """Every circuit that parses, by id (file name); a broken file is skipped so the others still run."""
    out = {}
    for p in sorted(directory.glob("*.json")):
        try:
            out[p.stem] = parse(p.stem, json.loads(p.read_text()), apps)
        except ValueError:
            continue
    return out


def scaled(c: Circuit, factor: float) -> Circuit:
    """The same circuit with every work and rest time times `factor` (a quick test run)."""
    return dataclasses.replace(c, steps=[dataclasses.replace(s, minutes=s.minutes * factor, rest_s=s.rest_s * factor)
                                         for s in c.steps])


class Runner:
    """Runs a circuit: `switch(app)` returns once the app is up, `app(path)` GETs a path on the live app and returns its
    JSON (or None), `record(summary)` logs the circuit's summary."""

    def __init__(self, c: Circuit, switch, app, clock=time.monotonic, sleep=time.sleep, record=lambda _s: None):
        self.circuit, self.switch, self.app, self.clock, self.sleep, self.record = c, switch, app, clock, sleep, record
        self.state = "ready"
        self.index = 0
        self.phase = "work"
        self.end = 0.0
        self.run_id = ""
        self.splits: list[dict] = []
        self.result: dict = {}
        self.reason = ""
        self.done_path = ""
        self.skipping = threading.Event()
        self.stopping = threading.Event()

    def skip(self) -> None:
        self.skipping.set()

    def stop(self, reason: str = "") -> None:
        self.reason = reason
        self.stopping.set()

    def next_app(self) -> str:
        steps = self.circuit.steps
        return steps[self.index + 1].app if self.index + 1 < len(steps) else ""

    def status(self) -> dict:
        step = self.circuit.steps[self.index]
        return {"id": self.circuit.id, "name": self.circuit.name, "state": self.state, "step": self.index + 1,
                "steps": len(self.circuit.steps), "app": step.app, "next": self.next_app(), "phase": self.phase,
                "left": max(0.0, round(self.end - self.clock(), 1)), "run": self.run_id, "reason": self.reason}

    def push(self):
        s = self.status()
        done = lambda key: round(sum(x.get(key, 0) for x in self.splits), 1)  # noqa: E731
        return self.app("/workout/circuit?" + urllib.parse.urlencode(
            {k: s[k] for k in ("name", "app", "next", "phase", "left", "step", "steps", "run")}
            | {"kcal_done": done("kcal"), "s_done": done("duration_s")}))

    def hold(self, phase: str, seconds: float, overrun: float = 0.0) -> None:
        self.phase, self.end = phase, self.clock() + seconds
        self.skipping.clear()
        while not self.skipping.is_set() and not self.stopping.is_set():
            song = (self.push() or {}).get("song", False)
            if self.clock() >= self.end and not (song and self.clock() < self.end + overrun):
                return
            self.sleep(TICK)

    def settings(self, values: dict) -> None:
        self.app("/settings?" + urllib.parse.urlencode(
            {k: json.dumps(v) if isinstance(v, bool) else v for k, v in values.items()}))

    def summary(self, t0: float) -> dict:
        total = lambda key: round(sum(s.get(key, 0) for s in self.splits), 1)  # noqa: E731
        return {"type": "circuit", "id": self.circuit.id, "name": self.circuit.name, "start": self.run_id,
                "duration_s": round(self.clock() - t0, 1), "kcal": total("kcal"), "active_s": total("active_s"),
                "steps_done": len(self.splits), "steps": len(self.circuit.steps),
                "completed": not self.stopping.is_set(), "apps": [s.get("app", "") for s in self.splits]}

    def run(self) -> None:
        self.state, self.run_id = "running", datetime.datetime.now().isoformat(timespec="seconds")
        t0 = self.clock()
        for i, step in enumerate(self.circuit.steps):
            if self.stopping.is_set():
                break
            self.index = i
            self.phase = "switching"
            self.switch(step.app)
            own = {}
            if step.settings:
                values = (self.app("/settings") or {}).get("values", {})
                own = {k: values[k] for k in step.settings if k in values}
                self.settings(step.settings)
            for key, value in step.act:
                self.app("/act?" + urllib.parse.urlencode({"key": key, "v": value}))
            count_in = (self.app("/workout/go") or {}).get("count_in", 0.0)
            self.hold("work", step.minutes * 60 + count_in, OVERRUN)
            if step.rest_s and self.next_app() and not self.stopping.is_set() and not self.skipping.is_set():
                self.hold("rest", step.rest_s)
            # The app logs this step's session now, however short, and starts a fresh one.
            self.splits.append(self.app(f"/workout/split?step={self.index + 1}") or {})
            if own:
                self.settings(own)
        self.state = "stopped" if self.stopping.is_set() else "done"
        self.phase = "done"
        s = self.result = self.summary(t0)
        self.record(s)
        self.done_path = "/workout/circuit?" + urllib.parse.urlencode(
            {"name": self.circuit.name, "phase": "done", "kcal": round(s["kcal"]), "duration": round(s["duration_s"]),
             "steps_done": s["steps_done"], "steps": s["steps"], "completed": int(s["completed"]), "run": self.run_id,
             "per": json.dumps([{k: x.get(k, 0) for k in ("app", "duration_s", "kcal")} for x in self.splits])})
        self.app(self.done_path)


def get_json(port: int, path: str):
    try:
        return json.loads(urllib.request.urlopen(f"http://127.0.0.1:{port}{path}", timeout=3).read())
    except (OSError, ValueError):
        return None


def parse_args(argv: list[str]) -> argparse.Namespace:
    p = argparse.ArgumentParser(description="Run a circuit without the hub, e.g. on a test instance's port.")
    p.add_argument("circuit")
    p.add_argument("--port", type=int, default=8081, help="the app port (8081 is the headset's)")
    p.add_argument("--scale", type=float, default=1.0, help="times every work and rest time (0.1 for a quick test)")
    p.add_argument("godot", nargs="*", help="after --: godot args for each launch, e.g. --xr-mode off")
    return p.parse_args(argv)


def main(argv: list[str]) -> None:
    a = parse_args(argv)
    apps = {p.parent.name for p in (ROOT / "apps").glob("*/*.tscn") if p.stem == p.parent.name}
    c = scaled(load_all(CIRCUITS, apps)[a.circuit], a.scale)
    log = workouts.log_path(a.port)
    r = Runner(c, lambda app: switch.switch(app, [str(ROOT / "run.sh"), app, *a.godot], a.port,
                                            xr=not switch.xr_off(a.godot)),
               lambda path: get_json(a.port, path), record=lambda s: workouts.append(log, s))
    r.run()
    print(json.dumps(r.result))


if __name__ == "__main__":
    main(sys.argv[1:])
