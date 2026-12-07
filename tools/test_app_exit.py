import os
import resource
import subprocess
from pathlib import Path

import pytest

APPS = Path(__file__).resolve().parent.parent / "apps"


def no_core() -> None:
    resource.setrlimit(resource.RLIMIT_CORE, (0, 0))


# Background tasks left unjoined at exit made Godot free their lambdas twice (abort, core dump, seconds lost).
@pytest.mark.parametrize("app", ["woodcut", "siege", "soar", "rifle"])
def test_apps_with_background_tasks_exit_cleanly(app, tmp_path):
    env = {**os.environ, "XDG_DATA_HOME": str(tmp_path), "VR_HTTP_PORT": "8175"}
    out = subprocess.run(["godot", "--headless", "--path", str(APPS), f"res://{app}/{app}.tscn", "--xr-mode", "off",
                          "--quit-after", "30"], env=env, capture_output=True, text=True, timeout=120, preexec_fn=no_core)
    assert out.returncode == 0, out.stdout[-2000:] + out.stderr[-2000:]
