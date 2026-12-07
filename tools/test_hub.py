import json
import os
import subprocess
import threading
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

import pytest

import hub


def test_inject_nav_after_body():
    out = hub.inject_nav(b"<html><body class=x><p>hi</p></body></html>", "van").decode()
    assert out.index("<body class=x>") < out.index("<nav>") < out.index("<p>hi</p>")
    assert 'href="/"' in out


def test_apps_lists_scene_dirs():
    assert {"moor", "van"} <= set(hub.apps())


def test_headless_launch_unsets_xr_runtime(monkeypatch):
    monkeypatch.setattr(hub, "HEADLESS", True)
    assert "unset XR_RUNTIME_JSON" in hub.launch_command("moor")[2]
    assert "rotate-log.sh" in hub.launch_command("moor")[2]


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
        return {"pid": os.getpid()}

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
        {"id": "bare", "name": "bare", "summary": "", "description": "", "screenshot": None},
        {"id": "moor", "name": "Moor", "summary": "a night walk", "description": "Walk.", "screenshot": "/shots/moor.jpg"},
    ]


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
