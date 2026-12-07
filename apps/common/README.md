# common: the app framework

Every app in `apps/` is built on these files. Run the tests with
`godot --headless --xr-mode off --path apps -s common/test_runner.gd` (each `test_*.gd` anywhere under apps/).

## Writing an app

The app selectors (the HUD's apps tab, the hub's page and the page's apps tab) list every `apps/<id>/<id>.tscn` with its
`apps/<id>/app.json` (`{"name", "summary": one line, "description": 2-4 sentences}`) and `apps/<id>/screenshot.jpg`
(960x540, 100-200 KB, a representative /snap, not the spawn view).

Room space is the baseline: floor at y=0, room centre at the origin, -Z forward. The room file (`Room.path()`:
`$VR_ROOM`, else `~/.config/vr/room.json`; format in room.gd) says where those are in the runtime's stage space, and the
rig composes it into the XR origin (`Room.home`, `Room.recenter`), so `rig.origin.transform` is not the identity and
tracked nodes' local poses are stage space. Apps never calibrate floor or height. `rig.chaperone` (chaperone.gd) draws
the boundary and obstacles as a grid that fades in near the head and hands; without a boundary it uses the runtime's
play area. The room app (apps/room) writes the file; SteamVR's files (steamvr.gd) are only an optional import and
moor's lighthouse positions. Test instances (`run.sh` on another port) get their own copy of the room file.

An app is `apps/<app>/<app>.tscn`, root `extends App` (common/app.gd), with children `Rig` (instance of common/rig.tscn,
`environment` set) and `Http` (common/http.gd, `rig` = ../Rig). Then:
- `_ready()`: call `super()` first; then `declare(schema)`. `rig`, `http`, `settings` are ready to use.
- Schema: an Array of entries `{"key", "type", "default", "label", "group", ...}`; type `float`/`int` (+ `min`, `max`, `step`),
  `bool`, `choice` (+ `options`), `action` (+ `options`, no value: buttons). Values (`settings.values`) persist in
  `user://<app>.json`, are set by `GET /settings?key=value`, and the page renders controls for them; nothing to write in HTML.
- Hooks to override: `apply_settings()` (on load and after every change), `act(key, value)` (an action button),
  `status() -> Dictionary` (flat, short values; shown as the page's app readout and under "app" in `/state`).
- Placement: `rig.spawn` (Transform3D) is where in the world the room's floor point under the wearer goes on `rig.recenter()`
  (menu button, page "recenter"; override with `rig.on_home`) or the room centre goes on `rig.home()`, facing its -Z.
  Put the world's floor at the spawn's y. `rig.recenter(at)` places the wearer at any other spot.
- Input (controls.gd): `rig.pressed(hand, a)` for `trigger_click`, `grab_click`, `menu`; `rig.axis(hand, a)` for `trigger`,
  `grab`; `rig.button(hand, a)` on presses; `rig.step(hand, dir)` (pad click or stick flick, 4-way, (0, 1) away from the
  wearer); `rig.move(hand)` to glide; `rig.pulse` for haptics. Never the XRController3D's own getters or raw paths. The hand
  nodes are a Vive wand's frame on every controller (README "Headsets and runtimes").
- Pistols: hang the gun at `PistolPose.frame(settings.values.pistol_grip_deg)` under the hand node and fire along its -Z.
  The wand's handle is the grip and the barrel stands at the grip angle to it (default 108°; shared "controls" setting).
  Firing along the wand's own -Z is a rifle or torch hold.
- Photo backgrounds: `Backgrounds.new(environment, sun, procedural_nodes, ground_y, eye)`, add `Backgrounds.setting()` to the
  schema and call `select(value)` in apply_settings (van does). Manifest common/backgrounds.json, files `tools/fetch_backgrounds.py`.
- HUD (hud.gd, hud_panel.gd): built by declare from the same schema. Entry field `tab` (default "settings") picks its
  HUD tab after the fixed "apps" and "general"; a tab with more than 2 groups and more than 8 entries lists its groups
  beside the selected group's settings (page and HUD alike, Settings.layout). Controllers: menu opens/closes it (held 0.8 s it recenters instead; every press is logged as `button <side> <name>`), point, trigger clicks and drags, the ✥
  strip moves the panel. A trigger at the HUD is no grab (hands.gd `gate`). Headless: `/hud?open=1&x=&y=&z=&yaw=`,
  `tab=`, `group=` (index), `click=x,y` (pixels of 1280x960), then `/snap` with the same pose.
- Body (body.gd), every app: declare adds hands.gd hands (unless the app built its own) and arms, two-bone analytic IK
  from shoulders below/behind the head (smoothed yaw only) to the wrists. Measurements are the wearer's, in
  user://body.json, set by "calibrate body" (general tab, page and HUD: 3 s countdown, 3 s T-pose). Visual only.
  Wands may be held in either hand: `body.wand(side)` is the one in that hand (decided with the hands low and apart,
  signal `regrip`); apps with their own hand models put a node at each wrist in `body.wrists[side]` (archery).
  Headless: `/body` (`?key=value` changes), `/body/calibrate`, `/body/pose?head=x,y,z&left=..&right=..`.
- Extra HTML: `http.panel = "res://<app>/panel.html"` is appended after the generated controls. Extra routes:
  `http.route(path, func(q: Dictionary) -> Variant, mime)`.
Page (`/`, also behind the hub's `/<app>`): generic section (readout, recenter/home, brightness, room), live view, app section.
Routes every app has: `/state /settings /act?key=&v= /recenter /home /bright?v= /room
/stream` (MJPEG of the spectator, 24 Hz while watched) `/snap /frame.jpg /clip /perf` (fps, GPU ms, stream fps) `/eye` (in XR the left eye re-rendered by the spectator with the headset's view and projection, not the swapchain image; otherwise the spectator) `/trackers /jitter`
`/quit` (ends the OpenXR session and instance, then exits; app switches use it), `session` in /state (the OpenXR
session state; a switch is done at "focussed") and the puppet's. Reference: apps/van. Settings tests: common/test_settings.gd.


## Testing without the headset

`common/puppet.gd` lets an agent play the apps headless (`--xr-mode off`; add `--resolution 640x360` and source `env.sh` minus
`XR_RUNTIME_JSON` when you want `/clip` or `/snap` to render). Apps read controllers through `rig.axis/pressed/pulse/tracking`, never the
XRController3D, so the puppet can stand in. Routes on the app's port:
- `/puppet?on=1` starts a humanly limited player (`reaction=0.25 speed=6 accel=60 aim=1.5 pos=5 lean=0.4 duck=0.5 arm=1.2 seed=`), `on=0` stops it.
  Apps steer it with `puppet_cues(p: Puppet)` (siege: `siege/cues.gd`, archery: `archery/cues.gd`); new apps add their own.
- `/record?s=10&name=x` writes `user://rec/x.csv` per physics frame (works with the headset on, to capture a real session); `/recordings` lists.
  `/replay?name=x&speed=1&loop=1` drives the rig from it, `/replay?off=1` stops.
- `/clip?s=8&fps=2[&x=&y=&z=&yaw=&pitch=]` returns one JPEG contact sheet of spectator frames, 4 per row, in time order.
`user://` is shared by every app on the machine (settings saved by `/settings` persist; `run.sh` gives instances on other ports their own copy), so restore what you change.

