# weave

Rhythm shooter on a rail where dodging is the dance. A pistol in each hand (PistolPose, either gun kills anything).
Enemies land in the front arc (within about ±50°) on the beat and fire slow ember bullets (about 3 to 5.5 m/s) that
arrive on later beats. Lean, duck and weave out of their way, under bars and round walls, and shoot back on the beat.

- Run: `./run.sh weave` (headless: `VR_HTTP_PORT=8471 ./run.sh weave --xr-mode off`, stop with `fuser -k 8471/tcp`),
  then `/act?key=game&v=start` or both triggers held. Stand where you want to play when the song starts: that
  head position is the stance, and every bullet, bar and wall is placed relative to it.
- Settings: song, difficulty (easy, normal, hard), `no_fail` (on by default: an empty shield never ends the song),
  rail speed (metres per beat, 0 to stand still; scenery only, since enemies ride along with you and bullets are
  timed in your frame), latency, graphics.
- Scoring: a kill scores 50 within 60 ms of a beat, 25 within 120 ms, else 10 (common/beat_judge.gd), times the
  combo (1 + streak/2, at most 4). A streak is consecutive on-beat kills. Any other kill, a shot that hits nothing, a
  hit on you, or an enemy that leaves alive breaks it. A bullet shot out of the air scores 20 times the combo and
  keeps the streak. A dodged bullet (passing within 0.6 m) scores 5, a close one (within 0.35 m) 10. The board shows
  dodges; the results add hits taken and shots on target (hits over shots fired), apart from the results' accuracy
  (kills over enemies).
- Damage: a bullet that touches the head, or a bar or wall it does not clear, costs one of 5 shield chunks. The
  shield grows back one chunk every 4 s without a hit. With `no_fail` off, an empty shield ends the song. Misses and
  escapes cost only score.
- Head hits use the headset position. Bullets: a ball of HEAD_R (0.11 m) round the eye, swept against the bullet's
  path each frame, plus the bullet's own 0.07 m. Obstacles: the crown is 0.12 m above the eye and the sides 0.1 m out.
- Shooting is hitscan at the pull. The ray takes the nearest thing it hits: an enemy (with 2.5° aim assist) or a
  bullet more than 0.3 s out of its enemy, within 0.2 m. A shot at an enemy on the beat it fires kills the enemy,
  not the bullet just leaving it. Kills are judged against the nearest beat of the song.
- Headless instruments: `/world`, `/shoot?hand=l|r&yaw=&pitch=` or `&at=next` (nearest enemy) / `&at=bullet`,
  `/head?x=&y=&z=` (`clear=1`), `/showcase?on=1[&fire=1]`, and the puppet: `/puppet?on=1&lean=0.5&duck=0.6` plays
  the song. Its head follows `dodger.gd` (it learns of each bullet 0.3 s after it is fired and plans through the
  threats it knows of in the next 2 s), and its guns take turns shooting the next enemy up on the beat.
- Files: `sim.gd` holds the geometry (same numbers as `tools/weaveflow.py`), `world.gd` the game state and events,
  `dodger.gd` the head planner, `cues.gd` the puppet, `weave.gd` the scene, settings and routes, and the rest the look.
- Tests: `test_weave.gd` (the dodger clears every committed map without a hit, as the game judges it), `test_look.gd`,
  `tools/test_weaveflow.py`, `tools/test_weavemap.py`, `tools/test_addsong.py`.

## Look

Basalt at night (`look.gd`): a gorge of hexagonal basalt columns under a moon, all slate, indigo and teal, so the one
hot hue, ember, belongs to what can hurt you. Bullets are a white-hot core, an ember shell and a soft halo that
always faces you, with a trail, and they brighten as they come. Enemies are obsidian with ember visors and an ember
rim on dark parts, riding floating slabs. The visor charges over the beat before each shot and the gun arm points
where that bullet will go. Bars and walls burn ember along the line you must clear. Your guns and tracers are mint
(left) and ice (right). Wisps, which never shoot, are lilac. Hits flash an ember vignette, brighter on the side the hit
came from.

- Haptics: a short tick on the trigger hand per shot, a stronger one when its kill lands, both hands long when you are
  hit, both hands lightly for a close dodge.
- `graphics`: low (no MSAA, no sparks), medium (default: 2x MSAA), high (4x MSAA and glow). GPU on a desktop window
  asked for 2448x2448, one view, hard map mid-song with the puppet playing: median 0.95 / 1.15 / 4.0 ms. Glow costs
  2 to 3 ms at that size, so it is only on high. The halos make bullets glow without it.

## Adding songs

`tools/addsong.py <audio>` writes weave maps with the other rhythm games' maps (`--game weave` for only these). Only
weave: `tools/weavemap.py <slug> [--difficulty easy|normal|hard]...`. Check a map: `tools/weaveflow.py
apps/weave/maps/<slug>.json [--all]`. It exits 1 when a map does not validate or has flagged events.

### How the generator lays out a song

The song is cut into 4-bar phrases with a level from their energy (`tools/rhythm.py`: rest, calm, mid, loud, peak).

1. A dance: the head poses the player takes (stand, lean left or right, duck, duck and lean, far leans on hard),
   changing on a beat every 8/4/2/1 beats by level and difficulty, at 60% of the level's head speed, back to standing
   half the time. Rest phrases return to standing.
2. Threats that ask for each change: a bar or wall that only the new pose clears (at most one every 16/8 beats), or a
   bullet aimed where the head was. Louder phrases add fence bullets at another pose and bullets that whizz past the
   head on beats between changes, half of them under a standing head so crouching all song does not work.
3. Each bullet needs an enemy. One that is up, has fired fewer than its limit, and is free on a beat 2 or more apart
   takes it. Otherwise a new sentry lands on the beat it fires, at a slant from which the dance clears the bullet.
   Enemies with more than one bullet may become brutes (2 hits).
4. Wisps fill beats where nothing lands, every 4/2/1 beats by level, so there is always something to shoot.

Every threat is checked against the dance with 6 cm to spare before it is placed. `tools/weaveflow.py` then checks the
whole map without the dance.

### Map format (`weave/1`)

`apps/weave/maps/<slug>.json` is normal, `<slug>.easy.json` and `<slug>.hard.json` the others. There is one phrase or
event per line. Times are song seconds, angles degrees and offsets metres.

    {"format": "weave/1", "slug": "groove-120", "difficulty": "normal", "bpm": 120.0,
    "phrases": [
     {"t": 17.0, "end": 25.0, "energy": 0.77, "level": "mid"}, ...],
    "events": [
     {"t": 17.0, "kind": "sentry", "az": -20.0, "el": 4.0, "dist": 9.5, "tele": 2.0,
      "shots": [{"t": 17.0, "at": 19.0, "aim": [0.0, 0.0]}, {"t": 18.0, "at": 20.0, "aim": [-0.32, -0.04]}]},
     {"t": 18.0, "kind": "wisp", "az": 25.0, "el": 10.0, "dist": 11.0, "tele": 2.0},
     {"t": 20.0, "kind": "bar", "y": -0.12},
     {"t": 24.0, "kind": "wall", "side": "l", "x": 0.16}, ...]}

- Everything is in the player's frame, relative to the stance (the head where the song started; -Z forward). The
  rail's speed is not part of the map.
- Enemies: `sentry` (1 hit), `brute` (2 hits), `wisp` (1 hit, never fires). They are at `az` (clockwise from forward),
  `el` (above the horizontal at the stance eye) and `dist` (horizontal) on their beat `t`. They appear `tele` beats
  before it, flying in from 14 m further out and 5 m up, and hold there after. They leave 2 beats after their last
  shot or landing.
- `shots`: each bullet is fired at `t` (not before its enemy lands) and flies in a straight line from the enemy to
  `aim` (x right, y up, offsets from the stance eye in its head plane), getting there at `at`, then on past. Its speed
  is the distance over `at - t`. The generator puts both `t` and `at` on beats. A shot whose time comes after its
  enemy is dead is never fired.
- `bar`: its underside is `y` metres below (negative) or above the standing eye when it passes the head at `t`. Duck
  so your crown (0.12 m over the eye) clears it.
- `wall`: covers the `side` (`l` or `r`) half of the way up to `x` (an offset from the stance) when it passes at `t`.
  Lean the other way so the side of your head (0.1 m) clears it.
- `phrases` are informational: the checker uses `energy` for `intensity`.

### What the dodge checker guarantees (`tools/weaveflow.py`)

It follows the set of head positions a player could be in, on a 2.5 cm grid of the head plane, starting at the stance.
Between threats it grows the set at the level's head speed, and at each threat it cuts out the positions the threat
hits, with 3 cm to spare. A threat that leaves nothing is flagged `dodge`. Limits per level (`LIMITS`):

| level | head speed | lean or step | duck | bullet speed | least flight | arc |
|-------|-----------|--------------|------|--------------|--------------|-----|
| easy | 0.5 m/s | 0.35 m | 0.4 m | 2.5–4.5 m/s | 2.0 s | ±45° |
| normal | 0.9 m/s | 0.42 m | 0.5 m | 3–5.5 m/s | 1.5 s | ±55° |
| hard | 1.5 m/s | 0.5 m | 0.6 m | 3–6.5 m/s | 1.2 s | ±60° |

Hard is the human limit (a quick lean, a deep duck, a 1x1 m space). The easier levels ask for less. Bullets are also
flagged as `speed` or `flight` outside those limits, and enemies as `out of view`. The report adds `intensity`, the
correlation of phrase energy with things to shoot or dodge per beat. The shipped maps score 0.73 to 0.91 and the tests
require at least 0.6. All of them have 0 flags.

The checker plans like a player who knows the whole level. Readability comes from the least flight time: every
bullet is in the air long enough to see. The game's own judge is `test_weave.gd`. A dodger that learns of each bullet
only 0.3 s after it is fired clears every committed map without a hit.

### Hand-tuning

Edit the JSON lines, then run `tools/weaveflow.py <map>` and keep it at 0 flags. The game rereads the map at every
play, and new files show up in the song list within 2 s. Regenerating overwrites hand edits (addsong does so only
with `--force`).
