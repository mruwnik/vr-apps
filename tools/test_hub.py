import datetime
import http.client
import json
import os
import subprocess
import threading
import time
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

import pytest

import hub


# Above an app's page: a way back to the picker at that app, not a row of links that each switch the headset.
def test_inject_nav_after_body():
    out = hub.inject_nav(b"<html><body class=x><p>hi</p></body></html>", "van").decode()
    assert out.index("<body class=x>") < out.index("<nav>") < out.index("<p>hi</p>")
    assert 'href="/?app=van"' in out and 'href="/moor"' not in out


def test_apps_lists_scene_dirs():
    assert {"moor", "van"} <= set(hub.apps())


# Headless too, apps start through run.sh, so a test hub's apps get their port's own user:// and log.
def test_headless_launch_goes_through_run_sh(monkeypatch):
    monkeypatch.setattr(hub, "HEADLESS", True)
    assert hub.launch_command("moor")[0] == str(hub.ROOT / "run.sh")


# run.sh: a headless app never sees the XR runtime; a test instance gets its own data dir and no hub unless given one.
@pytest.mark.parametrize("extra_env, hub_url", [({}, ""), ({"VR_HUB_URL": "http://127.0.0.1:8177"}, "http://127.0.0.1:8177")])
def test_run_sh_isolates_test_instances(tmp_path, extra_env, hub_url):
    for f in ["run.sh", "env.sh", "tools/rotate-log.sh"]:
        (tmp_path / f).parent.mkdir(exist_ok=True)
        (tmp_path / f).write_text((hub.ROOT / f).read_text())
        (tmp_path / f).chmod(0o755)
    (tmp_path / "bin").mkdir()
    (tmp_path / "bin" / "godot").write_text('#!/bin/bash\necho "XR=${XR_RUNTIME_JSON-unset}|DATA=$XDG_DATA_HOME|HUB=${VR_HUB_URL-unset}"\n')
    (tmp_path / "bin" / "godot").chmod(0o755)
    env = {"PATH": f"{tmp_path / 'bin'}:{os.environ['PATH']}", "HOME": str(tmp_path), "VR_HTTP_PORT": "8999", **extra_env}
    out = subprocess.run([str(tmp_path / "run.sh"), "moor", "--xr-mode", "off"], env=env, capture_output=True,
                         text=True).stdout
    assert f"XR=unset|DATA={tmp_path}/.testdata/8999|HUB={hub_url}" in out


# In the headset an app starts through the loading screen (common/boot.tscn, which then loads the app's scene); headless
# test instances start the scene itself. Either way the scene's path is on the command line (hub.current_app reads it).
@pytest.mark.parametrize("args, argv", [
    ([], "--path {root}/apps res://common/boot.tscn ++ res://moor/moor.tscn"),
    (["--xr-mode", "off"], "--path {root}/apps res://moor/moor.tscn --xr-mode off"),
])
def test_run_sh_starts_xr_apps_through_the_loading_screen(tmp_path, args, argv):
    for f in ["run.sh", "env.sh", "tools/rotate-log.sh"]:
        (tmp_path / f).parent.mkdir(exist_ok=True)
        (tmp_path / f).write_text((hub.ROOT / f).read_text())
        (tmp_path / f).chmod(0o755)
    (tmp_path / "bin").mkdir()
    (tmp_path / "bin" / "godot").write_text('#!/bin/bash\necho "ARGV=$*"\n')
    (tmp_path / "bin" / "godot").chmod(0o755)
    env = {"PATH": f"{tmp_path / 'bin'}:{os.environ['PATH']}", "HOME": str(tmp_path), "VR_HTTP_PORT": "8999"}
    out = subprocess.run([str(tmp_path / "run.sh"), "moor", *args], env=env, capture_output=True, text=True).stdout
    assert f"ARGV={argv.format(root=tmp_path)}\n" in out


# Shader and pipeline caches (~100 MB per test instance) filled /home: a test instance starts without the live app's,
# and a run drops those of every test instance no running godot uses; saved data stays.
def test_run_sh_drops_test_instances_caches(tmp_path):
    for f in ["run.sh", "env.sh", "tools/rotate-log.sh"]:
        (tmp_path / f).parent.mkdir(exist_ok=True)
        (tmp_path / f).write_text((hub.ROOT / f).read_text())
        (tmp_path / f).chmod(0o755)

    def userdata(root: Path) -> Path:
        d = root / "godot" / "app_userdata" / "vive-hello"
        for sub in ["shader_cache", "vulkan"]:
            (d / sub).mkdir(parents=True)
        (d / "van.json").write_text("{}")
        return d

    live = userdata(tmp_path / ".local" / "share")
    stale, busy = userdata(tmp_path / ".testdata" / "9001"), userdata(tmp_path / ".testdata" / "9003")
    (tmp_path / "bin").mkdir()
    (tmp_path / "bin" / "godot").write_text('#!/bin/bash\n[ "$1" = --busy ] && sleep 30\n')
    (tmp_path / "bin" / "godot").chmod(0o755)
    env = {"PATH": f"{tmp_path / 'bin'}:{os.environ['PATH']}", "HOME": str(tmp_path)}
    running = subprocess.Popen([str(tmp_path / "bin" / "godot"), "--busy", "--xr-mode", "off"],
                               env={**env, "XDG_DATA_HOME": str(tmp_path / ".testdata" / "9003")})
    subprocess.run([str(tmp_path / "run.sh"), "moor", "--xr-mode", "off"], env={**env, "VR_HTTP_PORT": "8999"},
                   capture_output=True, check=True)
    running.kill()
    own = tmp_path / ".testdata" / "8999" / "godot" / "app_userdata" / "vive-hello"
    assert sorted(p.name for p in own.iterdir()) == ["van.json"]
    assert sorted(p.name for p in stale.iterdir()) == ["van.json"]
    assert sorted(p.name for p in busy.iterdir()) == ["shader_cache", "van.json", "vulkan"]
    assert sorted(p.name for p in live.iterdir()) == ["shader_cache", "van.json", "vulkan"]


# The app's /stream never ends, so the hub must pass bytes on as they come instead of reading the whole body.
def test_proxy_streams_endless_responses(monkeypatch):
    sent = threading.Event()

    class Endless(BaseHTTPRequestHandler):
        def do_GET(self):
            self.send_response(200)
            self.send_header("Content-Type", "multipart/x-mixed-replace; boundary=frame")
            self.end_headers()
            self.wfile.write(b"--frame\r\n")
            self.wfile.flush()
            sent.wait(5)

        def log_message(self, *args):
            pass

    app = ThreadingHTTPServer(("127.0.0.1", 0), Endless)
    threading.Thread(target=app.serve_forever, daemon=True).start()
    monkeypatch.setattr(hub, "APP_PORT", app.server_address[1])
    front = ThreadingHTTPServer(("127.0.0.1", 0), hub.Handler)
    threading.Thread(target=front.serve_forever, daemon=True).start()
    r = urllib.request.urlopen(f"http://127.0.0.1:{front.server_address[1]}/stream", timeout=3)
    assert r.headers["Content-Type"].startswith("multipart/x-mixed-replace")
    assert r.read(9) == b"--frame\r\n"
    sent.set()


def test_apps_json_lists_apps_and_current(monkeypatch):
    monkeypatch.setattr(hub, "current_app", lambda: "van")
    front = ThreadingHTTPServer(("127.0.0.1", 0), hub.Handler)
    threading.Thread(target=front.serve_forever, daemon=True).start()
    d = json.load(urllib.request.urlopen(f"http://127.0.0.1:{front.server_address[1]}/apps.json", timeout=3))
    assert d["current"] == "van" and "van" in [a["id"] for a in d["apps"]]


def test_no_launch_while_restart_sh_runs(monkeypatch):
    launched = []
    monkeypatch.setattr(hub, "current_app", lambda: None)
    monkeypatch.setattr(hub, "restarting", lambda: True)
    monkeypatch.setattr(hub.switch, "switch", lambda app, *_a, **_kw: launched.append(app))
    hub.ensure_running("van")
    assert launched == []


# Switching apps never restarts the XR runtime: one switch.py switch (quit, wait for the exit, start) per request,
# and page loads while it runs start no second one.
def test_switch_runs_once_without_restarting_the_runtime(monkeypatch):
    calls, release = [], threading.Event()

    def fake_switch(app, command, *_a, **_kw):
        calls.append(command)
        release.wait(5)
        return {"pid": os.getpid(), "ready": True}

    monkeypatch.setattr(hub.switch, "switch", fake_switch)
    monkeypatch.setattr(hub, "HEADLESS", False)
    monkeypatch.setattr(hub, "current_app", lambda: "moor")
    monkeypatch.setattr(hub, "restarting", lambda: False)
    hub.ensure_running("van")
    hub.ensure_running("van")
    release.set()
    assert hub.switch.wait(lambda: not hub.switching.is_set(), 5)
    assert calls == [[str(hub.ROOT / "run.sh"), "van", *hub.EXTRA_ARGS]]


def serve(handler) -> int:
    server = ThreadingHTTPServer(("127.0.0.1", 0), handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server.server_address[1]


# The wearer switched to another app (HUD, page or restart.sh) and the hub went on reporting the one it had launched last.
@pytest.mark.parametrize("answer, expected", [({"name": "slash"}, "slash"), (None, "siege")])
def test_current_app_is_the_one_serving_the_port(monkeypatch, answer, expected):
    class App(BaseHTTPRequestHandler):
        def do_GET(self):
            body = json.dumps(answer).encode()
            self.send_response(200)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, *args):
            pass

    monkeypatch.setattr(hub, "APP_PORT", serve(App) if answer else 1)
    # A launch still in progress (its process group alive) counts until the app answers.
    monkeypatch.setitem(hub.running, "app", "siege")
    monkeypatch.setitem(hub.running, "pgid", os.getpgid(0))
    assert hub.current_app() == expected


def test_rotate_log_keeps_the_last_five(tmp_path):
    log = tmp_path / "app.log"
    for n in range(7):
        log.write_text(str(n))
        subprocess.run([str(Path(__file__).parent / "rotate-log.sh"), str(log)], check=True)
    assert not log.exists()
    assert [(tmp_path / f"app.log.{i}").read_text() for i in range(1, 6)] == ["6", "5", "4", "3", "2"]
    assert not (tmp_path / "app.log.6").exists()


@pytest.mark.parametrize("local_env, service", [
    ("", "monado-service"),
    ("VR_RUNTIME=system\nVR_RUNTIME_SERVICE=wivrn-server\n", "wivrn-server"),
    ("VR_RUNTIME=system\n", ""),
])
def test_runtime_service_comes_from_env_sh_and_local_env(tmp_path, monkeypatch, local_env, service):
    (tmp_path / "env.sh").write_text((hub.ROOT / "env.sh").read_text())
    (tmp_path / "local.env").write_text(local_env)
    monkeypatch.setattr(hub, "ROOT", tmp_path)
    monkeypatch.setenv("VR_ROOT", str(tmp_path))
    monkeypatch.delenv("VR_RUNTIME", raising=False)
    monkeypatch.delenv("VR_RUNTIME_SERVICE", raising=False)
    assert hub.runtime_service() == service


def app_dir(root: Path, app: str, info: dict | None = None, shot: bool = False) -> None:
    d = root / "apps" / app
    d.mkdir(parents=True)
    (d / f"{app}.tscn").write_text("")
    if info:
        (d / "app.json").write_text(json.dumps(info))
    if shot:
        (d / "screenshot.jpg").write_bytes(b"\xff\xd8jpeg")


# One app.json per app feeds both selectors; an app without one still shows, by its id.
def test_catalog_reads_each_apps_json(monkeypatch, tmp_path):
    app_dir(tmp_path, "moor", {"name": "Moor", "summary": "a night walk", "description": "Walk."}, shot=True)
    app_dir(tmp_path, "bare")
    monkeypatch.setattr(hub, "ROOT", tmp_path)
    assert hub.catalog() == [
        {"id": "bare", "name": "bare", "summary": "", "description": "", "screenshot": None, "kind": "workout"},
        {"id": "moor", "name": "Moor", "summary": "a night walk", "description": "Walk.", "screenshot": "/shots/moor.jpg",
         "kind": "workout"},
    ]


# Workouts first, then games, calm apps and tools, each under its heading.
def test_index_groups_apps_by_kind(monkeypatch, tmp_path):
    app_dir(tmp_path, "van", {"name": "Van", "kind": "tool"})
    app_dir(tmp_path, "moor", {"name": "Moor", "kind": "calm"})
    app_dir(tmp_path, "slash", {"name": "Slash"})
    app_dir(tmp_path, "archery", {"name": "Archery", "kind": "game"})
    monkeypatch.setattr(hub, "ROOT", tmp_path)
    monkeypatch.setattr(hub, "current_app", lambda: "")
    page = hub.index_page(None).decode()
    order = [page.index(t) for t in ["workouts</h3>", "Slash", "games</h3>", "Archery", "calm</h3>", "Moor", "tools</h3>", "Van"]]
    assert order == sorted(order)


def test_index_lists_apps_beside_the_selected_ones_details(monkeypatch, tmp_path):
    app_dir(tmp_path, "moor", {"name": "Moor", "summary": "a night walk", "description": "Walk the moor."}, shot=True)
    app_dir(tmp_path, "van", {"name": "Van", "summary": "camper layout", "description": "Lay out the van."})
    monkeypatch.setattr(hub, "ROOT", tmp_path)
    monkeypatch.setattr(hub, "current_app", lambda: "van")
    monkeypatch.setattr(hub, "runtime_up", lambda: True)
    port = serve(hub.Handler)
    page = urllib.request.urlopen(f"http://127.0.0.1:{port}/?app=moor", timeout=3).read().decode()
    assert 'href="/?app=van"' in page and "Walk the moor." in page and 'src="/shots/moor.jpg"' in page
    assert 'href="/moor"' in page
    assert urllib.request.urlopen(f"http://127.0.0.1:{port}/shots/moor.jpg", timeout=3).read() == b"\xff\xd8jpeg"
    assert "Lay out the van." in urllib.request.urlopen(f"http://127.0.0.1:{port}/", timeout=3).read().decode()


# A circuit started from the hub (or the HUD, which calls the same URL) switches through its apps and tells each one
# where the circuit is; one runs at a time.
def test_circuit_started_over_http_runs_its_steps(monkeypatch, tmp_path):
    app_dir(tmp_path, "slash")
    app_dir(tmp_path, "woodcut")
    (tmp_path / "circuits").mkdir()
    (tmp_path / "circuits" / "short.json").write_text(json.dumps({"steps": [
        {"app": "slash", "minutes": 0.001, "rest_s": 0.05}, {"app": "woodcut", "minutes": 0.001}]}))
    monkeypatch.setattr(hub, "ROOT", tmp_path)
    monkeypatch.setattr(hub.circuit, "CIRCUITS", tmp_path / "circuits")
    monkeypatch.setattr(hub.circuit, "TICK", 0.01)
    done, switched, told = threading.Event(), [], []
    monkeypatch.setattr(hub, "switch_to", switched.append)
    monkeypatch.setenv("VR_WORKOUTS", str(tmp_path / "workouts.jsonl"))
    monkeypatch.setattr(hub, "app_get", lambda path: (told.append(path), "phase=done" in path and done.set())[-1] and None)
    port = serve(hub.Handler)
    post = lambda path: json.load(urllib.request.urlopen(urllib.request.Request(  # noqa: E731
        f"http://127.0.0.1:{port}{path}", method="POST", headers={"Accept": "application/json"}), timeout=3))
    with pytest.raises(urllib.error.HTTPError, match="405"):
        urllib.request.urlopen(f"http://127.0.0.1:{port}/circuit/start?name=short", timeout=3)
    assert switched == [], "a GET (a prefetch, a reload) starts nothing"
    assert post("/circuit/start?name=nope") == {"ok": False, "message": "no circuit called nope", "running": None}
    assert post("/circuit/start?name=short")["ok"]
    assert done.wait(5)
    assert switched == ["slash", "woodcut"]
    assert any("phase=rest" in p for p in told)
    d = json.load(urllib.request.urlopen(f"http://127.0.0.1:{port}/circuits.json", timeout=3))
    assert [c["id"] for c in d["circuits"]] == ["short"] and d["running"]["state"] == "done"
    assert json.loads((tmp_path / "workouts.jsonl").read_text())["type"] == "circuit"


# The page's own fetches (control.html's GET /room) share paths with app names; only a page load switches the headset.
@pytest.mark.parametrize("accept, switched", [("*/*", []), ("application/json", []), ("text/html,*/*;q=0.8", ["room"])])
def test_only_page_loads_of_an_app_path_switch(monkeypatch, accept, switched):
    class App(BaseHTTPRequestHandler):
        def do_GET(self):
            body = json.dumps({"path": self.path}).encode()
            self.send_response(200)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, *args):
            pass

    calls = []
    monkeypatch.setattr(hub, "APP_PORT", serve(App))
    monkeypatch.setattr(hub, "apps", lambda: ["room", "van"])
    monkeypatch.setattr(hub, "ensure_running", calls.append)
    port = serve(hub.Handler)
    body = urllib.request.urlopen(urllib.request.Request(f"http://127.0.0.1:{port}/room", headers={"Accept": accept}),
                                  timeout=3).read()
    assert calls == switched
    assert (body == b'{"path": "/room"}') == (not switched)


# The page's buttons are forms: the hub answers with the page and what happened.
def test_circuit_form_redirects_with_a_message(monkeypatch):
    monkeypatch.setitem(hub.runner, "current", None)
    port = serve(hub.Handler)
    c = http.client.HTTPConnection("127.0.0.1", port, timeout=3)
    c.request("POST", "/circuit/stop", headers={"Accept": "text/html"})
    r = c.getresponse()
    assert r.status == 303 and r.getheader("Location") == "/workouts?msg=no+circuit+is+running"


# A launch that never comes up is retried by the starting page's refresh only so often; then the page shows why.
def test_hub_gives_up_on_an_app_that_wont_start(monkeypatch, tmp_path):
    launched = []
    (tmp_path / "app.log").write_text("".join(f"line {i}\n" for i in range(100)) + "SCRIPT ERROR: boom\n")
    monkeypatch.setattr(hub, "ROOT", tmp_path)
    monkeypatch.setattr(hub, "current_app", lambda: None)
    monkeypatch.setattr(hub, "restarting", lambda: False)
    monkeypatch.setattr(hub.switch, "switch", lambda app, *_a, **_kw: launched.append(app) or {"pid": 1, "ready": False})
    monkeypatch.setattr(hub, "launches", {})
    for _ in range(hub.MAX_FAILS + 2):
        hub.ensure_running("van")
        assert hub.switch.wait(lambda: not hub.switching.is_set(), 5)
    assert launched == ["van"] * hub.MAX_FAILS
    page = hub.starting_page("van").decode()
    assert "SCRIPT ERROR: boom" in page and "line 0\n" not in page and 'href="/van?retry=1"' in page
    hub.retry("van")
    hub.ensure_running("van")
    assert hub.switch.wait(lambda: not hub.switching.is_set(), 5)
    assert len(launched) == hub.MAX_FAILS + 1


# Picking another app mid-circuit is the wearer leaving it: the circuit stops there (the step logged by its own app
# before the switch, the summary marked stopped), and the new app and the hub say so.
def test_picking_another_app_stops_the_circuit(monkeypatch, tmp_path):
    app_dir(tmp_path, "slash")
    app_dir(tmp_path, "woodcut")
    app_dir(tmp_path, "pads")
    (tmp_path / "circuits").mkdir()
    (tmp_path / "circuits" / "long.json").write_text(json.dumps({"name": "Long", "steps": [
        {"app": "slash", "minutes": 10, "rest_s": 20}, {"app": "woodcut", "minutes": 10}]}))
    monkeypatch.setattr(hub, "ROOT", tmp_path)
    monkeypatch.setattr(hub.circuit, "CIRCUITS", tmp_path / "circuits")
    monkeypatch.setattr(hub.circuit, "TICK", 0.01)
    monkeypatch.setitem(hub.runner, "current", None)
    monkeypatch.setenv("VR_WORKOUTS", str(tmp_path / "workouts.jsonl"))
    events, working = [], threading.Event()

    def app_get(path):
        events.append(("app", path))
        if "phase=work" in path:
            working.set()
        return {"app": "slash", "kcal": 5.0, "duration_s": 30.0} if path.startswith("/workout/split") else None

    monkeypatch.setattr(hub, "switch_to", lambda app: events.append(("switch", app)))
    monkeypatch.setattr(hub, "app_get", app_get)
    monkeypatch.setattr(hub, "ensure_running", lambda app: events.append(("pick", app)))
    monkeypatch.setattr(hub, "app_answers", lambda: True)
    port = serve(hub.Handler)
    urllib.request.urlopen(urllib.request.Request(f"http://127.0.0.1:{port}/circuit/start?name=long", method="POST"),
                           timeout=3)
    assert working.wait(5)
    urllib.request.urlopen(urllib.request.Request(f"http://127.0.0.1:{port}/pads", headers={"Accept": "text/html"}),
                           timeout=5)
    split = next(i for i, e in enumerate(events) if e[1].startswith("/workout/split"))
    assert split < events.index(("pick", "pads"))
    assert ("switch", "woodcut") not in events
    record = json.loads((tmp_path / "workouts.jsonl").read_text())
    assert record["completed"] is False and record["apps"] == ["slash"] and record["steps_done"] == 1
    for _ in range(100):
        if "completed=0" in events[-1][1]:
            break
        time.sleep(0.05)
    assert events.index(("pick", "pads")) < len(events) - 1 and "completed=0" in events[-1][1], "pads hears it stopped"
    page = urllib.request.urlopen(f"http://127.0.0.1:{port}/workouts", timeout=3).read().decode()
    assert "workout stopped" in page and "pads" in page


# The week for the headset (moor board, HUD, a circuit's end card): the log so far plus the app's running session, so
# the week is computed in one place.
def test_week_serves_the_log_and_the_running_session(monkeypatch, tmp_path):
    log = tmp_path / "workouts.jsonl"
    today = datetime.date.today().isoformat()
    log.write_text(json.dumps({"app": "a", "start": f"{today}T00:00:01", "duration_s": 600, "active_s": 600,
                               "zones": {"moderate": 600, "vigorous": 0}, "kcal": 40}) + "\n")
    (tmp_path / "shared.json").write_text(json.dumps({"week_goal": 120}))
    monkeypatch.setenv("VR_WORKOUTS", str(log))
    port = serve(hub.Handler)
    get = lambda q: json.load(urllib.request.urlopen(f"http://127.0.0.1:{port}/week{q}", timeout=3))  # noqa: E731
    assert get("") | {"streak": 0} == {"minutes": 10, "goal": 120, "kcal": 40, "today": 10, "streak": 0}
    live = get("?moderate=120&vigorous=60&kcal=12.5")
    assert live["minutes"] == 14 and live["kcal"] == 52.5 and live["today"] == 13
