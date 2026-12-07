extends Testing

const DT := 1.0 / 90.0
const CRUISE := {"rate": 65.0}


func paddle(boat: PaddleBoat, seconds: float, stroke: Dictionary, dt := DT, from_s := 0.0) -> void:
	var t := from_s
	for i in int(round(seconds / dt)):
		t += dt
		var hands := PaddleStroke.hands(t, stroke)
		boat.step(dt, hands.left, hands.right)


func heading_deg(boat: PaddleBoat) -> float:
	return rad_to_deg(boat.yaw)


# A blade face-on to its motion through the water pushes back with 0.5 rho Cd A v^2, only on the part under the
# waterline; sliding along the shaft or plunging it slices without force. A flick no arm could drive through real
# water (wands meet no resistance) pushes no harder than a sprinter's peak.
func test_blade_force_opposes_its_motion_through_water_by_the_area_under_it() -> void:
	var k := 0.5 * PaddleBoat.WATER * PaddleBoat.BLADE_CD * PaddleBoat.PRESETS.kayak.blade_area
	# [tip y, root y, velocity relative to the water, expected force]; the shaft runs along +X.
	var cases := [
		[-0.4, -0.1, Vector3(0, 0, 2), Vector3(0, 0, -4 * k)],
		[-0.4, -0.1, Vector3(0, 0, -1), Vector3(0, 0, k)],
		[-0.2, 0.2, Vector3(0, 0, 2), Vector3(0, 0, -2 * k)],
		[0.1, 0.4, Vector3(0, 0, 2), Vector3.ZERO],
		[-0.4, -0.1, Vector3(3, 0, 0), Vector3.ZERO],
		[-0.4, -0.1, Vector3(0, -3, 0), Vector3.ZERO],
		[-0.4, -0.1, Vector3(0, 0, 20), Vector3(0, 0, -PaddleBoat.MAX_FORCE_N)],
	]
	for c in cases:
		var tip := Vector3(1.0, c[0], 0.0)
		var root := Vector3(0.6, c[1], 0.0)
		var f := PaddleBoat.blade_force(tip, root, PaddleBoat.PRESETS.kayak.blade_area, c[2])
		assert_true(f.is_equal_approx(c[3]), "tip y %s root y %s moving %s: %s, want %s" % [c[0], c[1], c[2], f, c[3]])


# The first stroke from rest turns the bow a little (nothing in the hull corrects it), after which alternating strokes
# hold the heading.
func test_forward_strokes_propel_straight_ahead() -> void:
	var boat := PaddleBoat.new()
	paddle(boat, 10.0, CRUISE)
	var settled := heading_deg(boat)
	var from := boat.pos
	paddle(boat, 10.0, CRUISE, DT, 10.0)
	var went := boat.pos - from
	assert_true(went.length() > 15.0, "10 s of cruising strokes go %.1f m" % went.length())
	assert_true(went.normalized().dot(boat.forward()) > 0.98, "ahead, along the bow: %s vs %s" % [went.normalized(), boat.forward()])
	assert_near(heading_deg(boat), settled, 3.0, "heading holds")
	assert_true(boat.forward_speed() > 1.5, "cruising at %.2f m/s" % boat.forward_speed())


# Strokes on the right push the bow left (positive yaw), on the left to the right; a wide sweep turns more than a
# forward stroke on the same side.
func test_one_sided_strokes_turn_the_boat() -> void:
	var turned := {}
	for name in ["right", "left", "right sweep"]:
		var boat := PaddleBoat.new()
		var stroke := {"rate": 50.0, "skip": "left" if name.begins_with("right") else "right", "sweep": 1.0 if name.ends_with("sweep") else 0.0}
		paddle(boat, 8.0, stroke)
		turned[name] = heading_deg(boat)
	assert_true(turned.right > 20.0, "right strokes turn left: %.0f deg" % turned.right)
	assert_true(turned.left < -20.0, "left strokes turn right: %.0f deg" % turned.left)
	assert_true(turned["right sweep"] > 1.3 * turned.right, "sweeps turn more: %.0f vs %.0f deg" % [turned["right sweep"], turned.right])


func test_reverse_strokes_brake() -> void:
	var coasting := PaddleBoat.new()
	var braking := PaddleBoat.new()
	for b: PaddleBoat in [coasting, braking]:
		b.vel = Vector3(0, 0, -2.5)
	paddle(coasting, 4.0, {"rate": 0.0})
	paddle(braking, 4.0, {"rate": 50.0, "reverse": true})
	assert_true(braking.forward_speed() < 0.5 * coasting.forward_speed(),
			"braked to %.2f m/s, coasted to %.2f" % [braking.forward_speed(), coasting.forward_speed()])


# Sea kayaks sprint at about 2.5-3 m/s: an all-out stroke within human hand speeds tops out there, and a relaxed one
# (50 a minute) tours at 1.5-2.
func test_top_speed_is_a_sea_kayak_sprint() -> void:
	var sprint := PaddleBoat.new()
	var easy := PaddleBoat.new()
	paddle(sprint, 60.0, {"rate": PaddleStroke.SPRINT_RATE})
	paddle(easy, 60.0, {"rate": 50.0})
	assert_near(sprint.forward_speed(), 2.75, 0.25, "sprint m/s")
	assert_near(easy.forward_speed(), 1.6, 0.3, "easy m/s")
	var fastest := PaddleStroke.peak_hand_speed({"rate": PaddleStroke.SPRINT_RATE})
	assert_true(fastest < 6.0, "sprint hands within the puppet's human limit: %.1f m/s" % fastest)


func test_physics_is_tick_rate_invariant() -> void:
	var runs := []
	for hz in [72, 90, 144]:
		var boat := PaddleBoat.new()
		paddle(boat, 15.0, {"rate": 55.0, "sweep": 0.4, "skip": ""}, 1.0 / hz)
		runs.append(boat)
	for b: PaddleBoat in runs:
		assert_true(b.pos.distance_to(runs[1].pos) < 0.02 * runs[1].pos.length(), "position %s vs %s at 90 Hz" % [b.pos, runs[1].pos])
		assert_near(heading_deg(b), heading_deg(runs[1]), 1.5, "heading deg")


# Wands put down and picked up, or a tracking jump, teleport the hands: no stroke, no rate, no shove.
func test_hand_jumps_are_not_strokes() -> void:
	var boat := PaddleBoat.new()
	var meter := PaddleMeter.new()
	var out := PaddleStroke.hands(0.0, {"rate": 0.0})
	var dipped := PaddleStroke.paddle_at(1, 0.5, {})
	var deep := PaddleStroke.pose(dipped)
	for i in 270:
		var h: Dictionary = out if (i / 45) % 2 == 0 else deep
		boat.step(DT, h.left, h.right)
		meter.update(DT, boat)
	assert_true(meter.strokes == 0, "strokes %d" % meter.strokes)
	assert_true(meter.rate() == 0.0, "rate %.0f" % meter.rate())
	assert_true(boat.vel.length() < 0.05, "boat moved at %.2f m/s" % boat.vel.length())


# What the meter makes of a minute of hands: real strokes count and need no coaching; a gentle pull at a crawl still
# counts (it moves the boat); short ones get "reach", hands that never dip a blade get "dip".
func test_meter_counts_every_pull_and_coaches_what_misses() -> void:
	var cases := [
		["cruise", CRUISE, 0.0, true, ""],
		["crawl", {"rate": 10.0}, 0.0, true, ""],
		["short", {"rate": 65.0, "reach_left": 0.0, "reach_right": 0.0}, 0.0, true, "reach"],
		["waving", CRUISE, 0.6, false, "dip"],
	]
	for c in cases:
		var boat := PaddleBoat.new()
		var meter := PaddleMeter.new()
		var t := 0.0
		for i in int(60.0 / DT):
			t += DT
			var hands := PaddleStroke.hands(t, c[1])
			boat.step(DT, hands.left + Vector3.UP * c[2], hands.right + Vector3.UP * c[2])
			meter.update(DT, boat)
		assert_true((meter.strokes > 0) == c[3], "%s: %d strokes at %.2f m/s" % [c[0], meter.strokes, boat.forward_speed()])
		assert_true(meter.coach() == c[4], "%s: coach '%s', want '%s' (arc %.0f°)" % [c[0], meter.coach(), c[4], meter.arc_deg])


# One stroke far harder than the rest (a sweep, the first from rest) leaves the shown power where the steady strokes
# put it.
func test_power_shrugs_off_a_lone_hard_stroke() -> void:
	var meter := PaddleMeter.new()
	var boat := PaddleBoat.new()
	var works := [40.0, 40.0, 40.0, 40.0, 40.0, 40.0, 400.0, 40.0]
	for i in works.size():
		var side := 1.0 if i % 2 == 0 else -1.0
		boat.blades = [{"tip": Vector3.ZERO, "submerged": 0.0, "work": 0.0}, {"tip": Vector3.ZERO, "submerged": 0.0, "work": 0.0}]
		for k in 45:
			var b := {"tip": Vector3(side * 0.8, -0.2, -1.0 + 1.2 * k / 44.0), "submerged": 0.6 if k < 44 else 0.0, "work": works[i] / 43.0 if k < 44 else 0.0}
			boat.blades[0 if side < 0.0 else 1] = b
			meter.update(DT, boat)
	assert_near(meter.power, 40.0 / (45.0 * DT), 5.0, "W after %s J strokes" % [works])


# While strokes land, effort is half the arm motion's MET and half the stroke power's (25% efficiency, 1.17 W/kg per
# MET above rest); with the blades out for a while there is no estimate of the app's own (NAN), motion alone counts.
func test_effort_blends_motion_and_stroke_power_while_strokes_land() -> void:
	var cases := [
		[47.0, 6.0, 0.5, 0.5 * 6.0 + 0.5 * (Effort.REST + 47.0 / 0.25 / (1.17 * 75.0))],
		[0.0, 3.0, 0.5, 0.5 * 3.0 + 0.5 * Effort.REST],
		[47.0, 6.0, PaddleMeter.FRESH_S + 0.5, NAN],
	]
	for c in cases:
		var m := PaddleMeter.new()
		m.power = c[0]
		m.last_catch = 10.0
		m.time = 10.0 + c[2]
		var met := m.met(c[1], 75.0)
		assert_true(is_nan(met) if is_nan(c[3]) else is_equal_approx(met, c[3]), "%s W, motion %s, %s s after a catch: %s, want %s" % [c[0], c[1], c[2], met, c[3]])


# A straight stroke's yaw wiggle (about 0.1 rad/s) and its surge leave the view open; a hard turn or a bump into a
# rock closes it.
func test_vignette_ignores_stroke_wiggle_but_not_turns_or_bumps() -> void:
	var cases := [[0.1, 0.8, false], [0.6, 0.0, true], [0.0, 25.0, true]]
	for c in cases:
		var v := SoarComfort.new()
		v.turn_deadzone = PaddleApp.TURN_DEADZONE
		v.accel_from = PaddleApp.ACCEL_FROM
		var level := 0.0
		for i in 30:
			level = v.feel(c[0], c[1], DT)
		assert_true((level > 0.05) == c[2], "turn %s rad/s, accel %s m/s2: level %.2f" % [c[0], c[1], level])
		v.free()


# The finish sums up the paddler's own pace: the average split is through the water, as the live one is, so a river's
# current doesn't flatter it; intervals say which blocks were on their target split.
func test_finish_sums_up_pace_through_the_water_and_intervals_on_target() -> void:
	var session := PaddleSession.new()
	session.start("river", "intervals", "kayak", 1.5, {"count": 2, "hard_s": 10.0, "easy_s": 10.0, "hard_split": 400.0, "easy_split": 60.0})
	var stage := session.seat.affine_inverse()
	var speeds := 0.0
	var t := 0.0
	while not session.over and t < 60.0:
		t += DT
		var h := PaddleStroke.hands(t, CRUISE)
		session.tick(DT, Transform3D(Basis.IDENTITY, stage * h.left), Transform3D(Basis.IDENTITY, stage * h.right))
		speeds += session.boat.forward_speed() * DT if session.running else 0.0
	var avg := RegEx.create_from_string("avg (\\d+):(\\d+) /500m through the water").search(session.result)
	assert_near(int(avg.strings[1]) * 60 + int(avg.strings[2]), session.clock / speeds * 500.0, 1.0, session.result)
	assert_true(session.result.contains("on target: hard 2/2   easy 0/2"), session.result)


# The puppet, through its human limits, paddles the lake's buoy loop: every buoy in order and back through the start,
# which ends a 1-lap free outing.
func test_puppet_completes_the_buoy_course() -> void:
	var session := PaddleSession.new()
	session.start("lake", "free", "kayak", 0.0, {}, 1)
	var app := {"session": session}
	var p := Puppet.new()
	p.room_frame = true
	p.rng.seed = 1
	p.start_puppet()
	var limit_s := 600.0
	var t := 0.0
	while session.course.laps < 1 and t < limit_s:
		PaddleCues.run(p, app)
		p.step(DT)
		session.tick(DT, p.out.left, p.out.right)
		t += DT
	assert_true(session.course.laps >= 1, "lap done in %.0f s; reached buoy %d at %s" % [t, session.course.next, session.boat.pos.round()])
	assert_true(session.meter.strokes > 50, "by paddling: %d strokes" % session.meter.strokes)
	assert_true(session.over and session.result.begins_with("FINISH"), "a free outing of 1 lap ends there: '%s'" % session.result)
	p.free()
