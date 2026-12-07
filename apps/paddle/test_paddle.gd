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
# waterline; sliding along the shaft or plunging it slices without force.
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


# The puppet, through its human limits, paddles the lake's buoy loop: every buoy in order and back through the start.
func test_puppet_completes_the_buoy_course() -> void:
	var session := PaddleSession.new()
	session.start("lake", "free")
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
	p.free()
