#!/usr/bin/env python3
"""Launcher hub: / lists apps, /<app> starts it and shows its page, everything else is proxied to the running app."""
import html
import http.client
import json
import os
import re
import shlex
import subprocess
import threading
import urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

import switch

ROOT = Path(os.environ.get("VR_ROOT", Path(__file__).resolve().parent.parent))
HUB_PORT = int(os.environ.get("VR_HUB_PORT", 8080))
APP_PORT = int(os.environ.get("VR_HUB_APP_PORT", 8081))
EXTRA_ARGS = shlex.split(os.environ.get("VR_HUB_ARGS", ""))
HEADLESS = "--xr-mode" in EXTRA_ARGS and "off" in EXTRA_ARGS

lock = threading.Lock()
running: dict = {"app": None, "pgid": None}
switching = threading.Event()

STYLE = """<style>
body{background:#111;color:#eee;font-family:sans-serif;margin:0;padding:12px}
a.b{display:block;background:#222;color:#eee;padding:22px;margin:10px 0;border-radius:12px;text-decoration:none;font-size:24px}
a.b.on{background:#1d4d2b}
nav{display:flex;gap:8px;flex-wrap:wrap;margin-bottom:10px}
nav a{background:#222;color:#eee;padding:14px 18px;border-radius:10px;text-decoration:none;font-size:18px}
nav a.on{background:#1d4d2b}
.warn{background:#6b4a00;padding:14px;border-radius:10px;margin:10px 0}
.panes{display:grid;grid-template-columns:minmax(110px,30%) 1fr;gap:14px;align-items:start}
.panes a.b{padding:14px;margin:0 0 8px;font-size:20px}
.main img{width:100%;border-radius:10px}
.main p{color:#bbb;font-size:18px}
</style><meta name=viewport content="width=device-width,initial-scale=1">"""


def apps() -> list[str]:
    return sorted(p.parent.name for p in (ROOT / "apps").glob("*/*.tscn") if p.stem == p.parent.name)


def catalog() -> list[dict]:
    """Each app's apps/<id>/app.json (name, summary, description) and screenshot.jpg: what both app selectors show."""
    def entry(app: str) -> dict:
        d = ROOT / "apps" / app
        info = json.loads((d / "app.json").read_text()) if (d / "app.json").exists() else {}
        return {"id": app, "name": info.get("name", app), "summary": info.get("summary", ""),
                "description": info.get("description", ""),
                "screenshot": f"/shots/{app}.jpg" if (d / "screenshot.jpg").exists() else None}
    return [entry(a) for a in apps()]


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


def port_pids(port: int) -> list[int]:
    out = subprocess.run(["ss", "-ltnHp", f"sport = :{port}"], capture_output=True, text=True).stdout
    return [int(m) for m in re.findall(r"pid=(\d+)", out)]


def app_answers() -> bool:
    try:
        c = http.client.HTTPConnection("127.0.0.1", APP_PORT, timeout=2)
        c.request("GET", "/state")
        c.getresponse().read()
        return True
    except OSError:
        return False


def launch_command(app: str) -> list[str]:
    if not HEADLESS:
        return [str(ROOT / "run.sh"), app, *EXTRA_ARGS]
    # run.sh sources env.sh, which sets XR_RUNTIME_JSON; headless must not see it
    script = (f'source {ROOT}/env.sh; unset XR_RUNTIME_JSON; {ROOT}/tools/rotate-log.sh {ROOT}/app.log; '
              f'godot --path {ROOT}/apps res://{app}/{app}.tscn "$@" 2>&1 | tee {ROOT}/app.log')
    return ["bash", "-c", script, "godot", *EXTRA_ARGS]


def run_switch(app: str) -> None:
    try:
        r = switch.switch(app, launch_command(app), APP_PORT, xr=not HEADLESS)
        running.update(app=app, pgid=r["pid"])
    finally:
        switching.clear()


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
        switching.set()
        threading.Thread(target=run_switch, args=(app,), daemon=True).start()


def nav(current: str | None) -> str:
    links = "".join(f'<a href="/{a}"{" class=on" if a == current else ""}>{a}</a>' for a in apps())
    return f'<nav><a href="/">hub</a>{links}</nav>'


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
    side = "".join(f'<a class="b{" on" if pick and a["id"] == pick["id"] else ""}" href="/?app={a["id"]}">'
                   f'{html.escape(a["name"])}{" ▸" if a["id"] == cur else ""}</a>' for a in apps_)
    main = ""
    if pick:
        e = html.escape
        shot = f'<img src="{pick["screenshot"]}" alt="">' if pick["screenshot"] else ""
        start = "running: open its page" if pick["id"] == cur else "Start"
        main = (f'<h2>{e(pick["name"])}</h2><p>{e(pick["summary"])}</p>{shot}<p>{e(pick["description"])}</p>'
                f'<a class="b on" href="/{pick["id"]}">{start}</a>')
    return (f'<!doctype html><title>VR</title>{STYLE}{banner()}'
            f'<div class=panes><div>{side}</div><div class=main>{main}</div></div>').encode()


def starting_page(app: str) -> bytes:
    return (f'<!doctype html><meta http-equiv=refresh content=2><title>starting {app}</title>{STYLE}'
            f'{banner()}<h2>starting {html.escape(app)}…</h2>').encode()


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
        if path == "/apps.json":
            return self.reply(200, "application/json", json.dumps({"apps": catalog(), "current": current_app()}).encode())
        shot = re.fullmatch(r"/shots/(\w+)\.jpg", path)
        if shot and shot.group(1) in apps() and (ROOT / "apps" / shot.group(1) / "screenshot.jpg").exists():
            return self.reply(200, "image/jpeg", (ROOT / "apps" / shot.group(1) / "screenshot.jpg").read_bytes())
        name = path.strip("/")
        if self.command == "GET" and path == "/" + name and name in apps():
            ensure_running(name)
            if switching.is_set() or not app_answers():
                return self.reply(200, "text/html; charset=utf-8", starting_page(name))
            res = self.proxy_root()
            return self.reply(res[0], res[1], inject_nav(res[2], name)) if res else self.reply(
                200, "text/html; charset=utf-8", starting_page(name))
        if not self.proxy():
            self.reply(503, "application/json", json.dumps({"error": "no app running"}).encode())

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
    ThreadingHTTPServer(("0.0.0.0", HUB_PORT), Handler).serve_forever()


if __name__ == "__main__":
    main()
