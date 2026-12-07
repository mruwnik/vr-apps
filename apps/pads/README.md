# pads

Boxing pad work on the beat. The wands are your fists (blue glove left, white right). A coach stands a metre in
front of you in a ring, calls each combo two beats ahead in words over their head (each word in the colour of the
fist that throws it, the next one larger; "show punch numbers" adds the boxing numbers 1 jab, 2 cross, 3/4 hooks,
5/6 uppercuts), and holds each mitt where that punch should land; the mitt's face turns yellow when it takes the
punch. After some combos the coach swings back: one arm leaves its mitt, a purple glove cocks back over the wind-up
("DUCK!" or "SLIP!" above the call), then a hook arcs in from the coach's shoulder at head height (duck under it;
leaning sideways stays on its arc) or a straight drives at your face (slip either side, duck, or pull back).

- Start: pull both triggers (common GameFlow), or start in the HUD/page; the same again after the workout. Stand
  where you want to box when you start: that head position is the stance, and the coach and mitts are placed from
  it (everything within 1 m of it). Headless: `VR_HTTP_PORT=8463 ./run.sh pads --xr-mode off`, then
  `/act?key=game&v=start`; stop it with `fuser -k 8463/tcp`.
- The session: a warm-up first (setting, on by default): one of each punch, each waiting until you land it, then a
  hook to duck and a straight to slip, each until you dodge it or it has hit you 3 times (the retries say "duck lower:
  bend your knees", then "moving on: practise ducking in the rounds"), with the instruction under the coach. A
  punch's mitt stays up and lit however long you take. Then rounds:
  each round is one song from its top and ends with it (or at "longest round", 180 s), with the trainer's clapper
  10 s before the end and a bell at each start and end. "mix" (default) takes warmup-100, stride-128, drive-140 and
  surge-150 in turn, rising in tempo. The rest (60 s) shows that round's summary: share of punches good, the most
  common fault, swings slipped and taken.
- A how-to card (common HowToCard) stands left of the coach while not playing, until a workout ends with a good
  punch; the HUD's "how-to card" brings it back. The best score per songs, difficulty, rounds and coach swings is kept
  (common Best, user://pads_best.json) and shown on the board and at the end.
- Settings: songs, difficulty, stance (orthodox or southpaw: the maps are mirrored, the right hand leads), warm-up,
  punch numbers, rounds (3), longest round, rest, good punch speed (3 m/s), latency (shared by every rhythm game),
  coach swings: full (the head clears the glove by 0.2 m: a 20 cm duck), gentle (0.07 m: a 9 cm duck or 7 cm lean)
  or off.
- Judging (`sim.gd`): a fist lands when it enters a lit mitt (0.16 m from its centre) heading at it (within 60°) at
  1 m/s or more; after landing it lands nothing else for 0.35 s, so a follow-through does not hit the next mitt.
  Speed is the fist's over its last two frames. The kind is the direction of travel: forward is a straight, across
  towards the centre a hook, up an uppercut; a hook or uppercut counts once its own part is 0.6 of the forward part
  (31° off straight; a compact hook into the mitt in front of the lead shoulder lands at about 70°). A punch is good
  with the right hand, the right kind, at least the good speed, and within 120 ms of its beat; otherwise weak, and
  the popup beside the mitt says what to change ("use your left", "straight, not hook", "slow: 2.1 of 3.0 m/s",
  "late 150 ms"). Points: 50/25/10 by timing (common/beat_judge.gd), up to double by speed, halved for the wrong
  hand or kind, times the combo (1 + good streak / 2, at most 4). A mitt not hit by 0.3 s after its beat is a miss:
  it breaks the streak and costs nothing else.
- Defence: the glove (0.09 m) against the headset (a 0.11 m ball round the eye), swept frame by frame like weave's
  bullets. A hook swings on a 0.9 m arc round the coach's shoulder, 120° in 0.4 s; a straight goes from the coach's
  other shoulder to your eye in 0.4 s. A hit costs 100 points; a slipped swing earns 25. Nothing ends a round early.
- Room: with a room set up (apps/room), the ring's ropes stand inside the play area's walls, and the board warns in
  red when a mitt from the stance (up to 0.52 m forward, 0.16 m aside) comes within 0.35 m of the boundary.
- End: score and best, share good, swings slipped and hit, kcal (the workout layer's) and time.
- Board: about 40° right on a dark plate, clear of the mitts: round, clock (red in the last 10 s), score, combo,
  counts; the rest's summary; song and best while idle. Mitts face half toward you, so a hook's face shows. A long
  call is shrunk to about 60° wide.
- Effort: each landed punch counts under its name in the workout layer, a good one also as "good", each round end
  as "round". During the warm-up and rounds the app hints METs from the last 20 s of punches: 3 + 0.08 per punch a
  minute, scaled by speed over 4 m/s, at most 8.5 (normal, about 52 a minute: about 7 MET; the Compendium has
  punching bag 5.5, sparring 7.8), or the motion model's own reading if that is higher: the motion model alone reads
  honest pad work as moderate.
- Haptics: a firm tick on the fist that lands a good punch, a light one for a weak punch, both long when hit.
- Headless instruments: `/world` (phase, round, clock, score, counts per punch), `/head?x=&y=&z=` (`clear=1`), and
  the puppet: `/puppet?on=1` then start. Its fists draw back along each punch's line and drive through the mitt on
  the beat at about 3.8 m/s; its head ducks hooks and slips straights once it has seen the wind-up (`cues.gd`).
- Files: `sim.gd` geometry, judging and effort (same numbers as `tools/padflow.py`), `world.gd` warm-up, rounds,
  punches, swings and score, `cues.gd` the puppet, `view.gd` the ring, coach and feedback, `sound.gd` the bell and
  clapper, `pads.gd` the scene, settings, flow and routes.
- Tests: `test_pads.gd` (classification, judging and a southpaw's calls, landing from frames, misses, the swing hit
  test and the defence setting, a warm-up that waits for a hesitating player and moves past a swing they can't dodge,
  the room check, rounds from the plan with warning and summary, effort, and a perfect puppet through every groove-120 map and
  through the warm-up and a whole round of warmup-100), `tools/test_padmap.py`.

## Songs and maps

`tools/addsong.py <audio>` writes pads maps with the other rhythm games'. Only pads: `tools/padmap.py <slug>
[--difficulty easy|normal|hard]...`. Check: `tools/padflow.py apps/pads/maps/<slug>.json [--all]` (exits 1 on a
flagged event).

The generator cuts the song into 4-bar phrases with a level from their energy (`tools/rhythm.py`). Through each
phrase the coach calls combos: an opener (mostly a jab), then the other hand each time, except a double jab when the
tempo allows. After a combo the coach may swing, on a whole beat, once the wind-up has room and no punch is near.

| difficulty | combo length | punch every | swing chance per combo | wind-up |
|---|---|---|---|---|
| easy | 1-2 | 2 beats (1 when loud) | 10-40% | 3 beats |
| normal | 2-4 | 1 beat | 30-60% | 2 beats |
| hard | 2-6 | 1 beat, ½ when loud | 50-90% | 2 beats |

Steps slow down for fast songs until the checker's limits hold. The checker (`tools/padflow.py`) flags: `reach` (the
mitt outside 0.25-0.68 m of the punching shoulder), `speed` (punches closer than the level's least gap: 0.45/0.3/0.2
s), `alternation` (the same hand again before it can get back to guard and out at 2/2.5/3 m/s, or sooner than
0.9/0.6/0.45 s), `clash` (a punch within 1.2/0.8/0.6 s of a swing) and `telegraph` (a wind-up shorter than
1.2/0.9/0.7 s).

### Map format (`pads/1`)

`apps/pads/maps/<slug>.json` is normal, `<slug>.easy.json` and `<slug>.hard.json` the others; one phrase or event
per line, times in song seconds, positions in metres from the stance eye (x right, y up, -z forward).

    {"format": "pads/1", "slug": "groove-120", "difficulty": "normal", "bpm": 120.0,
    "phrases": [{"t": 0.0, "end": 8.0, "energy": 0.465, "level": "calm"}, ...],
    "events": [
     {"t": 3.0, "kind": "punch", "punch": "jab", "at": [-0.1, -0.05, -0.5], "combo": 0},
     {"t": 4.0, "kind": "punch", "punch": "cross", "at": [0.04, -0.05, -0.52], "combo": 0},
     {"t": 6.0, "kind": "swing", "swing": "hook_l", "tele": 2.0}, ...]}

- `punch`: one of jab, cross, lead_hook, rear_hook, lead_upper, rear_upper; `at` where the mitt is held; punches
  sharing a `combo` are called together, `CALL_BEATS` (2) before the first.
- `swing`: `hook_l` (from your left), `hook_r`, or `straight`; the glove reaches your head on `t` after `tele` beats
  of wind-up.
