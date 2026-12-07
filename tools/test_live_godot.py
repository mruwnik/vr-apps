import pytest

import live_godot

LIVE = ["godot", "--path", "/srv/vr/apps", "res://slash/slash.tscn"]


# restart.sh stops the headset's app only: other agents' test instances and test runs are not its to kill.
@pytest.mark.parametrize("argv, environ, on_app_port, expected", [
    (LIVE, {}, True, True),
    (LIVE, {}, False, True),  # an XR client still starting, not yet listening
    (LIVE, {"XDG_RUNTIME_DIR": "/tmp/private-monado", "VR_HTTP_PORT": "8148"}, False, False),  # a test Monado's client
    (LIVE + ["--xr-mode", "off"], {"VR_HTTP_PORT": "8081"}, False, True),  # the hub's headless app, starting
    (LIVE + ["--xr-mode", "off"], {}, True, True),
    (LIVE + ["--xr-mode", "off", "--resolution", "640x360"], {"VR_HTTP_PORT": "8093"}, False, False),
    (["godot", "--headless", "--xr-mode", "off", "--path", "apps", "-s", "common/test_runner.gd"], {}, False, False),
])
def test_only_the_live_app_is_stopped(argv, environ, on_app_port, expected):
    assert live_godot.is_live(argv, environ, on_app_port) == expected
