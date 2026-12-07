#!/usr/bin/env python3
"""Prints the pids of the live app's godot (tools/switch.py stops them): the one serving the app port, or any XR client
of our runtime (a second one would share the headset). Test instances (other VR_HTTP_PORT, --xr-mode off, or a private
Monado's XDG_RUNTIME_DIR) and test runs are left alone."""
import os
import re
import subprocess
from pathlib import Path

APP_PORT = 8081
RUNTIME_DIR = os.environ.get("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}")


def xr_off(argv: list[str]) -> bool:
    return any(a == "--xr-mode" and b == "off" for a, b in zip(argv, argv[1:]))


def is_live(argv: list[str], environ: dict, on_app_port: bool) -> bool:
    ours = environ.get("XDG_RUNTIME_DIR", RUNTIME_DIR) == RUNTIME_DIR
    return on_app_port or (not xr_off(argv) and ours) or environ.get("VR_HTTP_PORT") == str(APP_PORT)


def read(pid: str, name: str) -> list[str]:
    return Path(f"/proc/{pid}/{name}").read_bytes().decode(errors="replace").split("\0")


def port_pids(port: int) -> list[int]:
    out = subprocess.run(["ss", "-ltnHp", f"sport = :{port}"], capture_output=True, text=True).stdout
    return sorted({int(p) for p in re.findall(r"pid=(\d+)", out)})


def live_pids() -> list[int]:
    on_port = {str(p) for p in port_pids(APP_PORT)}
    found = []
    for pid in subprocess.run(["pgrep", "-x", "godot"], capture_output=True, text=True).stdout.split():
        try:
            environ = dict(kv.split("=", 1) for kv in read(pid, "environ") if "=" in kv)
            live = is_live(read(pid, "cmdline"), environ, pid in on_port)
        except OSError:
            continue
        if live:
            found.append(int(pid))
    return found


def main() -> None:
    for pid in live_pids():
        print(pid)


if __name__ == "__main__":
    main()
