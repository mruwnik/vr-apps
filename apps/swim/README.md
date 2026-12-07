# Swim

Swim with your arms, standing or leaning forward. `./run.sh swim`; panel on :8080.

- `sim.gd` (`SwimSim`): the room rides with the swimmer, the shoulders (eyes minus body.json's `shoulder_drop`,
  taken at start and on recenter) at the water line. Each hand's palm is a paddle: a flat plate along the palm normal
  (the wand's side; setting `paddle face: flat` uses its top) plus a little drag whatever its angle, against the hand's
  velocity through the water (its motion in the room plus the body's). A hand above the surface feels nothing. Only
  30% of the hands' vertical push counts, and none at the surface (a standing pull runs down where a lying swimmer's
  runs back, and at the surface it would bob the view). Under water or diving, the forward push follows the head's pitch.
- `water.gd` (`SwimBody`): quadratic drag, low along the heading (the head's smoothed yaw), high across; buoyancy
  floats the shoulders at the surface; a grip held dives. Breath drains while the eyes are under (`breath hold s`) and
  refills in 3 s above. Empty: score drains and the body floats gently up (diving off, the vignette closing) until
  the eyes are out. Implicit drag
  per axis, so it doesn't depend on the tick rate.
- `strokes.gd`: a pull is a hand pushing forward in the water. Both hands at once = one butterfly (both recovered
  through the air) or breaststroke stroke; otherwise crawl. Each stroke is judged on catch (reach ahead), pull (palm
  facing its motion, pulled through) and recovery (through the air; breaststroke: slid forward without braking).
- `cues.gd`: the strokes as palm paths (crawl and fly are a standing windmill, breaststroke stays under), used by
  the lesson's ghost arms and the puppet. The puppet takes the lesson, swims lengths, or on the reef turns its head
  toward the nearest find and dives onto it.
- `pool.gd`: 25 m on a terrace (lawn, hedge, trees, clubhouse), lane-locked, pennants 5 m from each wall. A wall an
  arm's length away ends the length: the room turns half round (snap, with the vignette) and you push off. Interval
  sets in `pool set`: between reps you hang on the wall (held, the clock stopped) and push off at the send-off.
- `reef.gd`: rippled sand with caustics 3-8 m down, coral patches (brain, branching, fan, table, tube), rocks, swaying
  kelp, fish schools that scatter, and five finds that look like themselves (clam with a pearl, anchor, bottle, starfish,
  amphora) under a faint light shaft: touch one with a hand or your face, +100.
- `session.gd`: a swim starts with both triggers held (common GameFlow) and runs to its goal (`session goal`: a time
  or a distance, or open until "finish"); then a summary (time, distance, strokes, score, lengths and best split, finds).
- `waterline.gd`: a foam ring where each arm crosses the surface, a splash and a slosh as a hand goes in. `paddles.gd`:
  flat, open hands (the paddle you see is the one the physics uses). The text panels follow the head's pitch lazily.
- Effort: strokes are counted in the workout layer, and while they come it gets a MET hint from the stroke rate
  (2.5 + 3 x rate / 80, capped at 6.1): standing arm strokes are closer to arm ergometry than to swimming.
- `lesson.gd`: water (waits for a trigger), crawl (6 clean strokes), a wall turn, breaststroke (4), butterfly (4), dive
  to 1.2 m looking down, surface and rest; the end explains the score. Runs the first time; again from the lesson actions.
- Comfort: soar's vignette (`SoarComfort`) on turns and pushes, speed cap, a level horizon ring.

Routes: `/swim` (speed, depth, breath, stroke, tip, counts, lengths and times, rest, finds, lesson step, session and
summary; `?puppet=crawl|breast|fly` sets what the puppet swims), `/act?key=game&v=start|stop|finish`,
`/act?key=swim&v=lesson|end+lesson`.
