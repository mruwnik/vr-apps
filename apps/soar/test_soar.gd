extends Testing

const DT := 1.0 / 90.0
const BODY := {"shoulder_drop": 0.25, "shoulder_width": 0.4, "upper_arm": 0.31, "forearm": 0.26}


func condor() -> SoarFlight:
	return SoarFlight.new(SoarSpecies.named("condor"))


func shaped(twist_deg: float, span := 1.0) -> Dictionary:
	return SoarFlight.neutral().merged({"twist": deg_to_rad(twist_deg), "span": span}, true)


# Steady glides over the useful range of wing twist (the trim solver balances forces and pitching moment).
func polar(span := 1.0) -> Array:
	var out := []
	for tw in range(-6, 24):
		var f := condor()
		var s := shaped(tw, span)
		f.set_wings(s, s, 0.0)
		var t := f.trim()
		if t.ok:
			out.append(t)
	return out


func best(rows: Array, key: String, highest: bool) -> Dictionary:
	return rows.reduce(func(a: Dictionary, b: Dictionary) -> Dictionary: return b if (b[key] > a[key]) == highest else a)


func run(f: SoarFlight, seconds: float, shape_at := Callable()) -> void:
	for i in int(round(seconds / DT)):
		if shape_at.is_valid():
			var s: Array = shape_at.call(i * DT)
			f.set_wings(s[0], s[1], DT)
		f.step(DT)


# McGahan 1973: adjusted L/D about 14 at an optimum airspeed of 13.9 m/s (adult male); Pennycuick's vultures and our
# own estimate put the minimum sink near 1 m/s and the stall a little under the minimum-sink speed.
func test_glide_polar_lands_near_published_condor_figures() -> void:
	var rows := polar()
	var glide := best(rows, "glide", true)
	var sink := best(rows, "sink", false)
	var slowest := best(rows, "speed", false)
	assert_near(glide.glide, 14.0, 1.5, "best glide ratio")
	assert_near(glide.speed, 13.9, 2.0, "best-glide speed m/s")
	assert_near(sink.sink, 1.0, 0.2, "minimum sink m/s")
	assert_true(sink.speed < glide.speed, "minimum sink is slower than best glide")
	assert_near(slowest.speed, 11.0, 1.5, "stall speed m/s")


# McGahan 1973: flexing the wings to 80% span raises the best-glide speed (13.9 -> 15.2 m/s, +9%).
func test_flexed_wings_glide_faster() -> void:
	var full := best(polar(1.0), "glide", true)
	var flexed := best(polar(0.8), "glide", true)
	assert_near(flexed.speed / full.speed, 1.09, 0.06, "best-glide speed ratio %.2f / %.2f" % [flexed.speed, full.speed])
	assert_true(flexed.glide < full.glide, "a flexed wing glides less far")


# Birds trim pitch by moving the wings fore and aft: swept forward, the lift acts ahead of the centre of gravity and
# the bird settles at a higher angle of attack, i.e. flies slower.
func test_sweeping_the_wings_forward_slows_the_glide() -> void:
	var speeds := []
	for sweep in [-0.15, 0.0, 0.15]:
		var f := condor()
		var s := shaped(0.0).merged({"sweep": sweep}, true)
		f.set_wings(s, s, 0.0)
		speeds.append(f.trim().speed)
	assert_true(speeds[0] < speeds[1] and speeds[1] < speeds[2], "speeds swept forward, straight, back: %s" % [speeds])


# Looking down tilts the tail's trailing edge up (positive tail_pitch): the bird noses down and glides faster.
# A twisted tail tilts its load sideways. Trimmed, the tail carries a small down-load, so twisting it right side up
# (positive tail_twist) pushes the tail right and the bird turns left.
func test_tail_pitches_and_turns_the_bird() -> void:
	var f := condor()
	var s := shaped(0.0)
	f.set_wings(s, s, 0.0)
	var level: float = f.trim().speed
	f.tail_pitch = 0.1
	assert_true(f.trim().speed > level + 1.0, "tail up speeds the glide")
	f.tail_pitch = 0.0
	f.trim()
	f.tail_twist = 0.3
	run(f, 3.0)
	var fwd := -f.basis.z
	assert_true(fwd.x < -0.1, "heads left: forward %s" % fwd)


# Knocked 30% too fast, the bare bird swoops up and down for a long time (the phugoid); the assist settles it.
func test_stability_assist_damps_the_phugoid() -> void:
	var swoop := []
	for assist in [0.0, 0.5]:
		var f := condor()
		f.assist = assist
		var s := shaped(0.0)
		f.set_wings(s, s, 0.0)
		var t := f.trim()
		f.vel *= 1.3
		run(f, 20.0)
		var worst := 0.0
		for i in 360:
			f.step(DT)
			worst = maxf(worst, absf(f.vel.y + t.sink))
		swoop.append(worst)
	assert_true(swoop[0] > 2.0, "bare bird still swoops %.1f m/s" % swoop[0])
	assert_true(swoop[1] < 0.3, "assisted %.2f m/s" % swoop[1])


# The tutorial's training wheels: knocked into a 30 deg bank with the wings neutral, the bare bird stays banked (and
# spirals); with auto-level it rolls back to wings-level.
func test_auto_level_rolls_the_bird_level() -> void:
	var banks := []
	for level in [0.0, 1.0]:
		var f := condor()
		f.level = level
		var s := shaped(0.0)
		f.set_wings(s, s, 0.0)
		f.trim()
		f.basis = Basis(f.vel.normalized(), deg_to_rad(30.0)) * f.basis
		run(f, 6.0)
		banks.append(rad_to_deg(absf(asin(f.basis.x.y))))
	assert_true(banks[0] > 15.0, "bare bird still banked %.0f deg" % banks[0])
	assert_true(banks[1] < 5.0, "levelled to %.0f deg" % banks[1])


# A beginner's stalled turn (arms tilted, then wands pulled up until a wing stalls, held) is recoverable at the default
# assist by what a person would do: tilt against the bank and tip the wands down until flying again. Inputs move at
# arm speed (0.15 s), as through the pilot.
func test_stalled_turn_recovers_with_wings_level_and_wands_down() -> void:
	for hold in [1.0, 3.0]:
		var f := condor()
		f.assist = 0.5
		var level := SoarFlight.neutral()
		f.set_wings(level, level.duplicate(), 0.0)
		f.trim()
		var t := 0.0
		var stalled := -1.0
		while t < 15.0 and (stalled < 0.0 or t - stalled < hold):
			var pull := 0.0 if t < 3.0 else 0.3
			arms(f, 0.25, pull)
			f.step(DT)
			t += DT
			stalled = t if stalled < 0.0 and stall_of(f) > 0.5 else stalled
		assert_true(stalled > 0.0, "the pulled turn stalls")
		var y0 := f.pos.y
		var steady := 0.0
		t = 0.0
		while t < 20.0 and steady < 2.0:
			var bank := asin(f.basis.x.y)
			var slow: bool = stall_of(f) > 0.1 or f.telemetry.airspeed < 14.0
			arms(f, clampf(-0.6 * bank, -0.25, 0.25), -0.1 if slow else 0.0)
			f.step(DT)
			t += DT
			var flying := absf(bank) < 0.25 and stall_of(f) < 0.1 and absf(f.omega.y) < 0.3 and f.vel.y > -4.0
			steady = steady + DT if flying else 0.0
		assert_true(steady >= 2.0, "held %.0f s: flying steadily again" % hold)
		assert_true(y0 - f.pos.y < 60.0, "held %.0f s: lost %.0f m" % [hold, y0 - f.pos.y])


func stall_of(f: SoarFlight) -> float:
	return maxf(f.telemetry.left.stall, f.telemetry.right.stall)


# Arms tilted (right arm up by `tilt`, rad of bird dihedral, with the pilot's tilt -> twist) and wands at `wands`.
func arms(f: SoarFlight, tilt: float, wands: float) -> void:
	var k := 1.0 - exp(-DT / 0.15)
	var goal := {"left": {"dihedral": -tilt, "twist": wands - 0.2 * tilt}, "right": {"dihedral": tilt, "twist": wands + 0.2 * tilt}}
	var now := {}
	for side in ["left", "right"]:
		now[side] = f.shapes[side].duplicate()
		for key in goal[side]:
			now[side][key] = lerpf(now[side][key], goal[side][key], k)
	f.set_wings(now.left, now.right, DT)


func test_too_much_twist_stalls_and_the_bird_drops() -> void:
	var f := condor()
	var s := shaped(0.0)
	f.set_wings(s, s, 0.0)
	f.trim()
	var stalled := shaped(25.0)
	run(f, 1.5, func(_t: float) -> Array: return [stalled, stalled])
	assert_true(f.telemetry.right.stall > 0.5, "stall %.2f" % f.telemetry.right.stall)
	assert_true(f.vel.y < -3.0, "sinks %.1f m/s" % f.vel.y)


# Asymmetric wings roll the bird toward the wing that lifts less: a folded wing (less span) or one twisted nose-down.
func test_asymmetric_wings_roll_toward_the_weaker_wing() -> void:
	for c in [["left", "span", 0.7, 1.0], ["right", "span", 0.7, -1.0], ["left", "twist", -0.08, 1.0], ["right", "twist", -0.08, -1.0]]:
		var f := condor()
		var s := shaped(0.0)
		f.set_wings(s, s, 0.0)
		f.trim()
		var weak := s.merged({c[1]: s[c[1]] + (c[2] - 1.0 if c[1] == "span" else c[2])}, true)
		var pair := [weak, s] if c[0] == "left" else [s, weak]
		run(f, 0.6, func(_t: float) -> Array: return pair)
		# Rolling left lifts the right wing: body +X tilts up.
		assert_true(f.basis.x.y * c[3] > 0.1, "%s %s: right wing tip rises %.2f" % [c[0], c[1], f.basis.x.y])


# Strokes with the wings spread on the way down and half folded on the way up put energy in: after a few beats the
# bird has more height and speed (energy per kg, g h + v^2 / 2) than gliding with the same wings.
func test_flapping_strokes_beat_gliding() -> void:
	var energy := func(f: SoarFlight) -> float: return SoarSpecies.G * f.pos.y + 0.5 * f.vel.length_squared()
	var s := shaped(0.0)
	var flights := [condor(), condor()]
	for f: SoarFlight in flights:
		f.set_wings(s, s, 0.0)
		f.trim()
	var hz: float = flights[0].species.data.flap_hz
	var stroke := func(t: float) -> Array:
		var phase := TAU * hz * t
		var w := s.merged({"dihedral": 0.6 * sin(phase), "span": 1.0 if cos(phase) < 0.0 else 0.5}, true)
		return [w, w]
	var e0: float = energy.call(flights[0])
	run(flights[0], 4.0, stroke)
	run(flights[1], 4.0)
	var gained: float = energy.call(flights[0]) - e0
	var glided: float = energy.call(flights[1]) - e0
	assert_true(gained > 0.0 and gained > glided + 40.0, "flapping %.0f J/kg vs gliding %.0f J/kg" % [gained, glided])


func test_rising_air_lifts_the_glide() -> void:
	var f := condor()
	var s := shaped(0.0)
	f.set_wings(s, s, 0.0)
	var t := f.trim()
	# Rising with the air from the start: a uniform updraft is just a moving frame, so no transient.
	f.air.wind = Vector3(0.0, 2.0, 0.0)
	f.vel.y += 2.0
	run(f, 10.0)
	assert_near(f.vel.y, 2.0 - t.sink, 0.02, "climb in a 2 m/s updraft")


# Circling at about 30 deg of bank around a 2.5 m/s thermal's core, the bird climbs; the same circles in still air
# sink. Bank is held by drawing in the inner wing, as a rider would.
func test_circling_in_a_thermal_climbs() -> void:
	var climbs := []
	for strength in [0.0, 2.5]:
		var air := SoarAir.new()
		air.thermals = [{"x": 0.0, "z": 0.0, "radius": 100.0, "strength": strength, "age": 300.0, "life": 1e9, "base": 0.0}]
		var f := SoarFlight.new(SoarSpecies.named("condor"), air)
		f.assist = 0.5
		var s := shaped(0.0)
		f.set_wings(s, s, 0.0)
		f.trim()
		# Starting this far out the circle (radius ~47 m at 16.6 m/s) is centred on the core.
		f.pos = Vector3(47.0, 500.0, 0.0)
		var hold := func(_t: float) -> Array:
			var draw := clampf((0.5 - f.basis.get_euler().z) * 0.6, -0.3, 0.3)
			return [s.merged({"span": 1.0 - maxf(draw, 0.0)}, true), s.merged({"span": 1.0 - maxf(-draw, 0.0)}, true)]
		run(f, 20.0, hold)
		var y0 := f.pos.y
		run(f, 30.0, hold)
		climbs.append((f.pos.y - y0) / 30.0)
		assert_true(Vector2(f.pos.x, f.pos.z).length() < 100.0, "stays in the thermal: %s bank %.2f V %.1f" % [f.pos, f.basis.get_euler().z, f.telemetry.airspeed])
	assert_true(climbs[0] < -0.8, "still air sinks %.2f m/s" % climbs[0])
	assert_true(climbs[1] > 0.5, "thermal climbs %.2f m/s (still %.2f)" % [climbs[1], climbs[0]])


func test_default_time_scale_follows_the_wingbeat() -> void:
	var sp := SoarSpecies.named("condor")
	assert_near(sp.default_time_scale(), SoarSpecies.HUMAN_FLAP_HZ / sp.data.flap_hz, 1e-6)
	assert_true(sp.default_time_scale() <= 1.0)


# Arms measured from the shoulder in the rider's frame (facing -Z). Head at 1.7 m: shoulders at 1.45 m, 0.2 m out.
func test_arm_pose_is_measured_from_the_shoulder() -> void:
	var head := Vector3(0.0, 1.7, 0.0)
	var cases := [
		# [hand offset from the shoulder, side, key, expected]
		[Vector3(0.6, 0, 0), 1, "reach", 0.6],
		[Vector3(0.3, 0.4, 0), 1, "reach", 0.5],
		[Vector3(0.6, 0, 0.35), 1, "sweep", atan2(0.35, 0.6)],
		[Vector3(0.6, 0, -0.35), 1, "sweep", -atan2(0.35, 0.6)],
		[Vector3(0.6, 0.3, 0), 1, "dihedral", atan2(0.3, 0.6)],
		[Vector3(-0.6, -0.3, 0), -1, "dihedral", -atan2(0.3, 0.6)],
		[Vector3(-0.6, 0, 0.35), -1, "sweep", atan2(0.35, 0.6)],
	]
	for c in cases:
		var side: int = c[1]
		var hand := Transform3D(Basis.IDENTITY, SoarWingMap.shoulder(head, side, 0.0, BODY) + c[0])
		var got := SoarWingMap.measure(head, hand, side, 0.0, BODY, "forward")
		assert_near(got[c[2]], c[3], 0.01, "%s side %d %s" % [c[0], side, c[2]])


# A wand held forward and pitched nose-up about the arm twists that wing nose-up, on either side, and in a rider
# frame turned by any yaw.
func test_wand_pitch_about_the_arm_is_twist() -> void:
	for c in [[1, 0.3, 0.0], [-1, 0.3, 0.0], [1, -0.2, 1.2], [-1, 0.25, -2.0]]:
		var side: int = c[0]
		var yaw: float = c[2]
		var rider := Basis(Vector3.UP, yaw)
		var head := Vector3(0.3, 1.7, -0.2)
		var pitched := Basis(rider * Vector3.RIGHT, c[1]) * rider
		var hand := Transform3D(pitched, SoarWingMap.shoulder(head, side, yaw, BODY) + rider * Vector3(side * 0.6, 0, 0))
		var got := SoarWingMap.measure(head, hand, side, yaw, BODY, "forward")
		assert_near(got.twist, c[1], 1e-3, "side %d yaw %s" % [side, yaw])


# The rider's recorded comfortable extremes are the bird's full deflections, the neutral pose is the bird's neutral,
# halfway is half, and beyond the extreme it stays at full.
func test_recorded_ranges_map_onto_the_birds_full_deflection() -> void:
	var cal := {"spread": 0.7, "fold": 0.3, "sweep": [-0.4, 0.1, 0.5], "dihedral": [-0.5, 0.0, 0.6], "twist": [-0.3, 0.05, 0.4]}
	var neutral := {"reach": 0.7, "sweep": 0.1, "dihedral": 0.0, "twist": 0.05}
	var cases := [
		# [raw key, raw value, shape key, expected]
		["reach", 0.7, "span", 1.0],
		["reach", 0.3, "span", 0.35],
		["reach", 0.5, "span", 0.675],
		["reach", 0.1, "span", 0.35],
		["sweep", 0.5, "sweep", SoarWingMap.BIRD.sweep[1]],
		["sweep", -0.4, "sweep", SoarWingMap.BIRD.sweep[0]],
		["sweep", 0.3, "sweep", 0.5 * SoarWingMap.BIRD.sweep[1]],
		["sweep", 0.1, "sweep", 0.0],
		["dihedral", 0.6, "dihedral", SoarWingMap.BIRD.dihedral[1]],
		["dihedral", 0.9, "dihedral", SoarWingMap.BIRD.dihedral[1]],
		["dihedral", -0.25, "dihedral", 0.5 * SoarWingMap.BIRD.dihedral[0]],
		["twist", 0.4, "twist", SoarWingMap.BIRD.twist[1]],
		["twist", -0.3, "twist", SoarWingMap.BIRD.twist[0]],
		["twist", 0.05, "twist", 0.0],
	]
	for c in cases:
		var raw := neutral.merged({c[0]: c[1]}, true)
		var got := SoarWingMap.normalise(raw, cal, 0.35)
		assert_near(got[c[2]], c[3], 1e-4, "%s = %s" % [c[0], c[1]])


func pose(reach: float, sweep: float, dihedral: float, twist: float) -> Dictionary:
	return {"reach": reach, "sweep": sweep, "dihedral": dihedral, "twist": twist}


# Each step records once its pose has been held still for HOLD_S; moving hands or the wrong pose record nothing; the
# flap records a stroke through FLAP_RANGE that comes back to level. The ranges come out as shown.
func test_calibration_records_each_pose_held_still() -> void:
	var c := SoarCalibration.new()
	var spread := pose(0.65, 0.05, 0.02, 0.1)
	var poses := {
		"spread": [spread, spread],
		"forward": [pose(0.6, -0.5, 0.0, 0.1), pose(0.6, -0.45, 0.0, 0.1)],
		"back": [pose(0.6, 0.4, 0.0, 0.1), pose(0.6, 0.35, 0.0, 0.1)],
		"left_up": [pose(0.65, 0.0, 0.7, 0.1), pose(0.65, 0.0, -0.5, 0.1)],
		"right_up": [pose(0.65, 0.0, -0.45, 0.1), pose(0.65, 0.0, 0.75, 0.1)],
		"twist_up": [pose(0.65, 0.05, 0.0, 0.8), pose(0.65, 0.05, 0.0, 0.7)],
		"twist_down": [pose(0.65, 0.05, 0.0, -0.4), pose(0.65, 0.05, 0.0, -0.5)],
		"fold": [pose(0.25, 0.3, -0.3, 0.0), pose(0.28, 0.3, -0.3, 0.0)],
	}
	var still := {"left": Vector3(-0.8, 1.4, 0), "right": Vector3(0.8, 1.4, 0)}
	var moving := {"left": Vector3(-0.8, 1.4, 0), "right": Vector3(0.8, 1.4, 0)}
	c.start()
	for step: Dictionary in SoarCalibration.STEPS.slice(0, 8):
		var p: Array = poses[step.id]
		var raws := {"left": p[0], "right": p[1]}
		# Wrong pose (the spread one) held still: nothing, except for the spread step itself.
		if step.id != "spread":
			for i in 90:
				c.feed({"left": spread, "right": spread}, still, DT)
			assert_true(c.current().id == step.id, "%s: spread pose held does not pass" % step.id)
		for i in 90:
			moving.right += Vector3(0.0, 0.01, 0.0)
			c.feed(raws, moving, DT)
		assert_true(c.current().id == step.id, "%s: moving hands record nothing" % step.id)
		# The hands' speed is judged on smoothed positions, which take a moment to settle after moving.
		for i in int((SoarCalibration.HOLD_S + 8.0 * SoarCalibration.SMOOTH_S) / DT):
			c.feed(raws, still, DT)
		assert_true(c.records.has(step.id), "%s recorded after a still hold" % step.id)
	for d in [0.0, -0.5, -0.9, -0.5, 0.0, 0.25, 0.02]:
		var stroke := pose(0.65, 0.05, d, 0.1)
		c.feed({"left": stroke, "right": stroke}, still, DT)
	assert_true(c.done(), "the flap finishes the set-up")
	var r := c.ranges(BODY)
	assert_near(r.left.spread, 0.65, 1e-6, "spread reach")
	assert_near(r.right.fold, 0.28, 1e-6, "folded reach")
	assert_true(r.left.sweep == [-0.5, 0.05, 0.4], "left sweep %s" % [r.left.sweep])
	assert_true(r.right.twist == [-0.5, 0.1, 0.7], "right twist %s" % [r.right.twist])
	assert_near(r.left.dihedral[2], 0.7, 1e-6, "left up from raising it")
	assert_near(r.left.dihedral[0], 0.02 - 0.92, 1e-6, "left down from the flap, deeper than lowering it")
	c.redo()
	assert_true(c.current().id == "flap" and not c.records.has("flap"), "redo goes back a step")


# Regression (the wearer, 2026-12-07: stuck at the sweep step). The puppet's arms show each ghost pose through the real path
# (hand poses -> SoarPilot.calibrate) for a rider who started the set-up facing elsewhere and looks down at the ghost
# (the headset swings about the neck); every step must record, and skipping takes the defaults.
func test_every_set_up_step_records_the_ghost_pose() -> void:
	var pilot := SoarPilot.new()
	pilot.body = BODY
	pilot.cal.yaw = 1.2
	var c := SoarCalibration.new()
	c.start()
	var yaw := -0.5
	var eyes := Vector3(0.3, 1.6, -0.2)
	var look := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, -0.4)
	# Looking down tips the headset about the neck, which stays put.
	var head := Transform3D(look, eyes + Basis(Vector3.UP, yaw) * SoarPilot.NECK - look * SoarPilot.NECK)
	var t := 0.0
	for step: Dictionary in SoarCalibration.STEPS:
		var at := c.step
		for i in 400:
			t += DT
			var flap := [0.9, 0.0, 0.8 * sin(TAU * 0.6 * t), 0.0]
			var ghost: Dictionary = step.ghost
			var left := SoarWingMap.hand_for(eyes, -1, yaw, BODY, ghost.get("left", flap))
			var right := SoarWingMap.hand_for(eyes, 1, yaw, BODY, ghost.get("right", flap))
			pilot.calibrate(c, head, left, right, DT)
			if c.step > at:
				break
		assert_true(c.step > at, "%s recorded (meters %s)" % [step.id, c.meter])
	assert_near(pilot.cal.yaw, yaw, 0.01, "facing taken from the spread arms")
	var skipped := SoarCalibration.new()
	skipped.start()
	for step in SoarCalibration.STEPS:
		skipped.skip()
	assert_true(skipped.done(), "every step can be skipped")
	assert_true(skipped.ranges(BODY) == {"left": SoarWingMap.default_side(BODY), "right": SoarWingMap.default_side(BODY)},
			"skipped steps take the defaults")


# The landing summary counts a thermal as used after THERMAL_USED_S climbing in it; flying through one doesn't count.
func test_flight_log_counts_thermals_circled_not_crossed() -> void:
	var air := SoarAir.new()
	air.thermal_count = 0
	air.thermals = [{"x": 0.0, "z": 0.0, "radius": 80.0, "strength": 3.0, "age": 300.0, "life": 1e9, "base": 0.0}]
	var cases := [["circled for 20 s", 1, func(t: float) -> Vector3: return Vector3(30.0 * cos(t * 0.5), 400.0, 30.0 * sin(t * 0.5))],
			["crossed at 15 m/s", 0, func(t: float) -> Vector3: return Vector3(-150.0 + 15.0 * t, 400.0, 0.0)]]
	for c in cases:
		var log := SoarFlightLog.new()
		for i in 200:
			log.record(c[2].call(i * 0.1), 400.0, air, 0.1)
		assert_true(log.thermals_used() == c[1], "%s: %d thermals used" % [c[0], log.thermals_used()])
		assert_near(log.aloft_s, 20.0, 1e-6, "%s: time aloft" % c[0])


# What a session opens with: the wing set-up until there's a calibration, then the guided flight until it has been
# completed once (a saved calibration alone must not skip it), then free flight.
func test_opening_runs_setup_then_tutorial_until_each_is_done() -> void:
	for c in [[false, false, "setup"], [false, true, "setup"], [true, false, "tutorial"], [true, true, "fly"]]:
		assert_true(SoarPilot.opening(c[0], c[1]) == c[2], "calibrated %s, tutorial done %s: %s" % [c[0], c[1], SoarPilot.opening(c[0], c[1])])


# An airborne start waits for the wings: arms comfortably out (well short of the recorded full spread) and roughly level.
func test_arms_out_releases_the_bird_with_margin() -> void:
	var arm := func(ext: float, dihedral: float) -> Dictionary: return {"ext": ext, "dihedral": dihedral}
	var cases := [["fully spread", 1.0, 0.0, true], ["relaxed at 60%", 0.6, 0.05, true], ["half in", 0.4, 0.0, false],
			["one arm up", 0.9, 0.35, false]]
	for c in cases:
		assert_true(SoarPilot.arms_out({"left": arm.call(c[1], c[2]), "right": arm.call(1.0, 0.0)}) == c[3], c[0])


# Holding the arms out as wings is shoulder work motion tracking can't see: while both are out the hint is at least the
# hold's MET (light, under 3), and motion that already reads higher (flaps) stands; arms down leaves motion alone.
func test_effort_counts_the_held_wings() -> void:
	assert_true(SoarPilot.HOLD_MET < 3.0, "a still glide is light, not moderate")
	var cases := [["arms out, still", 0.8, 1.3, SoarPilot.HOLD_MET], ["arms out, flapping", 0.9, 4.5, 4.5], ["arms down", 0.1, 1.3, 1.3]]
	for c in cases:
		var arms := {"left": {"ext": c[1]}, "right": {"ext": c[1]}}
		assert_near(SoarPilot.effort(arms, c[2]), c[3], 1e-6, c[0])


func test_thermal_core_rises_and_ridge_lifts_the_windward_face_only() -> void:
	var terrain := SoarTerrain.new()
	var air := SoarAir.new(terrain)
	air.wind = Vector3(0, 0, 7)
	air.thermal_count = 1
	air.reset()
	var t: Dictionary = air.thermals[0]
	t.age = 300.0
	var y: float = t.base + 400.0
	var c := air.core(t, y)
	assert_near(air.thermal_lift(t, Vector3(c.x, y, c.y)), t.strength, 0.01, "core")
	assert_true(air.thermal_lift(t, Vector3(c.x + 1.8 * t.radius, y, c.y)) < 0.0, "sink ring")
	var windward := Vector3(1000.0, 0, terrain.crest_z(1000.0) - 0.7 * SoarTerrain.RIDGE_W)
	var lee := Vector3(1000.0, 0, terrain.crest_z(1000.0) + 1.0 * SoarTerrain.RIDGE_W)
	windward.y = terrain.smooth(windward.x, windward.z) + 30.0
	lee.y = terrain.smooth(lee.x, lee.z) + 30.0
	assert_true(air.ridge_lift(windward) > 2.0, "windward %.1f" % air.ridge_lift(windward))
	assert_true(air.ridge_lift(lee) < 0.0, "lee %.1f" % air.ridge_lift(lee))
