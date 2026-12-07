# slash

Rhythm melee: both wands are blades (ember orange left, tide cyan right); cut blocks along their arrows, duck ceilings, lean out of walls, avoid bombs.

- `sim.gd` geometry, judging, map checker. `swing.gd` blade motion. `world.gd` game state, no nodes. `blade.gd`, `view.gd`, `slash.gd` scene side.
- Look ("eclipse"): `stage.gd` sky, sea, obelisks, ridges, causeway (beat uniforms set once a frame), `view.gd` blocks/bombs/slabs, `fx.gd` cut halves, sparks, flash, `trail.gd` blade ribbon; shapes are drawn in the `*.gdshader`s, no textures. Graphics setting `low` drops glow, sparks and trails. `/showcase?z=-4[&cut=1&age=0.1][&off=1]` lays out every arrow in both hands, a bomb and a wall for snapshots.
- Maps: one per song and difficulty, see "Adding songs" below.
- Flow: `tools/slashflow.py <map>` models where each hand ends after each cut and flags transitions that need a wind-up, a jump, a crossover, a backhand or an impossible stack. The generator only places cuts it passes; the app shows the selected song's result in status (`flow`) and lists every flag at `/flow?song=&difficulty=&strict=` (strictness defaults to the map's own).
- Stand line: the floor pad marks the head plane the beat is timed to (blocks reach `HIT_Z` in front of it on the beat). "beat timed to" = where you stand when play starts (default) or the room centre. It turns red and the board and status say which way to step when the head is more than 15 cm off in z (25 ms at 6 m/s) or 25 cm sideways.
- Both triggers held start the song (common README "Start and restart"); start/stop and settings are also on the page (`/act?key=game&v=start`, `/settings?song=`). Headless instruments: `/head?x=&y=&z=` (`clear=1`), `/cut?hand=&from=&to=&ms=` or `/cut?next=1` (swing through the next block).
- Run headless next to others: `VR_HTTP_PORT=8094 ./run.sh slash --xr-mode off`.
- Tests: `godot --headless --path apps -s common/test_runner.gd`; tools: `.venv/bin/python -m pytest tools`.

## Adding songs

Quick path, one command (any audio ffmpeg reads: mp3, ogg, flac, wav):

    tools/addsong.py ~/Music/some-song.mp3

It converts the audio to `songs/<slug>.ogg`, detects tempo and beats into `songs/<slug>.beats.json`, writes an easy,
normal and hard map to `apps/slash/maps/`, and prints each map's note count and flow check. A running slash adds the
song to the song list (page and HUD) within a couple of seconds; pick it and a difficulty and press play. Options:
`--slug name` (default: from the file name), `--bpm 128 --offset 0.42` (fix a wrong tempo or first beat, seconds),
`--difficulty hard` and `--game slash` (repeatable; default every game with a generator in addsong's `GAMES`), `--force` (overwrite existing maps, hand edits included). It stops with a message
when ffmpeg is missing, the file is not audio, or no beat is found (then give `--bpm` and `--offset`). It runs under
the repo's `.venv` (librosa) by itself.

`tools/groove.py` synthesises the bundled songs (warm-up 100 bpm, the default, up to 150 bpm; exact beats, no analysis) and writes their maps.
`songs/` is gitignored: the audio is personal. Maps are committed, but the public export keeps only groove's.

Map format (`maps/<slug>.json` = normal, `<slug>.easy.json`, `<slug>.hard.json`), one item per line:

- `slug` (the song in `songs/`), `difficulty`, `strict` (flow strictness it was made to), `bpm`.
- `notes`: `t` seconds into the song when the block reaches the hit plane, `col` 0-3 left to right, `row` 0-2 bottom to
  top, `hand` `l`/`r`, `dir` 0 up, 1 down, 2 left, 3 right, 4 up-left, 5 up-right, 6 down-left, 7 down-right, -1 any.
- `obstacles`: `t`, `kind` `wall` (dodge sideways) or `ceiling` (duck), `col`, `width` in columns, `beats` long.
- `bombs`: `t`, `col`, `row`.

Hand-tuning:

- Everything early or late by the same amount: that's the analysis. Rerun `addsong.py` with `--offset` (first beat)
  and `--force`; for a playback delay on this machine, use the `latency offset` setting instead.
- Drifting out of time through the song: wrong tempo (often double or half). Rerun with `--bpm`.
- Single blocks: edit the map's lines (time, cell, hand, direction), then check them:
  `tools/slashflow.py apps/slash/maps/<slug>.json` (`--all` lists every flagged cut with its reasons, `--strict` to
  judge harder) and the Godot tests (`test_committed_maps_are_sound`: grid, order, cell clashes, one-hand runs).
  The game reads the map on each play; no restart.
- Regenerate maps without redoing the analysis: `tools/slashmap.py <slug> [--difficulty D]`.
