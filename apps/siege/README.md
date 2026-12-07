# Siege volley

Catapults lob bombs at the player, who stands behind a five-segment wall and volleys them back with a bat.
One catapult at first, one more every `ramp_s` up to `catapults_max`, each at its own bearing and range.
`./run.sh siege`; panel on :8080.

- `sim.gd` (`SiegeSim`): pure functions. Drag-corrected lob solver; swept capsule-vs-sphere contact (samples a
  quarter of the contact radius apart, then bisected), reflection with e = 0.6 about the contact normal off the
  velocity of the bat's surface at the contact point (hand motion and turn, from the frame's two poses).
- `world.gd` (`SiegeWorld`): game state and rules, stepped with `step(dt, bat)`; no nodes, tested headless. Owns the
  ground (`ground_y`: wall-walk at 0, ditch with its moat surface, field at `field_y` with hills) that bombs land,
  roll and blow on and catapults stand on, and the stone that stops them (segments, battlements, rear wall, towers):
  returned bombs blow on it, unhit ones slide or drop down it.
- `bat.gd`: capsule (`bat_radius`, `bat_length`) on the wand's -Z from the ring, the raw wand pose (no filter, so no
  lag), drawn (`bat_look.gd`, an iron-banded club that is exactly the capsule from the ring out) at the pose the world stepped with. Physics ticks at 90 Hz.
- Logs `siege hit ...` and `siege miss bomb N, closest X m` (bat surface to bomb surface) to app.log.
- `view.gd` draws the world, visuals only: `scenery.gd` (castle wall-walk, 5 m over a moat in a dry ditch, towers,
  field that fades into the sky photo's ground, pines, enemy camp), `mangonel.gd` (one per catapult; its arm winds
  down between shots and swings through `LAUNCH_OFFSET` as `lob_in` reaches 0), `bomb.gd`, `fx.gd` (blasts, hit
  sparks, wall dust, wreck fires; compiled at load by `view.warm_up`), `look.gd` (materials: CC0 Poly Haven scans in
  `textures.json`, fetched by `tools/fetch_textures.py` into `assets/textures`), `atmosphere.gd` (`sky` photo
  from common/backgrounds.json, its sun, fog; `quality` low/medium/high: particles, MSAA 0/2x/4x, shadow splits
  1/2/4, glow on high).
- `siege.gd`: scoreboard, settings, routes.

Rules: +1 per hit, +10 per barrel, +50 per catapult. A returned bomb is armed and explodes on landing, catapult,
barrel or wall; a grounded bomb hit flat rolls (braked 4 m/s²) and blows where it stops; an unhit bomb explodes at
its fuse end, and any blast within 2 m of the player (and not down in the ditch) crumbles the nearest wall segment. Blasts (3 m) destroy
barrels, which explode 0.3 s later. Three blasts kill a catapult; it returns 5 s later at a new bearing and range
with one more barrel cluster (max 4). Lobs aim around a spot in front of the player (`scatter` times the catapult's
skill 0.6..1.5), flight time `flight` ± `flight_spread`, and a `wild` share lands 1.5..3.5 m off. Game over at no wall: score, best, time held, bombs returned and catapults wrecked, with kcal and time, on the results board above the prompt (`Results.finish_lines`).

The game waits (GameFlow): until the player bats a bomb back or holds both triggers, one catapult lobs a practice
bomb every 6 s whose blast harms nothing. Both triggers after game over start a new game; nothing moves while the
headset is untracked or the session unfocussed. A swing that misses by less than 0.5 m shows where it passed and the gap
("7 cm under"). The best score is kept in `user://siege_best.json`.

Routes: `/act?key=game&v=lob` (or `start`, `stop`), `/hit?vx=&vy=&vz=` (headless bat hit on the bomb nearest the player),
`/state` (score etc. under "app"), `/settings?key=value` (the schema in siege.gd).

Headless check next to a running app: `VR_HTTP_PORT=<free port> ./run.sh siege --xr-mode off`.
