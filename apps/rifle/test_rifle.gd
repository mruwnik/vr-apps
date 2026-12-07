extends Testing

# Physics ticks at the headset's refresh, clamped to these.
const TICK_HZ := [72.0, 90.0, 144.0]


func run(w: RifleWorld, seconds: float, hz: float) -> void:
	for i in int(round(seconds * hz)):
		w.step(1.0 / hz)


func quiet_world() -> RifleWorld:
	var w := RifleWorld.new()
	w.auto = false
	return w


func events(w: RifleWorld, kind: String) -> Array:
	return w.log.filter(func(e: Dictionary) -> bool: return e.kind == kind)


# The bore is tilted up so that the trajectory crosses the sight line exactly at the zero distance.
func test_zero_puts_the_bullet_on_the_sight_line_at_the_zero_distance() -> void:
	for c in [[0.03, 50.0, 340.0], [0.05, 100.0, 340.0], [0.03, 25.0, 250.0]]:
		var h: float = c[0]
		var zero: float = c[1]
		var speed: float = c[2]
		var theta := RifleSim.zero_angle(h, zero, speed)
		var v := Vector3(0, sin(theta), -cos(theta)) * speed
		var t := zero / v.length() / cos(theta)
		var p := RifleSim.bullet_at(Vector3(0, -h, 0), v, t)
		assert_near(p.z, -zero, 0.01, "%s reaches the zero" % [c])
		assert_near(p.y, 0.0, 0.002, "%s on the sight line at the zero" % [c])


# Same shot, same target, any tick rate: the hit happens at the same time and place.
func test_hits_do_not_depend_on_the_tick_rate() -> void:
	for kind in ["plate", "clay", "runner"]:
		var results := []
		for hz: float in TICK_HZ:
			var w := quiet_world()
			var target := w.add_target(make_target(kind))
			var aim := RifleSim.intercept(Vector3(0, 1.5, 0), w.muzzle_ms, func(t: float) -> Vector3: return w.target_at(target, t), w.time)
			w.shoot(Vector3(0, 1.5, 0), aim)
			run(w, 1.0, hz)
			var hits := events(w, "hit")
			assert_true(hits.size() == 1, "%s at %s Hz: %d hits" % [kind, hz, hits.size()])
			results.append(hits[0] if hits.size() == 1 else {})
		for r: Dictionary in results.slice(1):
			assert_near(r.get("time", INF), results[0].get("time", 0.0), 2e-4, "%s hit time" % kind)
			assert_near(r.get("pos", Vector3.INF).distance_to(results[0].get("pos", Vector3.ZERO)), 0.0, 0.005, "%s hit point" % kind)


func make_target(kind: String) -> Dictionary:
	match kind:
		"plate":
			return RifleWorld.plate(Vector3(2.0, 1.0, -80.0), 0.0)
		"clay":
			return RifleWorld.clay(Vector3(-20.0, 0.5, -30.0), Vector3(18.0, 9.0, 2.0), 0.0, "crosser")
	return RifleWorld.runner(Vector3(-10.0, 0.0, -45.0), 4.0, 0.0)


# Drop is real: aimed flat at a plate 100 m out with the bore level, the bullet lands under it, by what gravity says.
# The miss is told about the plate aimed at, not a nearer one the bullet passed on the way.
func test_a_level_shot_drops_by_gravity() -> void:
	for hz: float in TICK_HZ:
		var w := quiet_world()
		w.add_target(RifleWorld.plate(Vector3(2.5, 0.9, -25.0), 0.0))
		w.add_target(RifleWorld.plate(Vector3(0.0, 1.5, -100.0), 0.0))
		w.shoot(Vector3(0, 1.5, 0), Vector3.FORWARD)
		run(w, 1.0, hz)
		var near := events(w, "near")
		assert_true(near.size() == 1 and events(w, "hit").is_empty(), "%s Hz: a near miss" % hz)
		var t := 100.0 / w.muzzle_ms
		assert_near(near[0].get("off", Vector3.ZERO).y, -0.5 * RifleSim.G * t * t, 0.01, "%s Hz: low by the drop" % hz)


# A crossing clay shot straight at (no lead) is missed behind it, and the near miss says by how much.
func test_shooting_at_a_crosser_without_lead_misses_behind() -> void:
	var w := quiet_world()
	var c := w.add_target(RifleWorld.clay(Vector3(-20.0, 0.5, -30.0), Vector3(18.0, 9.0, 0.0), 0.0, "crosser"))
	run(w, 0.8, 90.0)
	var at := w.target_at(c, w.time)
	w.shoot(Vector3(0, 1.5, 0), (at - Vector3(0, 1.5, 0)).normalized())
	run(w, 0.5, 90.0)
	var near := events(w, "near")
	assert_true(events(w, "hit").is_empty() and near.size() == 1, "missed")
	assert_true(near[0].get("lead", 0.0) < -1.0, "behind by more than a metre: %s" % near[0].get("lead"))


# A bullet into the field kicks up dust where it lands; into the pond, a splash.
func test_misses_land_on_the_ground_or_the_water() -> void:
	var w := quiet_world()
	w.shoot(Vector3(0, 1.5, 0), Vector3(0, -0.1, -1).normalized())
	w.shoot(Vector3(0, 1.5, 0), (RifleWorld.POND_AT + Vector3(0, -1.5, 0)).normalized())
	run(w, 1.0, 90.0)
	var impacts := events(w, "impact")
	assert_true(impacts.size() == 2, "two impacts")
	assert_true(impacts.map(func(e: Dictionary) -> String: return e.on) == ["ground", "water"], "%s" % [impacts.map(func(e: Dictionary) -> String: return e.on)])
	assert_near(impacts[0].pos.y, 0.0, 0.01, "on the ground")


# The game is winnable: a perfect shooter (intercept aim, one shot per target) clears every stage of a round.
func test_a_perfect_shooter_clears_every_stage() -> void:
	for level in [1, 3, 6]:
		for hz: float in TICK_HZ:
			var w := RifleWorld.new()
			w.seed_with(7)
			w.start_round(level)
			var shot := {}
			var muzzle := Vector3(0, 1.5, 0)
			while not w.round_over() and w.time < 400.0:
				for t: Dictionary in w.targets:
					if not t.alive or shot.has(t.id) or w.time < t.t0 + 0.25:
						continue
					shot[t.id] = true
					w.shoot(muzzle, RifleSim.intercept(muzzle, w.muzzle_ms, func(s: float) -> Vector3: return w.target_at(t, s), w.time))
				w.step(1.0 / hz)
			assert_true(w.round_over(), "level %d %s Hz: round ends" % [level, hz])
			var missed := w.log.filter(func(e: Dictionary) -> bool: return e.kind in ["lost", "near"])
			assert_true(missed.is_empty() and w.hits == w.launched, "level %d %s Hz: %d of %d hit, %s" % [level, hz, w.hits, w.launched, missed.slice(0, 3)])


func test_bolt_action_needs_a_cycle_between_shots_and_semi_does_not() -> void:
	var bolt := RifleAction.new("bolt")
	assert_true(bolt.fire() and not bolt.fire(), "bolt: one shot, then dry")
	bolt.work(1.0)
	assert_true(not bolt.fire(), "bolt open: no shot")
	bolt.work(0.0)
	assert_true(bolt.fire(), "cycled: fires")
	assert_true(bolt.mag == RifleAction.CAPACITY["bolt"] - 2, "two rounds fed from the magazine")
	bolt.fire()
	bolt.refill()
	assert_true(not bolt.ready(), "a refill leaves the fired case for the bolt")
	bolt.work(1.0)
	bolt.work(0.0)
	assert_true(bolt.ready() and bolt.mag == RifleAction.CAPACITY["bolt"] - 1, "cycled after the refill: no live round lost")
	var semi := RifleAction.new("semi")
	for i in RifleAction.CAPACITY["semi"]:
		assert_true(semi.fire(), "semi shot %d" % i)
	assert_true(not semi.fire(), "semi empty")
	semi.refill()
	assert_true(semi.fire(), "refilled")


# The rear hand holds a pistol grip at the shared grip angle (PistolPose), alone and with the front hand on the
# fore-end, where the barrel runs from the rear fist to the front palm and rolls with the pistol's top. Letting go of
# the front keeps the rifle where it was relative to the rear hand.
func test_rear_hand_holds_a_pistol_grip_alone_and_with_the_front_hand() -> void:
	var rear := Transform3D(Basis.from_euler(Vector3(0.3, 0.2, 0.1)), Vector3(0.2, 1.3, -0.2))
	var front := Transform3D(Basis.from_euler(Vector3(-0.2, 0.5, 0.0)), Vector3(0.05, 1.38, -0.55))
	for deg: float in [95.0, PistolPose.DEFAULT_DEG, 125.0]:
		var pistol := rear * PistolPose.frame(deg)
		var alone := RifleFrame.one_hand(rear, RifleFrame.default_offset(deg))
		assert_near(alone.basis.z.angle_to(pistol.basis.z), 0.0, 1e-4, "%s deg: barrel along the pistol's" % deg)
		assert_near(alone.basis.y.angle_to(pistol.basis.y), 0.0, 1e-4, "%s deg: top up the pistol's" % deg)
		var f := RifleFrame.two_hand(rear, front, deg)
		var along := (front * RifleFrame.PALM - alone.origin).normalized()
		var top := pistol.basis.y - along * along.dot(pistol.basis.y)
		assert_near((-f.basis.z).angle_to(along), 0.0, 1e-4, "%s deg: barrel along the palms" % deg)
		assert_near(f.origin.distance_to(alone.origin), 0.0, 1e-5, "%s deg: same grip" % deg)
		assert_near(f.basis.y.angle_to(top), 0.0, 1e-4, "%s deg: rolls with the pistol" % deg)
		var offset := RifleFrame.offset_from(rear, f)
		var moved := Transform3D(Basis.from_euler(Vector3(0.1, -0.4, 0.2)), Vector3(0.1, 1.2, 0.0))
		var one := RifleFrame.one_hand(moved, offset)
		assert_near((moved.affine_inverse() * one).origin.distance_to((rear.affine_inverse() * f).origin), 0.0, 1e-5, "%s deg: same place in the hand" % deg)


func test_a_new_game_or_round_forgets_the_last_shot() -> void:
	for begin: Callable in [func(w: RifleWorld) -> void: w.new_game(), func(w: RifleWorld) -> void: w.start_round()]:
		var w := quiet_world()
		w.last = {"target": "plate", "points": 0, "moving": false, "lead": 0.0, "side": 0.3, "rise": -0.2, "d": 0.4}
		begin.call(w)
		assert_true(w.last.is_empty(), "%s" % [w.last])


# A finished round leaves its result up: the START gong comes back only after RESULT_S, so a shot still on its way
# (or a quick trigger) can't wipe the result by starting the next round. The round's seconds go with its end.
func test_the_gong_waits_after_a_round_so_its_result_can_be_read() -> void:
	var w := RifleWorld.new()
	w.start_round()
	run(w, 2.0, 90.0)
	w.stage = RifleWorld.STAGES.size() - 1
	w.end_stage()
	var ends := events(w, "round_end")
	assert_true(ends.size() == 1 and ends[0].seconds > 1.9, "the round's end with its length: %s" % [ends])
	run(w, RifleWorld.RESULT_S - 0.1, 90.0)
	assert_true(w.targets.is_empty(), "no gong while the result shows: %s" % [w.targets.map(func(t: Dictionary) -> String: return t.kind)])
	run(w, 0.2, 90.0)
	assert_true(w.targets.size() == 1 and w.targets[0].kind == "start", "then the gong: %s" % [w.targets.map(func(t: Dictionary) -> String: return t.kind)])
