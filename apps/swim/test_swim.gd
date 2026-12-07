extends Testing

const DT := 1.0 / 90.0
const BACK := Vector3(0, 0, 1)
# Below the default anchor (the shoulders, 1.35 m up in the room) is in the water, above is out.
const UNDER_Y := 1.0
const ABOVE_Y := 1.75


func swimmer() -> SwimSim:
	var sim := SwimSim.new()
	sim.face(Transform3D(Basis.IDENTITY, Vector3(0, 1.6, 0)))
	return sim


# One hand moves at `vel` (room frame) from `from` for `seconds`, palm facing `palm`; the other rests out of the water.
func sweep(sim: SwimSim, from: Vector3, vel: Vector3, palm: Vector3, seconds: float, dt := DT) -> void:
	var head := Transform3D(Basis.IDENTITY, Vector3(0, 1.6, 0))
	var rest := Transform3D(Basis.IDENTITY, Vector3(-0.3, ABOVE_Y, 0))
	for i in int(round(seconds / dt)):
		var hand := Transform3D(SwimCues.facing(palm), from + vel * i * dt)
		sim.step(dt, head, rest, hand, false)


func test_pulling_back_with_the_palm_pushes_the_body_forward_whichever_way_the_room_faces() -> void:
	for yaw in [0.0, PI / 2, PI, -2.0]:
		var sim := swimmer()
		sim.room_yaw = yaw
		sweep(sim, Vector3(0.2, UNDER_Y, -0.5), BACK * 2.0, BACK, 0.35)
		var forward := Basis(Vector3.UP, yaw) * Vector3.FORWARD
		assert_true(sim.body.vel.length() > 0.1, "yaw %s: moved (%s)" % [yaw, sim.body.vel])
		assert_true(sim.body.vel.normalized().dot(forward) > 0.95, "yaw %s: forward %s, vel %s" % [yaw, forward, sim.body.vel])


func test_a_palm_edge_on_to_the_pull_pushes_much_less() -> void:
	var flat := swimmer()
	sweep(flat, Vector3(0.2, UNDER_Y, -0.5), BACK * 2.0, BACK, 0.35)
	var edge := swimmer()
	sweep(edge, Vector3(0.2, UNDER_Y, -0.5), BACK * 2.0, Vector3.RIGHT, 0.35)
	assert_true(-edge.body.vel.z < 0.3 * -flat.body.vel.z, "edge-on %s vs flat %s" % [edge.body.vel.z, flat.body.vel.z])


# Crawl and butterfly bring the arm forward through the air: that costs nothing. The same move under water brakes.
func test_recovery_out_of_the_water_gives_no_backward_force() -> void:
	var air := swimmer()
	air.body.vel = Vector3(0, 0, -1.0)
	sweep(air, Vector3(0.2, ABOVE_Y, 0.2), Vector3.FORWARD * 2.0, Vector3.FORWARD, 0.35)
	var water := swimmer()
	water.body.vel = Vector3(0, 0, -1.0)
	sweep(water, Vector3(0.2, UNDER_Y, 0.2), Vector3.FORWARD * 2.0, Vector3.FORWARD, 0.35)
	assert_true(air.hands.right.force == Vector3.ZERO, "no water force on a hand in the air: %s" % air.hands.right.force)
	assert_true(water.body.vel.z > air.body.vel.z + 0.1, "the underwater return brakes: %s vs %s" % [water.body.vel.z, air.body.vel.z])


# The shapes the ghost and the puppet use, swum with exact kinematics, come out as their own stroke with no tips.
func test_strokes_are_classified_and_clean_ones_get_no_tips() -> void:
	for kind in ["crawl", "breast", "fly"]:
		var sim := swimmer()
		SwimCues.swim(sim, kind, 12.0, DT)
		var counts := sim.strokes.counts()
		assert_true(counts.get(kind, 0) >= 4, "%s: counted %s" % [kind, counts])
		assert_true(counts.get(kind, 0) >= 0.8 * sim.strokes.strokes.size(), "%s mostly %s: %s" % [kind, kind, counts])
		var tips := sim.strokes.strokes.slice(2).map(func(s: Dictionary) -> String: return s.tip)
		assert_true(tips.all(func(t: String) -> bool: return t == ""), "%s tips: %s" % [kind, tips])


func test_a_crawl_recovered_under_water_is_told_to_recover_over_it() -> void:
	var sim := swimmer()
	SwimCues.swim(sim, "crawl", 8.0, DT, Vector3.DOWN)
	var last: Dictionary = sim.strokes.strokes[-1]
	assert_true(last.kind == "crawl", "still a crawl: %s" % last.kind)
	assert_true(not last.recovery, "recovery marked as under water")
	assert_true("air" in last.tip, "tip: %s" % last.tip)


func test_breath_drains_under_water_and_refills_on_the_surface() -> void:
	var b := SwimBody.new()
	b.hold_s = 20.0
	for i in int(10.0 / DT):
		b.step(DT, Vector3.ZERO, true, -1.0)
	assert_near(b.breath, 0.5, 0.02, "half a hold used")
	for i in int(SwimBody.REFILL_S / DT) + 1:
		b.step(DT, Vector3.ZERO, false, 0.3)
	assert_near(b.breath, 1.0, 0.001, "full again")


func test_running_out_of_breath_costs_score_and_floats_you_up_even_when_diving() -> void:
	var b := SwimBody.new()
	b.hold_s = 5.0
	b.pos.y = -4.0
	b.score = 100.0
	var eye := func() -> float: return b.pos.y + 0.25
	var t := 0.0
	while not b.surfacing and t < 10.0:
		b.step(DT, Vector3.ZERO, true, eye.call())
		t += DT
	assert_true(b.surfacing, "out of breath after %s s" % t)
	while b.surfacing and t < 40.0:
		b.step(DT, Vector3.ZERO, true, eye.call())
		t += DT
	assert_true(not b.surfacing and eye.call() >= 0.0, "back at the surface after %.1f s (y %.2f)" % [t, b.pos.y])
	assert_true(b.score < 100.0, "score cost: %s" % b.score)


func test_the_puppet_swims_two_lengths() -> void:
	var sim := swimmer()
	var pool := SwimPool.new()
	pool.start(sim)
	var p := Puppet.new()
	p.room_frame = true
	p.start_puppet()
	sim.face(p.out.head)
	var t := 0.0
	while pool.lengths < 2 and t < 120.0:
		SwimCues.drive(p, sim, "crawl")
		p.step(1.0 / 60.0)
		sim.step(1.0 / 60.0, p.out.head, p.out.left, p.out.right, false)
		pool.update(sim, 1.0 / 60.0)
		t += 1.0 / 60.0
	assert_true(pool.lengths >= 2, "lengths %d in %.0f s, at z %.1f" % [pool.lengths, t, sim.body.pos.z])
	assert_true(pool.times.size() >= 2 and pool.times.all(func(s: float) -> bool: return s > 10.0 and s < 60.0), "length times %s" % [pool.times])
	p.free()
	pool.free()


func test_distance_swum_does_not_depend_on_the_tick_rate() -> void:
	var dist := []
	for hz in [45.0, 90.0, 144.0]:
		var sim := swimmer()
		SwimCues.swim(sim, "crawl", 10.0, 1.0 / hz)
		dist.append(sim.body.pos.length())
	assert_true(dist[1] > 5.0, "swam somewhere: %s" % [dist])
	assert_near(dist[0] / dist[1], 1.0, 0.02, "45 vs 90 Hz %s" % [dist])
	assert_near(dist[2] / dist[1], 1.0, 0.02, "144 vs 90 Hz %s" % [dist])


# Interval sets rest at the wall: the swimmer hangs there until the send-off, so every length is a whole pool.
func test_interval_rests_hold_you_at_the_wall_and_every_length_is_a_whole_pool() -> void:
	var sim := swimmer()
	var pool := SwimPool.new()
	pool.set_name = "4 x 1 length on 1:00"
	pool.start(sim)
	var head := Transform3D(Basis.IDENTITY, sim.anchor + Vector3.UP * sim.shoulder_drop)
	var dt := 1.0 / 60.0
	var drift := 0.0
	var rested := 0.0
	for i in int(200.0 / dt):
		var t := i * dt
		var hands := ["left", "right"].map(func(s: String) -> Transform3D: return SwimCues.room_pose(sim, SwimCues.hand("crawl", s, t)))
		var was := pool.resting
		var z := sim.body.pos.z
		sim.step(dt, head, hands[0], hands[1], false)
		pool.update(sim, dt)
		drift = maxf(drift, absf(sim.body.pos.z - z) if was and pool.resting else 0.0)
		rested += dt if pool.resting else 0.0
	var whole := (SwimPool.LENGTH - 2.0 * SwimPool.TOUCH_M) / sim.body.speed_cap
	assert_true(pool.rep >= 3, "reps done: %d" % pool.rep)
	assert_true(rested > 60.0, "rested %.0f s" % rested)
	assert_true(drift < 1e-6, "moved %.3f m in one tick while resting" % drift)
	assert_true(pool.times.all(func(s: float) -> bool: return s >= whole), "length times %s (a whole pool takes >= %.1f s)" % [pool.times, whole])
	assert_true(pool.splits.all(func(m: float) -> bool: return m >= SwimPool.LENGTH - 2.0 * SwimPool.TOUCH_M - 0.2), "length distances %s" % [pool.splits])
	pool.free()


func test_a_session_ends_at_its_goal() -> void:
	for c in [["10 min", 0.5, 600.0], ["500 m", 1.25, 400.0], ["250 m", 1.0, 250.0]]:
		var s := SwimSession.new()
		s.start(c[0])
		var t := 0.0
		while not s.done() and t < 2000.0:
			s.update(0.1, c[1])
			t += 0.1
		assert_near(t, c[2], 0.15, "%s at %s m/s" % [c[0], c[1]])
	var open := SwimSession.new()
	open.start("open")
	open.update(5000.0, 2.0)
	assert_true(not open.done(), "an open swim goes on")
