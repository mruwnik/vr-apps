import socket
import subprocess
import sys
import time

import pytest

import switch

# A stand-in for a Godot app: serves /state, and /quit ends it unless told to ignore it; can ignore SIGTERM too.
FAKE_APP = r"""
import json, os, signal, sys
from http.server import BaseHTTPRequestHandler, HTTPServer
port, name, mode = int(sys.argv[1]), sys.argv[2], sys.argv[3]
if mode == "deaf":
    signal.signal(signal.SIGTERM, signal.SIG_IGN)
class H(BaseHTTPRequestHandler):
    def do_GET(self):
        body = json.dumps({"name": name, "session": "focussed"}).encode()
        self.send_response(200)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)
        if self.path == "/quit" and mode == "quits":
            os._exit(0)
    def log_message(self, *a):
        pass
HTTPServer(("127.0.0.1", port), H).serve_forever()
"""


def free_port() -> int:
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def fake_app(port: int, name: str, mode: str = "quits") -> list[str]:
    return [sys.executable, "-c", FAKE_APP, str(port), name, mode]


def answering(port: int) -> None:
    assert switch.wait(lambda: switch.app_state(port) is not None, 5)


# The app is asked to quit first (it ends its OpenXR session itself); signals only for an app that doesn't listen.
@pytest.mark.parametrize("mode, method", [("quits", "quit"), ("busy", "term"), ("deaf", "kill")])
def test_stop_escalates_only_as_far_as_needed(monkeypatch, mode, method):
    monkeypatch.setattr(switch, "QUIT_TIMEOUT", 1)
    monkeypatch.setattr(switch, "TERM_TIMEOUT", 1)
    port = free_port()
    proc = subprocess.Popen(fake_app(port, "moor", mode))
    answering(port)
    assert switch.stop([proc.pid], port) == method
    assert proc.wait(1) is not None


def test_switch_starts_the_next_app_after_the_old_one_is_gone_and_logs_it(monkeypatch, tmp_path):
    port = free_port()
    old = subprocess.Popen(fake_app(port, "moor"))
    answering(port)
    launched = []

    def launch(command, _port):
        launched.append(old.poll() is not None)
        return subprocess.Popen(command)

    monkeypatch.setattr(switch, "launch", launch)
    log = tmp_path / "switch.log"
    result = switch.switch("van", fake_app(port, "van"), port, log)
    assert launched == [True]
    assert result["method"] == "quit" and result["ready"]
    line = log.read_text()
    assert "moor -> van" in line and "quit" in line and "focussed" in line
    switch.stop([result["pid"]], port)


@pytest.mark.parametrize("state, xr, ready", [
    ({"name": "van", "session": "focussed"}, True, True),
    ({"name": "van", "session": "visible"}, True, False),
    ({"name": "moor", "session": "focussed"}, True, False),
    ({"name": "van", "session": "none"}, False, True),
    (None, False, False),
])
def test_ready_means_the_new_app_answers_with_a_focussed_session(state, xr, ready):
    assert switch.ready(state, "van", xr) == ready


def test_wait_returns_as_soon_as_the_condition_holds():
    t0 = time.monotonic()
    assert switch.wait(lambda: True, 5)
    assert time.monotonic() - t0 < 0.5


# A switch on a test port (a test hub, tools/circuit.py --port) stops only what serves that port, never the headset's app.
def test_a_test_port_never_touches_the_live_app(monkeypatch):
    monkeypatch.setattr(switch, "live_pids", lambda: pytest.fail("looked for the live app"))
    port = free_port()
    old = subprocess.Popen(fake_app(port, "moor"))
    answering(port)
    assert switch.pids_for(port) == [old.pid]
    switch.stop([old.pid], port)
