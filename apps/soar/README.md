# Soar

Fly as an animal: your arms are its wings. First species: the Andean condor (species/condor.json, sources inside).
`./run.sh soar`; panel on :8080.

Why the condor: the heaviest soaring bird (11-15 kg, 3 m span) flaps about 1% of the time (Williams et al. 2020), so
the game is soaring, which arms held out can do for minutes, and McGahan 1973 measured its glide (L/D 14 at 13.9 m/s)
for the model to be checked against. A golden eagle would flap and stoop more, and less is published about its glide.

- `species.gd` + `species/<id>.json`: mass, span, area, tail, aerofoil numbers, flap_hz, colours, sources. A new
  animal is a new json file (the `animal` setting lists them). Derived: wing loading, aspect ratio, inertia, and
  the default time scale `HUMAN_FLAP_HZ / flap_hz` (condor 0.48: one 1.2 Hz arm stroke is one 2.5 Hz wingbeat).
- `flight.gd` (`SoarFlight`): 6-DOF rigid body. Each wing is 8 blade elements at their quarter-chord points
  (`aero.gd`: lift slope for the wing's current aspect ratio, camber, induced drag, abrupt stall into flat-plate
  flow), each seeing its own airflow (body motion, rotation, stroke velocity, wind and updraft at that point), plus a
  tail surface, body drag, and the stability assist (virtual fin + a pitch damper holding the attitude of the last
  6 s, against the phugoid). Moments come from where forces act: asymmetric wings roll and yaw the bird. On the
  downstroke the hand wing twists with the load (`stroke_feather`). `trim()` solves the steady glide.
- `wingmap.gd` + `pilot.gd`: arms -> wings, measured from the shoulders (body.json, "calibrate body") in the frame
  the rider faced at set-up: reach -> span (fold), hand fore/aft -> sweep, hand up/down -> dihedral, the wand's pitch
  about the arm (wrist roll; or `wands point: outward`) -> twist. Each is normalised by the rider's recorded range, so
  their comfortable maximum is the bird's full deflection. Tilting the arms (one up, one down) also twists the wings
  oppositely (`arm tilt -> roll`), so it rolls like a plane. Smoothed. Head pitch/yaw can work the tail (off by default).
- `calibration.gd` + `calib_view.gd`: the wing set-up. Steps (arms spread, swept forward, back, each arm up, wrists up,
  down, arms folded, a flap) record once the pose is held still 1 s (a ring fills); a ghost figure in front shows the
  pose; grip redoes the last step. Saved per wearer in user://soar_calib.json; runs by itself the first time.
- `tutorial.gd`: a guided first flight in calm air high over the valley. First a ground school with the bird pinned
  in the air while its wings follow the arms (the big wing diagram is the teaching aid): glide pose, wrists = angle of
  attack and speed (find the stall and back off), sweep = fine trim, tilt = bank, fold = dive, a stall recovery practised once (stall a wing, level against the drop with the wands down), the be-carefuls. Then a straight glide
  in slowed time holding the speed in a green band for 10 s, then rings to glide through, a left and a right
  turn, speed up and slow down, circle in a highlighted thermal, four flaps, land. Each step waits until it is done;
  the training assists (auto-level, a twist cap against stalls, more stability) fade step by step. Done once ->
  user://soar_tutorial.json; again from the flight actions.
- `air.gd` (`SoarAir`): wind, thermals (Gaussian core with a sink ring, leaning downwind, born and dying), ridge lift
  over `terrain.gd` (w = wind . slope, decaying with height). `terrain.gd`: height function shared by physics and
  mesh; ridge across the wind with a ledge for the launch.
- `soar.gd`: phases setup / perched (arms spread + lean forward, or a trigger, launches) / flying / landed / crashed
  (GameFlow: the summary, then both triggers held fly again). The default start is a glide by the ridge's lift (or the ledge, or high over the valley); an
  airborne start waits until the arms are held out level. A small copy of the wings by the instruments shows what the
  arms are doing (red: stalling). The play space rides at the bird's eyes; `view` turns it with the heading only (default),
  also with pitch, or fully. `cockpit.gd` draws head, beak and the wings exactly as the model has them, banking with
  the bird. `comfort.gd` vignette on view turns and acceleration; `vario.gd` beeps in lift; stall buffets the wand.
- `speedbar.gd` (airspeed bar: red below the stall, the green glide band, a tick), `panel.gd` (dark-backed text for the
  lessons and the summary), `flightlog.gd` (time aloft, distance, best height, climb, thermals used; shown big after a
  landing or crash).
- `scenery*.gd`: terrain LOD and shader, sky, haze, thermal clouds, dust and circling birds, ledge, windsock.
- `cues.gd`: the puppet does the set-up (holds each ghost pose), flies the tutorial's goals, else ridge-soars (beats
  along the ridge crabbing into the wind, banking by tilting its arms).

Routes: `/flight` (airspeed, climb, AoA per wing, stall, height above ground, span and twist per wing, attitude,
`/chase?d=4&around=0` (JPEG from behind the bird), set-up step and tutorial step, `/act?key=game&v=start|stop`, `/act?key=flight&v=calibrate+wings|tutorial|end+set-up+or+tutorial`.
