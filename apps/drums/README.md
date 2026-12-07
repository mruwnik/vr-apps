# drums (Drum Circle)

A drumming workout in the taiko style. The wands are the sticks (the tip is 0.38 m along each wand's -Z). Seven big
drums stand round you on a lantern-lit stage: `mid` at the chest, `low_l`/`low_r` low enough to squat to,
`high_l`/`high_r` up and out (45° either side) where you reach, `side_l`/`side_r` at your sides so you turn.

- Run: `./run.sh drums` (headless: `VR_HTTP_PORT=8489 ./run.sh drums --xr-mode off`, stop with `fuser -k 8489/tcp`),
  then hold both triggers 0.6 s (or `/act?key=game&v=start`). The drums stand round the head when the app first sees
  the headset at standing height and stay there, facing the room's forward and scaled to your eye height, until
  "place drums" (headless without the puppet they are placed again at each start).
- Play: one song, or the workout set (`mode`): Warm-up 100 on easy, then Stride 128, Drive 140 and Surge 150 at the
  chosen difficulty, with a 15 s breather and the last song's results between them (about 14 minutes).
- Cues: each note is a cue that shrinks onto its drum and lands on the note's time, in shape as well as colour
  (Okabe-Ito, colour-blind safe): skin, a solid vermillion ring; rim, a dashed sky-blue ring on the rim band; both
  sticks within 80 ms, a yellow double ring; roll, a bluish-green ring round a filled disc, pulsing until it ends
  (counts with 4 hits a second). Cues on the side drums come 2.2 s ahead, on the high drums 1.8 s, else 1.4 s. A cue
  on a drum more than 45° from where you face puts an arrow in its colour at that edge of the view. While no song
  plays, a legend card below the board shows the four cues, and every chart opens with 8 plain skin hits.
- Feedback: a hit flashes the skin, bursts a copy of its cue and floats its timing and points at the drum (bigger the
  harder the hit); combos of 10, 25, 50, 100 and on are called out; the combo shows under the chest drum. A miss turns
  the skin red, floats "miss", thuds and buzzes both wands lightly; a hit below `min_strike` floats "soft".
- Board: straight ahead 1.8 m out at eye height, clear of the high drums: the song and its best while idle, the score
  and last timing while playing, and after a song its results: score and best (kept per song and difficulty in
  `user://drums_best.json`), accuracy, max combo, full combo, on/early/late/miss, kcal and length.
- Settings: song, difficulty, mode, `min_strike`, drum volume, latency, and a photo background (`Backgrounds`;
  the default is the stage's own night).
- A hit is the stick's tip going through the skin or rim from the front at least `min_strike` (1.2 m/s) into the
  face. It is timed where the tip's path crosses, not at the frame, so judging does not depend on the frame rate. The
  tip must come back 1.5 cm out of the face before it strikes that drum again.
- Scoring: BeatJudge's timing points (50 within 60 ms, 25 within 120 ms, 10 to 150 ms), plus as much again times the
  strike's strength (0 at `min_strike`, full at 5 m/s), times the combo (`BeatJudge.combo_mult`). The combo grows with
  each note hit within 120 ms and resets on a sloppier hit or a miss. A big hit's second stick scores it again; roll
  hits score 10 to 20 each and never touch the combo. Misses and stray hits cost nothing but the points.
- Sound: synthesised (`sound.gd`): a low boom whose pitch drops as the skin settles, a dry rim click, in three
  layers by strength and louder the harder you hit, from where the stick hit, and a dull thud for a miss. Each
  sounding hit buzzes that wand. The lanterns swell on every beat.
- Workout: every sounding hit is `workout.count("hit")`, and `squat_hit`, `reach_hit`, `turn_hit` for those drums.
- Headless instruments: `/world` (status and the next notes), `/strike?drum=mid&side=right&rim=0&speed=4` (a hit
  now), and the puppet: `/puppet?on=1` then play. It plays the chart's hands with minimum-jerk strokes through the
  skin and squats ahead of the low drums (`cues.gd`).
- Files: `layout.json` the drums (shared with `tools/drumsflow.py`), `sim.gd` placing and the strike test,
  `world.gd` judging and score, `cues.gd` the puppet, `view.gd` the look, `sound.gd`, `drums.gd` the scene,
  settings and routes.
- Tests: `test_drums.gd` (skin vs rim, the speed threshold, judging, big hits, rolls, frame-rate invariance, the
  perfect puppet full-combos every committed chart), `tools/test_drumsmap.py`, `tools/test_addsong.py`.

## Charts

`tools/addsong.py <audio>` writes drums charts with the other rhythm games' maps (`--game drums` for only these).
Only drums: `tools/drumsmap.py <slug> [--difficulty easy|normal|hard]`. Check one: `tools/drumsflow.py
apps/drums/maps/<slug>.json [--all]`; it exits 1 when a chart does not validate or has flagged notes.

### How the generator lays out a song

The song is cut into 4-bar phrases with a level from their energy (`tools/rhythm.py`: rest, calm, mid, loud, peak).
Each phrase gets a station, the part of the workout it asks for:

| level | station |
|-------|---------|
| calm | the chest drum |
| mid | chest drum and side drums (turns), phrase by phrase |
| loud, peak | low drums (squats), high drums (reaches), side drums, in turn (peaks skip the turns) |

Every song with the phrases for them gets at least one squat, reach and turn set. On the low and high drums each
hand has its own drum; the side drums swap sides every bar. Notes fall every 2 beats, every beat, or every beat plus
the off-beats where the song has an onset, by level and difficulty. Loud phrases start with a big hit (hard: every
bar), the last note of every other bar is a rim, and loud phrases (easy: peaks) end in a roll of 2 beats (hard: 3).
Hands alternate. Each note is checked against the checker's limits before it is placed: with the other hand, or a
big hit as a single, when that is what fits, else it is left out.

### What the checker guarantees (`tools/drumsflow.py`)

Every note becomes strokes: one hand for a don or rim (the chart's `hand`), both for a big hit, alternating hands at
4 a second through a roll. Then, per difficulty:

| level | notes/s | strokes/s one hand | hand accel | squat speed | torso turn |
|-------|---------|--------------------|------------|-------------|------------|
| easy | 3 | 2.5 | 20 m/s² | 0.6 m/s | 120°/s |
| normal | 5 | 3.5 | 35 m/s² | 0.9 m/s | 180°/s |
| hard | 8 | 5 | 55 m/s² | 1.2 m/s | 240°/s |

- `rate`: notes closer than the level's rate; `alternate`: one hand asked to strike again sooner than it can.
- `travel`: a hand moving between drums smoothly (minimum jerk, peak acceleration 5.77 L/T²) plus 0.1 s for the
  strokes at either end. The puppet's hands peak at 60 m/s², so hard stays under it.
- `body`: the head dropping 0.45 m for a low drum, or the torso turning for a drum beyond 30° to the side, faster
  than the level's limits, between consecutive strokes.
- `roll`: anything else during a roll.

The report adds `intensity` (correlation of phrase energy with notes per beat), `effort` (the same with notes
weighted by pose: stand 1, turn 1.5, reach 2, squat 2.5) and the seconds spent at each pose.

### Chart format (`drums/1`)

`apps/drums/maps/<slug>.json` is normal, `<slug>.easy.json` and `<slug>.hard.json` the others; one phrase or note
per line, times in song seconds.

    {"format": "drums/1", "slug": "groove-120", "difficulty": "normal", "bpm": 120.0,
    "phrases": [
     {"t": 17.0, "end": 25.0, "energy": 0.77, "level": "mid"}, ...],
    "notes": [
     {"t": 17.0, "kind": "don", "hand": "r", "drum": "mid"},
     {"t": 18.5, "kind": "rim", "hand": "l", "drum": "side_l"},
     {"t": 19.0, "kind": "big", "drum": "low_r"},
     {"t": 22.5, "kind": "roll", "drum": "high_l", "end": 23.25}, ...]}

The game ignores `hand` (any stick plays any note); the checker and the puppet use it.
