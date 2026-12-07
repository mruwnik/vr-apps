#!/usr/bin/env python3
"""Launcher hub: / lists apps, a page load of /<app> starts it and shows its page, everything else is proxied to the
running app."""
import datetime
import html
import http.client
import json
import os
import re
import shlex
import subprocess
import threading
import time
import urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

import circuit
import switch
from live_godot import port_pids
import workouts

ROOT = Path(os.environ.get("VR_ROOT", Path(__file__).resolve().parent.parent))
HUB_PORT = int(os.environ.get("VR_HUB_PORT", 8080))
APP_PORT = int(os.environ.get("VR_HUB_APP_PORT", 8081))
EXTRA_ARGS = shlex.split(os.environ.get("VR_HUB_ARGS", ""))
HEADLESS = "--xr-mode" in EXTRA_ARGS and "off" in EXTRA_ARGS

lock = threading.Lock()
running: dict = {"app": None, "pgid": None}
switching = threading.Event()
# app -> {"t": monotonic time of its last launch, "ready": it came up, "fails": launches that didn't come up or died soon}
launches: dict = {}
# A crash loop (or an app that never answers) gets this many launches from the starting page's refreshes, then the page
# shows app.log instead; an app gone within CRASH_S of coming up counts as a failed launch too.
MAX_FAILS = 3
CRASH_S = 120
runner: dict = {"current": None, "thread": None}

STYLE = """<style>
body{background:#111;color:#eee;font-family:sans-serif;margin:0;padding:12px}
a.b{display:block;background:#222;color:#eee;padding:22px;margin:10px 0;border-radius:12px;text-decoration:none;font-size:24px}
a.b.on{background:#1d4d2b}
nav{display:flex;gap:8px;flex-wrap:wrap;margin-bottom:10px}
nav a{background:#222;color:#eee;padding:14px 18px;border-radius:10px;text-decoration:none;font-size:18px}
nav a.on{background:#1d4d2b}
.warn{background:#6b4a00;padding:14px;border-radius:10px;margin:10px 0}
.row{display:flex;gap:8px;margin-top:8px}button.s,button.b{background:#333;color:#eee;border:0;padding:10px 16px;border-radius:8px;font-size:16px}
button.b{background:#1d4d2b;font-size:20px;padding:12px 22px}.card{background:#1b1b1b;border-radius:12px;padding:14px;margin:10px 0}
.note{color:#999;font-size:14px}.flash{background:#1d3d4d;padding:12px;border-radius:10px;margin:10px 0}
.goal{background:#262626;border-radius:6px;height:12px;max-width:560px}.goal div{background:#6cc07f;height:100%;border-radius:6px}
table{border-collapse:collapse;font-size:15px}td,th{padding:4px 8px;border-bottom:1px solid #333;text-align:left}
.panes{display:grid;grid-template-columns:minmax(110px,30%) 1fr;gap:14px;align-items:start}
.panes a.b{padding:14px;margin:0 0 8px;font-size:20px}
.main img{width:100%;border-radius:10px}
.main p{color:#bbb;font-size:18px}
</style><meta name=viewport content="width=device-width,initial-scale=1">"""


def apps() -> list[str]:
    return sorted(p.parent.name for p in (ROOT / "apps").glob("*/*.tscn") if p.stem == p.parent.name)


# app.json "kind", in the order both app selectors list them (apps/common/hud_panel.gd KINDS too); unset is a workout.
KINDS = {"workout": "workouts", "game": "games", "calm": "calm", "tool": "tools"}


def catalog() -> list[dict]:
    """Each app's apps/<id>/app.json (name, summary, description, kind) and screenshot.jpg, workouts first."""
    def entry(app: str) -> dict:
        d = ROOT / "apps" / app
        info = json.loads((d / "app.json").read_text()) if (d / "app.json").exists() else {}
        return {"id": app, "name": info.get("name", app), "summary": info.get("summary", ""),
                "description": info.get("description", ""),
                "screenshot": f"/shots/{app}.jpg" if (d / "screenshot.jpg").exists() else None,
                "kind": info.get("kind", "workout")}
    return sorted((entry(a) for a in apps()), key=lambda e: list(KINDS).index(e["kind"]))


def runtime_service() -> str:
    """The XR runtime's process name as env.sh (and local.env) set it; empty when the runtime is not ours to watch."""
    out = subprocess.run(["bash", "-c", 'source "$0/env.sh"; echo "$VR_RUNTIME_SERVICE"', str(ROOT)],
                         capture_output=True, text=True).stdout
    return out.strip()


def runtime_up() -> bool:
    service = runtime_service()
    return not service or subprocess.run(["pgrep", "-x", service], capture_output=True).returncode == 0


def restarting() -> bool:
    return subprocess.run(["pgrep", "-x", "restart.sh"], capture_output=True).returncode == 0


def app_answers() -> bool:
    try:
        c = http.client.HTTPConnection("127.0.0.1", APP_PORT, timeout=2)
        c.request("GET", "/state")
        c.getresponse().read()
        return True
    except OSError:
        return False


def launch_command(app: str) -> list[str]:
    return [str(ROOT / "run.sh"), app, *EXTRA_ARGS]


def run_switch(app: str) -> None:
    launch = launches.setdefault(app, {"fails": 0})
    launch.update(t=time.monotonic(), ready=False)
    try:
        r = switch.switch(app, launch_command(app), APP_PORT, xr=not HEADLESS)
        running.update(app=app, pgid=r["pid"])
        launch["ready"] = r["ready"]
        launch["fails"] += 0 if r["ready"] else 1
    finally:
        switching.clear()


def gave_up(app: str) -> bool:
    return launches.get(app, {}).get("fails", 0) >= MAX_FAILS


def retry(app: str) -> None:
    launches.pop(app, None)


def group_alive(pgid: int) -> bool:
    try:
        os.killpg(pgid, 0)
    except ProcessLookupError:
        return False
    return True


def current_app() -> str | None:
    """The app answering on the port (it says its name in /state), else the one we are still launching, else the
    scene of whatever godot holds the port (one still loading). Apps also switch without the hub (restart.sh), so
    what it launched last is only a fallback."""
    try:
        c = http.client.HTTPConnection("127.0.0.1", APP_PORT, timeout=2)
        c.request("GET", "/state")
        name = json.loads(c.getresponse().read()).get("name")
        if name:
            return name
    except (OSError, ValueError, AttributeError):
        pass
    if running["pgid"] is not None and group_alive(running["pgid"]):
        return running["app"]
    for pid in port_pids(APP_PORT):
        m = re.search(rb"res://(\w+)/\1\.tscn", Path(f"/proc/{pid}/cmdline").read_bytes())
        if m:
            return m.group(1).decode()
    return None


def ensure_running(app: str) -> None:
    with lock:
        # mid-switch the port is briefly free; launching then would start a second headset client
        if switching.is_set() or restarting() or current_app() == app:
            return
        launch = launches.get(app, {})
        if launch.get("ready") and time.monotonic() - launch["t"] < CRASH_S:
            launch.update(ready=False, fails=launch["fails"] + 1)
        if gave_up(app):
            return
        switching.set()
        threading.Thread(target=run_switch, args=(app,), daemon=True).start()


def app_get(path: str):
    """A GET on the app (the circuit runner's settings, actions, banner pushes and step splits): its JSON, or None."""
    return circuit.get_json(APP_PORT, path)


def switch_to(app: str) -> None:
    """Switches now and returns once the app is up (the circuit runner's switcher); waits out a switch in progress."""
    while switching.is_set():
        time.sleep(0.2)
    if current_app() == app and app_answers():
        return
    with lock:
        switching.set()
    run_switch(app)


def circuits() -> dict:
    return circuit.load_all(circuit.CIRCUITS, set(apps()))


def circuit_running() -> bool:
    return runner["current"] is not None and runner["current"].state == "running"


def circuit_command(command: str, cid: str) -> tuple[bool, str]:
    """start (by id), skip, stop: whether it happened, and what to tell the wearer."""
    if command == "start":
        c = circuits().get(cid)
        if c is None:
            return False, f"no circuit called {cid}"
        if circuit_running():
            return False, f"{runner['current'].circuit.name} is already running: stop it first"
        log = workouts.log_path(APP_PORT)
        runner["current"] = circuit.Runner(c, switch_to, app_get, record=lambda s: workouts.append(log, s))
        runner["thread"] = threading.Thread(target=runner["current"].run, daemon=True)
        runner["thread"].start()
        return True, f"started {c.name}"
    if command not in ("skip", "stop"):
        return False, f"unknown command {command}"
    if not circuit_running():
        return False, "no circuit is running"
    getattr(runner["current"], command)()
    return True, "skipping to the next part" if command == "skip" else "stopping the circuit"


def pick_app(app: str) -> None:
    """A page load's switch. Picking another app than the circuit's is leaving the circuit: it stops first (its step
    logged by the app it ran in), then the picked app starts and hears that the workout stopped."""
    r = runner["current"]
    if not circuit_running() or r.circuit.steps[r.index].app == app:
        return ensure_running(app)
    r.stop(f"you picked {app}")
    runner["thread"].join(15)
    ensure_running(app)
    threading.Thread(target=tell_new_app, args=(r.done_path,), daemon=True).start()


def tell_new_app(path: str) -> None:
    for _ in range(120):
        if not switching.is_set() and app_answers():
            break
        time.sleep(0.5)
    app_get(path)


def circuit_status() -> dict | None:
    return runner["current"].status() if runner["current"] else None


def nav(current: str | None) -> str:
    """Back to the picker (at this app): a tap there only selects, so a stray one doesn't switch the headset."""
    return f'<nav><a href="/?app={current or ""}">◂ all apps</a><a href="/workouts">workouts</a></nav>'


def banner() -> str:
    if runtime_up():
        return ""
    return (f'<div class=warn>The XR runtime ({runtime_service()}) isn\'t running — put the headset and controllers on '
            'and run ./restart.sh &lt;app&gt;</div>')


def index_page(chosen: str | None) -> bytes:
    """Apps listed on the side; the chosen one's (else the running one's) description, screenshot and Start."""
    cur = current_app()
    apps_ = catalog()
    pick = next((a for a in apps_ if a["id"] == chosen), None) or next((a for a in apps_ if a["id"] == cur), None)
    pick = pick or (apps_[0] if apps_ else None)
    side = "".join((f'<h3>{KINDS[a["kind"]]}</h3>' if i == 0 or a["kind"] != apps_[i - 1]["kind"] else "")
                   + f'<a class="b{" on" if pick and a["id"] == pick["id"] else ""}" href="/?app={a["id"]}">'
                   f'{html.escape(a["name"])}{" ▸" if a["id"] == cur else ""}</a>' for i, a in enumerate(apps_))
    main = ""
    if pick:
        e = html.escape
        shot = f'<img src="{pick["screenshot"]}" alt="">' if pick["screenshot"] else ""
        start = "running: open its page" if pick["id"] == cur else "Start"
        main = (f'<h2>{e(pick["name"])}</h2><p>{e(pick["summary"])}</p>{shot}<p>{e(pick["description"])}</p>'
                f'<a class="b on" href="/{pick["id"]}">{start}</a>')
    return (f'<!doctype html><title>VR</title>{STYLE}{banner()}<nav><a href="/workouts">workouts &amp; circuits</a></nav>'
            f'<div class=panes><div>{side}</div><div class=main>{main}</div></div>').encode()


def starting_page(app: str) -> bytes:
    e = html.escape
    if gave_up(app):
        log = ROOT / "app.log"
        tail = "".join(log.read_text(errors="replace").splitlines(keepends=True)[-40:]) if log.exists() else "(no app.log)"
        return (f'<!doctype html><title>{e(app)} didn\'t start</title>{STYLE}{banner()}{nav(app)}'
                f'<div class=warn>{e(app)} didn\'t start or kept stopping ({MAX_FAILS} tries); the end of app.log:</div>'
                f'<pre style="white-space:pre-wrap;font-size:13px">{e(tail)}</pre>'
                f'<a class="b on" href="/{e(app)}?retry=1">try again</a>').encode()
    since = time.monotonic() - launches.get(app, {}).get("t", time.monotonic())
    return (f'<!doctype html><meta http-equiv=refresh content=2><title>starting {e(app)}</title>{STYLE}'
            f'{banner()}<h2>starting {e(app)}… {since:.0f} s</h2>').encode()


def inject_nav(page: bytes, app: str) -> bytes:
    text = page.decode("utf-8", "replace")
    block = STYLE + banner() + nav(app)
    if "<body" in text:
        return re.sub(r"(<body[^>]*>)", lambda m: m.group(1) + block, text, count=1).encode()
    return (block + text).encode()


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def reply(self, status: int, ctype: str, body: bytes) -> None:
        self.send_response(status)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def proxy(self) -> bool:
        """Passes the app's response on as it arrives: /stream never ends."""
        length = int(self.headers.get("Content-Length") or 0)
        body = self.rfile.read(length) if length else None
        headers = {"Content-Type": self.headers["Content-Type"]} if self.headers.get("Content-Type") else {}
        try:
            c = http.client.HTTPConnection("127.0.0.1", APP_PORT, timeout=60)
            c.request(self.command, self.path, body=body, headers=headers)
            r = c.getresponse()
        except OSError:
            return False
        self.send_response(r.status)
        for key in ("Content-Type", "Content-Length", "Cache-Control"):
            if r.getheader(key):
                self.send_header(key, r.getheader(key))
        if not r.getheader("Content-Length"):
            self.send_header("Connection", "close")
            self.close_connection = True
        self.end_headers()
        try:
            while chunk := r.read1(65536):
                self.wfile.write(chunk)
                self.wfile.flush()
        except OSError:
            self.close_connection = True
        return True

    def handle_any(self) -> None:
        path = self.path.split("?")[0]
        if path == "/" and self.command == "GET":
            chosen = urllib.parse.parse_qs(urllib.parse.urlsplit(self.path).query).get("app", [None])[0]
            return self.reply(200, "text/html; charset=utf-8", index_page(chosen))
        if path == "/workouts":
            query = urllib.parse.parse_qs(urllib.parse.urlsplit(self.path).query)
            log = workouts.log_path(APP_PORT)
            page = workouts.page(workouts.read(log), datetime.date.today().isoformat(), list(circuits().values()),
                                 circuit_status(), query.get("msg", [""])[0], workouts.goal(log))
            return self.reply(200, "text/html; charset=utf-8",
                              f'<!doctype html><meta http-equiv=refresh content="10;url=/workouts"><title>workouts</title>'
                              f'{STYLE}{nav(None)}{page}'.encode())
        if path == "/week":
            # The headset's week (moor board, HUD, end card): the log plus the asking app's running session.
            q = {k: float(v[0]) for k, v in urllib.parse.parse_qs(urllib.parse.urlsplit(self.path).query).items()}
            log = workouts.log_path(APP_PORT)
            live = workouts.live_session(q.get("moderate", 0), q.get("vigorous", 0), q.get("kcal", 0))
            return self.reply(200, "application/json", json.dumps(
                workouts.week(workouts.read(log) + [live], datetime.date.today().isoformat(), workouts.goal(log))).encode())
        if path == "/workouts.json":
            sessions = workouts.read(workouts.log_path(APP_PORT))
            return self.reply(200, "application/json", json.dumps(
                {"days": workouts.per_day(sessions, datetime.date.today().isoformat()), "sessions": sessions[-50:]}).encode())
        if path == "/circuits.json":
            return self.reply(200, "application/json", json.dumps(
                {"circuits": [{"id": c.id, "name": c.name, "description": c.description, "minutes": c.minutes(),
                               "steps": [s.__dict__ for s in c.steps]} for c in circuits().values()],
                 "running": circuit_status()}).encode())
        if path.startswith("/circuit/"):
            return self.circuit_post(path.removeprefix("/circuit/"))
        if path == "/apps.json":
            return self.reply(200, "application/json", json.dumps({"apps": catalog(), "current": current_app()}).encode())
        shot = re.fullmatch(r"/shots/(\w+)\.jpg", path)
        if shot and shot.group(1) in apps() and (ROOT / "apps" / shot.group(1) / "screenshot.jpg").exists():
            return self.reply(200, "image/jpeg", (ROOT / "apps" / shot.group(1) / "screenshot.jpg").read_bytes())
        name = path.strip("/")
        # an app's own fetches can share a path with an app's name (control.html's /room): only page loads switch
        page_load = "text/html" in self.headers.get("Accept", "")
        if self.command == "GET" and path == "/" + name and name in apps() and page_load:
            if "retry=1" in self.path:
                retry(name)
            pick_app(name)
            if switching.is_set() or not app_answers():
                return self.reply(200, "text/html; charset=utf-8", starting_page(name))
            res = self.proxy_root()
            return self.reply(res[0], res[1], inject_nav(res[2], name)) if res else self.reply(
                200, "text/html; charset=utf-8", starting_page(name))
        if not self.proxy():
            self.reply(503, "application/json", json.dumps({"error": "no app running"}).encode())

    def circuit_post(self, command: str) -> None:
        """POST only, so a prefetch or a reload never switches the headset; a form gets the page back with the message,
        anything else (the HUD) JSON."""
        if self.command != "POST":
            return self.reply(405, "application/json", json.dumps({"error": "POST only"}).encode())
        query = urllib.parse.parse_qs(urllib.parse.urlsplit(self.path).query)
        ok, message = circuit_command(command, query.get("name", [""])[0])
        if "text/html" not in self.headers.get("Accept", ""):
            return self.reply(200, "application/json",
                              json.dumps({"ok": ok, "message": message, "running": circuit_status()}).encode())
        self.send_response(303)
        self.send_header("Location", "/workouts?" + urllib.parse.urlencode({"msg": message}))
        self.send_header("Content-Length", "0")
        self.end_headers()

    def proxy_root(self):
        try:
            c = http.client.HTTPConnection("127.0.0.1", APP_PORT, timeout=10)
            c.request("GET", "/")
            r = c.getresponse()
            return r.status, r.getheader("Content-Type", "text/html"), r.read()
        except OSError:
            return None

    do_GET = do_POST = do_PUT = do_DELETE = handle_any

    def log_message(self, *args) -> None:
        pass


def main() -> None:
    # The apps this hub launches send their HUD's circuit buttons and app switches here.
    os.environ["VR_HUB_URL"] = f"http://127.0.0.1:{HUB_PORT}"
    ThreadingHTTPServer(("0.0.0.0", HUB_PORT), Handler).serve_forever()


if __name__ == "__main__":
    main()
