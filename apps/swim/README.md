# Swim

Swim with your arms, standing or leaning forward. `./run.sh swim`; panel on :8080.

- `sim.gd` (`SwimSim`): the room rides with the swimmer, the shoulders (eyes minus body.json's `shoulder_drop`,
  taken at start and on recenter) at the water line. Each hand's palm is a paddle: a flat plate along the palm normal
  (the wand's side; setting `paddle face: flat` uses its top) plus a little drag whatever its angle, against the hand's
  velocity through the water (its motion in the room plus the body's). A hand above the surface feels nothing. Only
  30% of the hands' vertical push lifts (a standing pull runs down where a lying swimmer's runs back). Under water or
  diving, the forward push follows the head's pitch.
- `water.gd` (`SwimBody`): quadratic drag, low along the heading (the head's smoothed yaw), high across; buoyancy
  floats the shoulders at the surface; a grip held dives. Breath drains while the eyes are under (`breath hold s`) and
  refills in 3 s above. Empty: score drains and the body floats up (diving off) until the eyes are out. Implicit drag
  per axis, so it doesn't depend on the tick rate.
- `strokes.gd`: a pull is a hand pushing forward in the water. Both hands at once = one butterfly (both recovered
  through the air) or breaststroke stroke; otherwise crawl. Each stroke is judged on catch (reach ahead), pull (palm
  facing its motion, pulled through) and recovery (through the air; breaststroke: slid forward without braking).
- `cues.gd`: the strokes as palm paths (crawl and fly are a standing windmill, breaststroke stays under), used by
  the lesson's ghost arms and the puppet. The puppet takes the lesson, swims lengths, or on the reef turns its head
  toward the nearest find and dives onto it.
- `pool.gd`: 25 m, lane-locked. A wall an arm's length away ends the length: the room turns half round (snap, with
  the vignette) and you push off. Interval sets in `pool set`.
- `reef.gd`: seabed 3-8 m down, coral, fish schools that scatter, five finds (touch with a hand or your face, +100).
- `lesson.gd`: water, crawl (6 clean strokes), breaststroke (4), butterfly (4), dive to 1.2 m, surface. Runs the
  first time; again from the swim actions.
- Comfort: soar's vignette (`SoarComfort`) on turns and pushes, speed cap, a level horizon ring.

Routes: `/swim` (speed, depth, breath, stroke, tip, counts, lengths and times, finds, lesson step),
`/act?key=swim&v=restart|lesson|end+lesson`.
