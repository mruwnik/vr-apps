# beatshot

Rhythm shooter with a pistol in each hand (barrel along `pistol.ray`, trigger fires). You glide forward on a rail at
a constant speed, synced to the BPM. Targets appear in the front arc (within ±60°: 10 to 2 o'clock), step out from
cover, strafe or advance, and each one is where the map puts it on its beat. Either gun kills anything.

- Comfort: the rail never accelerates, the floor stays level, and the `rail` setting sets the speed in metres per
  beat (1.0 by default, 2 m/s at 120 bpm). At 0 you stand still and the obstacles come to you. Maps are made to work
  at any rail speed up to 1.5.

- Run: `./run.sh beatshot` (add `--xr-mode off` for headless), then both triggers held or `/act?key=game&v=start`. The page has the song,
  difficulty, no fail (on by default), rail speed, challenge (a target takes only the gun of its colour; off by default), enemy bolt
  speed and latency. Every trigger pull is logged to app.log as `shot l|r t=... {hit, kill, ...} from ... dir ...`.
- Score per kill, judged against the kill's own beat: the target's landing time (a heavy's second bullet: the beat
  after). 50 within 60 ms, 25 within 120 ms, else 10, so shooting a target early while it flies in scores 10.
  Multiplied by the combo (1 + streak/2, max 4), which consecutive 50-point kills build and any other kill, a
  wrong-gun bullet in challenge mode or an escape resets. `kill` and `hit` events carry `offset` (s, signed) and `timing`
  ("early"/"on"/"late"); the board and status show the last one ("late 80 ms"). Dodged bolt +1.
- Health 10. You lose 1 when a bolt hits you, when a bar or wall hits you, or when a target escapes, which happens
  `LINGER_BEATS` (2) beats after it lands, plus one beat per shot for a gunner. `no_fail` turns health off.
- Bullets are hitscan. The hit is judged at the trigger pull, because the rhythm score belongs to the pull and
  travel time would make far targets late and moving ones need leading. Aim assist: a ray within `ASSIST_DEG`
  (2.5°) of a target's hit shape hits it. Hands wobble a degree or two, and a drone at 15 m is only 2.7° wide. The
  ray takes the target it points at best. The visible bullet flies to the target's centre at `BULLET_SPEED` (70 m/s)
  and the kill shows when it arrives (`kill.at`).
- Files: `sim.gd` holds the geometry and scoring, `world.gd` the game state (no nodes, events in `world.happened`),
  `beatshot.gd` the scene, input, maps and routes, the rest the look (below).
- Headless instruments: `/world` (targets, obstacles, bolts, rail, travel), `/shoot?hand=l|r&yaw=&pitch=` or
  `/shoot?hand=r&at=next` (at the next target), `/head?x=&y=&z=` (`clear=1`).
- Run headless next to others: `VR_HTTP_PORT=8095 ./run.sh beatshot --xr-mode off`. Stop it with `fuser -k 8095/tcp`.
- Tests: `test_beatshot.gd` (godot test runner; a scripted perfect player clears every committed map without
  damage), `tools/test_beatshotflow.py`, `tools/test_beatshotmap.py`, `tools/test_addsong.py`.

## Look (Mesa)

A sunlit toy desert, flat-shaded and low-poly. Palette in `look.gd`: sand and terracotta for the world, teal (left)
and gold (right) for the player's guns, their bullets and the rings of the targets each gun must shoot, indigo and
magenta for everything that wants you dead (targets, bolts, obstacles' hazard edges). Every surface uses
`chunky.gdshader` (per-triangle normals, two light bands, a violet shadow side, rim).

- `stage.gd`: disc under the player (it rides the rail with them), a sand avenue lined with blocks and stepped
  beacons, dunes beyond, mesas and clouds on the horizon, the sky (`sky.gdshader`). Everything on the ground is one
  96 m tile, repeated and slid by `world.travel`. The beat lights the disc inlays and beacon slots and sends a ring
  out over the sand.
- `gun.gd`: the pistol. Its bore is the gameplay ray (`pistol.ray`, pinned by `test_look`), muzzle 0.2 m down it;
  recoil kicks it about the grip, the flash is a star in the hand's colour. No hand is drawn.
- `enemy.gd`: drone, gunner, heavy. Their armour is the world's hit shape (`test_look`). Telegraph: a magenta beam
  through the landing point that flashes as it appears and fades as it lands, and a ring in the gun's colour closing
  onto the target on its beat. A heavy's plates fly off at the first hit. Step-move targets hide behind a sandstone pillar at
  `th.cover`.
- `fx.gd`: bullets at `BULLET_SPEED` with a streak, misses kick up sand where they hit the floor, kills burst into
  shards with a ring and a score pop when the bullet arrives, the hurt flash.
- `view.gd`: draws the world and plays `world.happened`; warms every effect up at load; `/showcase` stands one of
  each target (left/right, one heavy cracked) and both guns (`fire=1`) in front of the stance for snapshots.
- Setting `graphics` (look group): low (no shadows, MSAA, sparks or muzzle light), medium (default: sun shadows to
  30 m, 2x MSAA), high (4x MSAA, two shadow splits, more shards and sparks). No glow: on sunlit sand it only hazes.
  GPU on a desktop window of 2448x2448, one view, mid-song with shooting: 0.7 / 1.0 / 1.1 ms (low/medium/high).

## Adding songs

One command adds a song to both rhythm games, from the repo root:

    tools/addsong.py ~/Music/some-song.mp3                 # slug from the file name
    tools/addsong.py song.flac --slug my-song --bpm 128 --offset 0.42 --force

It converts the audio to `songs/<slug>.ogg` and finds the beats, downbeats, onsets and energy curve
(`songs/<slug>.beats.json`, `tools/beats.py`). Then it writes the slash and beatshot maps for easy, normal and hard
and prints each map's flow check. A running game lists the song within 2 s. If the tempo or the first beat is wrong,
rerun with `--bpm`/`--offset --force`. `--game beatshot` (repeatable) limits it to one game. Existing maps are only
overwritten with `--force`, which protects hand edits.

Only the beatshot maps: `tools/beatshotmap.py <slug> [--difficulty easy|normal|hard]...`. Check a map:
`tools/beatshotflow.py apps/beatshot/maps/<slug>.json [--all]`. It exits 1 when the map does not validate, and
lists every flagged event with `--all`.

### How the generator lays out a song

The song is cut into 4-bar phrases on the downbeats. A phrase's mean energy, ranked within the song, makes it
rest (quieter than 12% of the loudest moment: no targets), calm, mid, loud or peak. The level sets the density:

| level | easy | normal | hard |
|-------|------|--------|------|
| calm  | every 4th beat | every 2nd beat | every 2nd beat |
| mid   | every 2nd beat | every beat | every beat |
| loud  | every beat | every beat, doubles | every beat + off-beat onsets, doubles |
| peak  | every beat | every beat + off-beat onsets, doubles | every half beat, doubles |

The level also sets the distance (calm 11–13 m, peak 7–9 m) and how targets move. Drones fly `in`, `rise`, `drop`,
`strafe` or `advance`. Gunners only appear from mid and walk: they `step` out of cover, `strafe` or `advance`.
Heavies appear from loud and `advance` or fly `in`. Most targets are moving while they're due (≥ 50%, tested).
Phrase patterns place the targets in the front arc: `pairs` (left/right mirrored), `ladder` (two columns climbing),
`sweep` (across and back) and `scatter`. Targets left of centre are the left hand's. Every target and move is checked
by the flow model before it is placed, and if no position nearby passes, the slot stays empty.

### Map format (`beatshot/3`)

`apps/beatshot/maps/<slug>.json` is normal, `<slug>.easy.json` and `<slug>.hard.json` the others. There is one phrase or
event per line, so a hand edit is a one-line diff. Times are song seconds and angles degrees.

    {"format": "beatshot/3", "slug": "groove-120", "difficulty": "normal", "bpm": 120.0,
    "phrases": [
     {"t": 16.0, "end": 24.0, "energy": 0.773, "level": "mid", "pattern": "sweep"}, ...],
    "events": [
     {"t": 17.0, "kind": "drone", "hand": "l", "az": -20.0, "el": 6.0, "dist": 10.2, "tele": 2.0, "move": "strafe-r"},
     {"t": 18.0, "kind": "gunner", "hand": "r", "az": 25.0, "el": -2.5, "dist": 9.4, "tele": 2.0, "move": "step-l", "shots": 1},
     {"t": 20.0, "kind": "bar", "y": 1.3},
     {"t": 52.0, "kind": "wall", "side": "l"}, ...]}

- The route is a straight rail along -Z. Its speed is the player's comfort setting, not part of the map, so a map
  plays the same at any speed.
- Position: where the target is relative to the player on its beat `t`. `az` is clockwise from forward (-Z), so the
  front arc is -60..60, and the validator allows -90..90. `el` is degrees above the horizontal at 1.5 m eye height
  (-30..60). `dist` is horizontal metres (4..20).
- Targets: `drone` (1 hit), `gunner` (1 hit; stands on the floor, chest at `el`; fires `shots` bolts at the head on
  the beats after it lands while alive) and `heavy` (2 hits; it gets the next beat to itself). `hand` `l`/`r` is the
  gun of its colour, which only matters in challenge mode. The generator uses it to alternate hands.
- `tele`: beats before `t` that the target appears. Between appearing and leaving (2 beats after `t`, plus a beat per
  gunner shot) it follows its `move` (numbers in `sim.gd`):
  - `in`: flies in from 8 m further out, then holds.
  - `rise` / `drop`: comes up from 3 m below or down from 4 m above, then holds.
  - `step-l` / `step-r`: waits behind cover 1.6 m to that side, steps out over the last 40% of `tele`, then holds.
  - `strafe-l` / `strafe-r`: moves 1.2 m/s toward that side the whole time.
  - `advance`: walks toward the player at 1 m/s the whole time.
  - Things that hold still in the level come toward you at the rail's speed.
- `bar` (duck under `y`) and `wall` (covers the `side` half; lean to the other side) come down the rail for 8 beats
  (at 4 m/s when the rail is off) and arrive at `t`.
- `phrases` are informational. The game ignores them, and the flow checker uses `energy` for its intensity measure.
- The game uses the map's `bpm` only to convert `tele` and obstacle timing. Scoring uses the target's `t`.

### Sensible: what the flow checker measures (`tools/beatshotflow.py`)

The limits per difficulty are in `LIMITS` (easy / normal / hard). A target is flagged for:

- `out of view`: anywhere outside ±45 / 55 / 60° of forward when it appears, lands or leaves, with the player
  standing still or on the fastest rail (things off to the side swing outward as you pass them).
- `too close`: nearer than 3 m when it leaves.
- `sweep`: the gun swings faster than 90 / 160 / 240°/s from the same hand's previous target. This is the
  angle between the landing aims over the time between them. A heavy's second bullet counts as a shot one beat
  after it lands.
- `rushed`: less than 0.5 / 0.3 / 0.2 s after the same hand's previous shot.
- `telegraph`: seen for less than 1.2 / 0.8 / 0.6 s before it lands.
- `crossed`: the hand reaches more than 10 / 20 / 30° past the middle to the other side.
- `stack`: within 8° of a target landing less than half a beat before it.
- `one-hand run`: more than 6 targets in a row for one hand.

The whole map reports `intensity`, which is the Pearson correlation of phrase energy with shots per beat. Generated
maps of the shipped songs score 0.71–0.91, and the tests require at least 0.7. It also reports `alternation` (the
share of consecutive targets that switch hands; tests: ≥ 0.5), `arc` (the az range used) and `moves`. Generated
maps have 0 flags. `tools/test_beatshotmap.py` checks this on a synthetic song at 70, 120 and 175 bpm and on every
committed map.

### Hand-tuning

Edit the JSON lines. Then run `tools/beatshotflow.py <map>` and keep it at 0 flags. The game rereads the map at
every play, and a new file shows up in the song list within 2 s. Things you can do:

- Move a target by changing `az`/`el`/`dist`. Change `move` or `tele` (bigger is easier) to change how it behaves.
- Make the tempo harder: add an event on an off-beat with `t` set to the onset time.
- Change `kind`. A `heavy` needs the hand free on the next beat. A `gunner`'s `shots` sets how long it shoots back.
- Regenerating with addsong or beatshotmap overwrites hand edits, and addsong only does so with `--force`. Keep
  hand-tuned maps committed.
