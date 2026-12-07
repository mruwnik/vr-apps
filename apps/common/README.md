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
  Optional fields: `unit` (after a number, which shows as many decimals as its step), `note` (a line of help under
  the control), `names` (a choice's shown text), `hud: false` (page only), `hidden: true` (kept, shown nowhere), `shared`.
  A right/left hand choice defaults to `"dominant"` or `"off-hand"`: it follows the shared "dominant hand" (controls
  tab) until set in the app.
- Hooks to override: `apply_settings()` (on load and after every change), `act(key, value)` (an action button),
  `status() -> Dictionary` (flat, short values; shown as the page's app readout and under "app" in `/state`).
- Placement: `rig.spawn` (Transform3D) is where in the world the room's floor point under the wearer goes on `rig.recenter()`
  (menu button, page "recenter"; override with `rig.on_home`) or the room centre goes on `rig.home()`, facing its -Z.
  Put the world's floor at the spawn's y. `rig.recenter(at)` places the wearer at any other spot.
- Input (controls.gd): `rig.pressed(hand, a)` for `trigger_click`, `grab_click`, `menu`; `rig.axis(hand, a)` for `trigger`,
  `grab`; `rig.button(hand, a)` on presses; `rig.step(hand, dir)` (pad click or stick flick, 4-way, (0, 1) away from the
  wearer); `rig.move(hand)` to glide; `rig.pulse` for haptics. Never the XRController3D's own getters or raw paths. The hand
  nodes are a Vive wand's frame on every controller (README "Headsets and runtimes").
- Start and restart (game_flow.gd): a game has one shared gesture, both triggers held 0.6 s while it isn't playing (prompts say "hold both triggers to ...")
  (released first after game over, ignored while the HUD is open), and a prompt in front of the wearer saying so.
  `game = GameFlow.adopt(self, "play")` after declare; `GameFlow.action([extra options])` in the schema is the `game`
  action, options `start`/`restart`/`stop` (shown "stop game": it stops the game, not the app; a start closes the HUD); `act` passes to `game.act(key, value)`; connect `game.started`/`game.stopped` to the
  app's own start and stop; call `game.finish("GAME OVER  score 12")` at the end (the prompt adds "again"); merge
  `game.status()` into status(). States idle -> playing -> over -> playing; stop -> idle. Where both triggers are the
  play itself (climbing), set `game.by_triggers = false` and `game.how = "swing at the sign to"` and call
  `game.start()` on the app's own gesture. Apps whose first move is the play itself start playing at load (woodcut's
  first chop, archery's first arrow, rifle's start gong, paddle, swim, lull): a trigger gate there would only add a
  step. In every app the tree is paused while the HUD is open
  (`App.pause_for(reason, on)`, also GameFlow's count-in; paused while any reason holds; rig, HUD, page,
  hands, arms and workout run on; `pause_with_hud = false` before declare where the HUD tunes a live world: van,
  room; `/state` lists the reasons as `paused`). In a game, closing the HUD mid-play counts 3 beats on the prompt before play resumes (rhythm
  games set `game.beat_s` from the song's tempo, and `game.count_start = true` counts the start in too; Music's clock
  stands still while paused), and a trigger pointing at the HUD is released for
  the app (`rig.pressed`; the HUD reads it raw). Never tell the wearer to use "the page": they can't see it.
- Cue sounds (sfx.gd): `app.sfx.play(cue[, at])`, cues made in code: tick, go, up (a break ends), down (a break
  starts, a game ends), success, fail, threat (positional with `at`). One shared "cue sounds" volume in the HUD's general
  tab (0 = off). GameFlow plays go, the count-in ticks and the end (`game.finish(text, "success")` for a new best).
- How-to card (howto_card.gd): `HowToCard.new(text)` beside the board, `HowToCard.SETTING` in the schema, `visible`
  from `settings.values.howto`, cleared at the first success; the HUD toggle brings it back. Best scores: `Best.of/offer`
  (best.gd), by key in `user://<app>_best.json`.
- Results board (results.gd), rhythm games: `results = Results.adopt(self, game)` after GameFlow.adopt; at the song's
  end `results.finish({headline, slug, song, difficulty, score, timings: {on, early, late}, misses, max_combo, seconds})`
  instead of `game.finish`. It ends the game and shows, on a plate above the prompt, the song, score with NEW BEST or
  the best for `slug:difficulty`, accuracy, the timing counts, max combo, FULL COMBO, and the kcal since the start.
  Optional `full_combo` overrides its misses == 0 default; optional `note` (advice) is the board's last line.
  With `failed` or under 70% accuracy it adds "tough going? try easy" ("try no fail" on a failed easy run).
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
- Workout (workout.gd, effort.gd), every app: declare adds it. It estimates METs and kcal from the head and wands
  (model, constants and the Compendium/ACSM sources in effort.gd: arm speed relative to the head, capped near sparring,
  walking speed, and head rise rate, each through a backlash filter so jitter and walking bob count for nothing). Zones:
  idle < 1.5, light < 3, moderate < 6, vigorous; "active" means moderate and up (the 150 min/week guideline). The left
  wand shows zone (in its colour), session kcal and time, during a circuit the circuit's so far (`workout_readout`,
  shared). A session goes to
  `user://workouts.jsonl` when the app ends if it had 30 s or more out of idle (`{app, start, duration_s, active_s,
  light_s, kcal, active_kcal, avg_met, peak_met, zones, weight_kg, [counts, hr_avg, hr_peak, circuit, circuit_run,
  step]}`; a crashed app's checkpoint is logged by the next). The HUD's workout tab (HudPanel.custom) shows now, today,
  this week against the goal (WHO: moderate minutes plus vigorous ones twice, Monday on; the shared `week_goal`, 150; also on the moor's board, the circuit's end card and /workouts; computed once, in tools/workouts.py, and served by the hub's `/week?moderate=&vigorous=&kcal=` with the asking app's running session; no hub, no line) with the streak, the circuits (Start) or the running one (skip, stop), the readout
  toggle and body weight (`weight_kg` in body.json, also under general). Apps that know better report it:
  `workout.count("punch")` (counts per kind, in /workout and the log) and `workout.met_hint(met)` every second or so (blend with `workout.motion_met()`, the motion model alone, kept under a hint)
  while the app's own estimate holds (a rowing machine's watts: MET ≈ 1.3 + watts / 0.25 / (1.17 * kg)); it replaces the
  motion estimate for 2 s. Hint only what motion can't see, send `maxf(workout.motion_met(), yours)`, and cap it at the
  real activity's value without the load VR takes away: about 6 for unloaded arm work (drums, swim, icefall: you stand on
  the floor), about 8.5 only where hips and legs really work (pads); no hint where the app knows no more than motion. A
  crouch held below a known standing height is leg work motion can't see: add `Effort.crouch_hold(depth_m)` to
  `motion_met()` (weave, from its stance).
  Routes: `/workout` (live, per-term `parts`, session, last 20 logged), `/workout/hr?bpm=`
  (heart-rate hook: `some-strap-reader | tools/hr.py [port]`, no BLE reader yet), `/workout/circuit` and
  `/workout/go` and `/workout/split` (the circuit runner). `/state` carries `workout` (zone, met, kcal, minutes).
- Circuits: `common/circuits/<id>.json`, `{"name", "description", "steps": [{"app", "minutes", "rest_s", "settings":
  {key: value}, "act": [[key, value]]}]}` (format and runner in tools/circuit.py). Each step: switch, settings (for the
  step only: the wearer's own come back after it), actions, then `/workout/go` starts the app's game (GameFlow
  `count_in_start()`: three beats, then play) and the step's minutes count from play. A game over mid-step replays
  after 5 s of results, but a rhythm game (one with a Music) starts no song in the step's last minute, and a song in
  play at the end plays out (up to a minute more). The break, in the same app, stops a game still in play and quiets
  the prompt ("break 0:25 · next: siege"); a skip goes straight to the next app. The app logs each step
  (`/workout/split`, however short). The end logs a `{"type": "circuit"}` summary and shows a card (name, time, kcal,
  a line a step), then goes back to the moor after 20 s or on both triggers. Picking another app (hub or HUD) stops
  the circuit there ("workout stopped"). The hub runs one at a time: POST `/circuit/start?name=<id>`,
  `/circuit/skip`, `/circuit/stop` (a form gets the page and a message back, anything else JSON), `/circuits.json`,
  `/workouts` (history, goal, circuits). Without the hub: `tools/circuit.py <id> --port 8179 --scale 0.1 -- --xr-mode off`.
  Test instances: run.sh gives them their own user:// and no hub (`VR_HUB_URL` empty; a test hub passes its own), and a
  switch on any port but 8081 stops only that port's app, so a test hub (`VR_HUB_PORT=8175 VR_HUB_APP_PORT=8179
  VR_HUB_ARGS="--xr-mode off"`) never touches the headset.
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

