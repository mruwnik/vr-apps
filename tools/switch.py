#!/usr/bin/env python3
"""Switches the headset to another app without restarting the XR runtime: asks the live app to quit (it ends its
OpenXR session and instance itself), waits for it to exit, then starts the next app and waits for its session to be
focussed. Each switch appends a line to switch.log. Usage: switch.py <app> [godot args] | --stop"""
import datetime
import json
import os
import signal
import subprocess
import sys
import time
import urllib.request
from pathlib import Path

from live_godot import APP_PORT, live_pids, port_pids, xr_off

ROOT = Path(os.environ.get("VR_ROOT", Path(__file__).resolve().parent.parent))
LOG = ROOT / "switch.log"
QUIT_TIMEOUT = 5
TERM_TIMEOUT = 3
# Monado (unpatched: patches/README.md) deadlocks when a client connects while it is still
# tearing the previous one down; after a clean quit that teardown is a few ms, so this is ample.
SETTLE = 0.2
READY_TIMEOUT = 45


def wait(cond, timeout: float) -> bool:
    end = time.monotonic() + timeout
    while time.monotonic() < end:
        if cond():
            return True
        time.sleep(0.05)
    return cond()


def pid_alive(pid: int) -> bool:
    try:
        stat = Path(f"/proc/{pid}/stat").read_text()
    except OSError:
        return False
    return stat.rsplit(") ", 1)[1][0] != "Z"


def get(port: int, path: str, timeout: float = 2):
    try:
        return json.loads(urllib.request.urlopen(f"http://127.0.0.1:{port}{path}", timeout=timeout).read())
    except (OSError, ValueError):
        return None


def app_state(port: int) -> dict | None:
    return get(port, "/state")


def app_port(pid: int, default: int) -> int:
    """The port the app serves on: an XR client of the live runtime may be a test instance on its own port."""
    try:
        env = Path(f"/proc/{pid}/environ").read_bytes().split(b"\0")
    except OSError:
        return default
    port = next((kv[13:] for kv in env if kv.startswith(b"VR_HTTP_PORT=")), b"")
    return int(port) if port.isdigit() else default


def stop(pids: list[int], port: int = APP_PORT) -> str:
    """Stops the apps, gentlest way first; returns the way that worked ("none" when nothing ran)."""
    gone = lambda timeout: wait(lambda: not any(pid_alive(p) for p in pids), timeout)  # noqa: E731
    if not pids:
        return "none"
    for p in pids:
        get(app_port(p, port), "/quit")
    if gone(QUIT_TIMEOUT):
        return "quit"
    for method, sig, timeout in [("term", signal.SIGTERM, TERM_TIMEOUT), ("kill", signal.SIGKILL, 5)]:
        for p in pids:
            if pid_alive(p):
                os.kill(p, sig)
        if gone(timeout):
            return method
    raise RuntimeError(f"apps {pids} survived SIGKILL")


def ready(state: dict | None, app: str, xr: bool) -> bool:
    return bool(state) and state.get("name") == app and (not xr or state.get("session") == "focussed")


def launch(command: list[str], port: int) -> subprocess.Popen:
    env = {**os.environ, "VR_HTTP_PORT": str(port)}
    return subprocess.Popen(command, cwd=ROOT, env=env, start_new_session=True, stdin=subprocess.DEVNULL,
                            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def pids_for(port: int) -> list[int]:
    """The apps a switch on `port` replaces: the headset's (any XR client) on the live port, else only that port's."""
    return live_pids() if port == APP_PORT else port_pids(port)


def switch(app: str, command: list[str], port: int = APP_PORT, log: Path = LOG, xr: bool = True) -> dict:
    t0 = time.monotonic()
    old = (app_state(port) or {}).get("name", "-")
    method = stop(pids_for(port), port)
    time.sleep(SETTLE if method != "none" else 0)
    stopped = time.monotonic() - t0
    proc = launch(command, port)
    ok = wait(lambda: ready(app_state(port), app, xr), READY_TIMEOUT)
    total = time.monotonic() - t0
    outcome = ("focussed" if xr else "answering") if ok else f"NOT ready after {READY_TIMEOUT}s (wedged? ./restart.sh --full {app})"
    with open(log, "a") as f:
        f.write(f"{datetime.datetime.now().isoformat(timespec='seconds')} {old} -> {app}: {method} {stopped:.1f}s, "
                f"{outcome} {total - stopped:.1f}s later, total {total:.1f}s\n")
    return {"method": method, "ready": ok, "stopped_s": stopped, "total_s": total, "pid": proc.pid}


def main() -> None:
    app = sys.argv[1]
    if app == "--stop":
        print(stop(live_pids()))
        return
    r = switch(app, [str(ROOT / "run.sh"), app, *sys.argv[2:]], xr=not xr_off(sys.argv[2:]))
    print(f"{app}: {r['method']} {r['stopped_s']:.1f}s, {'ready' if r['ready'] else 'NOT READY'}, "
          f"total {r['total_s']:.1f}s")
    sys.exit(0 if r["ready"] else 1)


if __name__ == "__main__":
    main()
