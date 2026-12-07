# vr

Room-scale VR apps for an HTC Vive Pro 2 on Linux, with no SteamVR at runtime: Monado as the OpenXR runtime,
Godot 4 for the apps, a small web hub to switch between them, and headless tooling (a scripted "puppet" player,
recordings, snapshot rendering) so apps can be developed and tested without wearing the headset.

## Hardware and software

- HTC Vive Pro 2, two lighthouse base stations, two Vive wands. Other headsets and controllers: see
  "Headsets and runtimes" below.
- Linux with a GPU that does Vulkan direct mode (developed on Arch, NVIDIA RTX 3070 with the open kernel modules, KDE Plasma
  on Wayland).
- [Monado](https://gitlab.freedesktop.org/monado/monado) built from git (the 25.1 release's `steamvr_lh` driver
  segfaults against current SteamVR).
- Tracking through Monado's `steamvr_lh` driver, which loads SteamVR's own lighthouse driver: Steam and SteamVR
  must be installed, but SteamVR is never run. [libsurvive](https://github.com/collabora/libsurvive) works as a
  fallback with worse tracking; see `docs/troubleshooting.md`.
- [Godot](https://godotengine.org) 4.7 (`godot` on `PATH`).
- Python 3.11+ for `tools/` (hub, beat analysis, map generators); `ffmpeg` for `tools/beats.py`.

## Setup

1. udev: install `71-vive-pro2.rules` into `/etc/udev/rules.d/` (Pro 2 ids missing from xr-hardware 1.1.2), plus
   the [xr-hardware](https://gitlab.freedesktop.org/monado/utilities/xr-hardware) rules.
2. Monado: build from git with the `steamvr_lh` driver (`patches/README.md`), then point `MONADO_BUILD` at the build directory
   (default `~/aur/monado-src/build`). `monado.sh` runs `monado-service` from there with the Pro 2 settings
   (IPD, brightness 0.25: the Pro 2 overheats at full brightness).
3. Room: start the `room` app (hub: "room setup", or `./restart.sh room`). Buttons float in front of you: point a
   wand at Floor, Boundary, Forward or Obstacles and pull the trigger, then do what the line above them says (touch
   the floor twice; touch the floor at each corner and then the first again; face forward and pull; trace a desk
   edge). Any order, redo any time, the grip undoes; Save or Done writes the room. It writes `~/.config/vr/room.json` (`$XDG_CONFIG_HOME`), which every app reads
   at start: the floor at y 0, the room centre at the origin, a grid that fades in near the boundary. It is measured
   in the runtime's own tracking space, so redo it if that moves (lighthouse universe re-solved, guardian reset).
   Without it apps use the runtime's floor and centre, and its play area if it reports one. A SteamVR room
   (`chaperone_info.vrchap`, its drawn walls) can be imported from the room app's page instead. Monado's steamvr_lh
   still applies that file's standing pose when it exists, so after changing or deleting it, redo the room setup.
4. `env.sh` holds the display session variables for launching from ssh (Wayland socket, `DISPLAY`, newest
   `xauth_*`); edit `WAYLAND_DISPLAY` and `DISPLAY` to match your session.
5. Python tools: `python -m venv .venv && .venv/bin/pip install -r tools/requirements.txt`.
6. Media: `tools/fetch_backgrounds.py` (panoramas, 1.3 GB) and `tools/fetch_textures.py` (textures, 90 MB) download
   CC0 files from Poly Haven into `assets/`; apps and tests expect them. Songs for the rhythm apps: `tools/groove.py` synthesises the one the shipped maps
   are for (`groove-120`); for your own, `tools/addsong.py <audio file>` adds it to slash and beatshot
   (apps/beatshot/README.md, "Adding songs").
7. Import the Godot project once: `godot --headless --path apps --import`.

## Running

Headset, base stations and controllers must be on before Monado starts (no hotplug).

- `./restart.sh [app]`: switches to the app (default `moor`): the live app quits, then the next starts; Monado keeps
  running (and is started if it isn't). `./restart.sh --full [app]` restarts Monado too, e.g. after switching a
  device on late. Each switch is logged in `switch.log` (how the old app stopped, how long the new one took).
- `./run.sh <app> [godot args]`: starts one app against a running Monado; `./run.sh <app> --xr-mode off` runs
  without the headset. Each app serves a control page on `:8081` (`VR_HTTP_PORT` for test instances, which get
  their own copy of `user://`).
- `tools/hub.py`: web hub on `:8080` that lists the apps, switches between them, and proxies to the running app
  (`tools/vr-hub.service` runs it as a systemd user unit; edit its two paths to where the repo lives). In the headset, the wand menu button opens a HUD
  with the same app list and settings.

## Headsets and runtimes

Apps never name a controller. They read the rig's semantic actions (`trigger`, `trigger_click`, `grab`, `grab_click`,
`menu`), a 4-way `step` and a glide vector `move` (`apps/common/controls.gd`). Everything an app holds (bat, blade, bow,
pistol, hands) is modelled in a Vive wand's frame; other controllers hold a virtual wand in their OpenXR grip pose.

| controller | interaction profile | status | step / glide | menu (hold: recenter) |
|---|---|---|---|---|
| Vive wands | htc/vive_controller | in daily use (Monado + steamvr_lh) | trackpad click / held | menu or system |
| Valve Index | valve/index_controller | bound, untested | thumbstick flick, or a firm trackpad press | B |
| Quest / Rift Touch (WiVRn, ALVR) | oculus/touch_controller | bound, untested | thumbstick flick | left menu, right B |
| WMR | microsoft/motion_controller | bound, untested | trackpad click or thumbstick flick | menu |
| HP Reverb G2 | hp/mixed_reality_controller | bound, untested | thumbstick flick | menu |
| anything else | khr/simple_controller | bound, untested | none | menu (select = trigger) |

A flick is the stick pushed past 80% and back under 30% before the next step (every app's "controls" tab, shared
between apps). Physics ticks at the display's refresh rate once the session starts, clamped to 72-144 Hz (90 Hz if the
runtime does not report one).

Runtime: `env.sh` reads an optional, untracked `local.env`. With `VR_RUNTIME=monado` (the default), `monado.sh` and
`restart.sh` run Monado from `MONADO_BUILD`. With `VR_RUNTIME=system`, the OpenXR loader's `active_runtime.json` picks the
runtime (WiVRn, SteamVR, ...), and `restart.sh` never touches the runtime. Also set `VR_RUNTIME_SERVICE=<process name>`
(e.g. `wivrn-server`) so the hub can tell whether the runtime is up. Room setup (the `room` app) uses only standard
OpenXR, so it should work on any runtime; it has been tested only with Monado.

## Apps

All apps are one Godot project in `apps/`, each in `apps/<app>/<app>.tscn`, on the shared framework in
`apps/common/` (see its README for writing an app and testing headless). The table is generated from each app's
`app.json` by `tools/app_table.py`.

<!-- apps -->
| app | what |
|---|---|
| [Beatshot](apps/beatshot/) | Rhythm shooter on a rail: targets land in front of you on the beat |
| [Drum Circle](apps/drums/) | Rhythm drumming workout: big drums all round you, low, high and to the sides, played with the wands as sticks |
| [Ghosts](apps/ghosts/) | Club and lantern: parry ghosts, then banish them |
| [Icefall](apps/icefall/) | Climb frozen waterfalls with two ice axes: pull-downs and squats, four routes against par |
| [Paddle](apps/paddle/) | Kayak or canoe with the wands as your paddle: buoy intervals, a river, your ghost |
| [Pad Work](apps/pads/) | Boxing pad work on the beat: a coach calls combos, you punch the mitts and slip the swings |
| [Siege](apps/siege/) | Bat catapult bombs back at the catapults from a castle wall |
| [Signs](apps/signs/) | Draw spell signs in the air to fight off enemies |
| [Slash](apps/slash/) | Rhythm melee: cut blocks along their arrows with two blades |
| [Swim](apps/swim/) | Swim lengths or explore a reef, your arms as the strokes |
| [Weave](apps/weave/) | Rhythm shooter on a rail: weave through glowing bullets on the beat and shoot back |
| [Woodcut](apps/woodcut/) | Fell a tree with an axe, then split the rounds |
| [Archery](apps/archery/) | Target archery on a daylit lane with physically modelled bows |
| [Lull](apps/lull/) | Time moves only as fast as you do: still, the world all but stops. |
| [Rifle Range](apps/rifle/) | A rimfire rifle at an outdoor range: steel plates, a running target, trap, crossers and springing teal |
| [Moor](apps/moor/) | Night moor with base stations drawn as lighthouses |
| [Soar](apps/soar/) | Fly as an Andean condor over a mountain ridge, arms as wings |
| [Room setup](apps/room/) | Floor, boundary, forward and furniture, with buttons in the air. |
| [Van](apps/van/) | A camper van conversion at 1:1, sized, toggled and clash-checked |
<!-- /apps -->

## Tests

```
godot --headless --xr-mode off --path apps -s common/test_runner.gd
.venv/bin/python -m pytest tools
```

## Layout

- `apps/`: the Godot project (`common/` framework, one folder per app).
- `tools/`: hub, log rotation, beat analysis and map generators, asset fetchers.
- `patches/`: how Monado (and libsurvive, the fallback) are built.
- `*.sh`: launch scripts; `docs/troubleshooting.md`: rules of thumb and the tracking failure map.
- Not in git: `assets/` (fetched media), `songs/`, `snapshots/` (rendered review images), logs.

## Licence

Code: MIT (`LICENSE`). Third-party assets and data: `ASSETS.md`.
