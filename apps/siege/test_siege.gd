extends Testing

const DT := 1.0 / 90.0
# Physics ticks at the headset's refresh, clamped to these.
const TICK_HZ := [72.0, 90.0, 144.0]
const SIEGE := preload("res://siege/siege.gd")
const BAT := {"radius": 0.05, "length": 0.7}
const PIVOT := Vector3(0.0, 1.4, 0.3)


func blank() -> SiegeWorld:
	var w := SiegeWorld.new()
	w.auto = false
	w.barrels = []
	w.catapults = [SiegeWorld.make_catapult(0, 0.0, 80.0 / w.distance)]
	w.place(w.catapults[0])
	w.start()
	return w


func run(w: SiegeWorld, seconds: float, bat := {}) -> void:
	for i in int(round(seconds / DT)):
		w.step(DT, bat)


func barrel_at(x: float) -> Dictionary:
	return {"cat": -1, "pos": Vector3(x, 0.45, -20.0), "alive": true, "boom_in": 0.0}


func alive_flags(w: SiegeWorld) -> Array:
	return w.barrels.map(func(b: Dictionary) -> bool: return b.alive)


# The wand swung flat about a shoulder: the bat sticks out `arm` past the pivot, -Z pointing away from it.
func wand_at(pivot: Vector3, arm: float, yaw: float) -> Transform3D:
	var basis := Basis(Vector3.UP, yaw)
	return Transform3D(basis, pivot + basis * Vector3(0.0, 0.0, -arm))


# Swings from `yaw0` at `omega` rad/s for `seconds`, one tick of `dt` at a time. Unhit bombs hang still so gravity
# stays out of the sums.
func swing(w: SiegeWorld, pivot: Vector3, arm: float, omega: float, yaw0: float, seconds: float, dt: float, bat := BAT) -> void:
	var held := w.bombs.map(func(b: Dictionary) -> Array: return [b, b.pos])
	for k in int(round(seconds / dt)):
		for h: Array in held:
			if not h[0].armed:
				h[0].pos = h[1]
				h[0].vel = Vector3.ZERO
		var motion := bat.merged({"from": wand_at(pivot, arm, yaw0 + omega * dt * k), "to": wand_at(pivot, arm, yaw0 + omega * dt * (k + 1)), "dt": dt})
		w.step(dt, motion)


func hits(w: SiegeWorld) -> Array:
	return w.events.filter(func(e: Dictionary) -> bool: return e.kind == "hit")


# A bomb hanging `along` m down the bat from the pivot at yaw 0, `off` m above the swing plane.
func hanging_bomb(w: SiegeWorld, pivot: Vector3, along: float, off: float) -> Dictionary:
	return w.add_bomb(pivot + Vector3(0.0, off, -along), Vector3.ZERO, 9.0)


func test_fast_swings_hit_and_send_the_bomb_off_at_the_contact_point_speed() -> void:
	for hz: float in TICK_HZ:
		var dt := 1.0 / hz
		# omega in rad/s, arm = wand ring distance from the pivot (0 = pure wrist flick), along = bomb distance from the pivot
		for c in [[5.0, 0.5, 0.8], [15.0, 0.5, 0.8], [25.0, 0.5, 1.15], [25.0, 0.5, 0.55], [20.0, 0.0, 0.3], [20.0, 0.0, 0.65]]:
			var omega: float = c[0]
			var arm: float = c[1]
			var along: float = c[2]
			var w := blank()
			var b := hanging_bomb(w, PIVOT, along, 0.0)
			swing(w, PIVOT, arm, -omega, 0.6, 0.33, dt)
			assert_true(hits(w).size() == 1 and w.score == 1 and b.armed, "%s Hz omega %s arm %s along %s: %d hits" % [hz, omega, arm, along, hits(w).size()])
			# The bat's side meets the bomb before its axis would, at the angle whose sine is reach / along.
			var reach: float = BAT.radius + SiegeSim.BOMB_R
			var turned := asin(reach / along)
			var out: Vector3 = hits(w)[0].out
			var expected := (1.0 + SiegeSim.RESTITUTION) * omega * sqrt(along * along - reach * reach)
			assert_near(out.length(), expected, 0.02 * expected, "omega %s along %s speed" % [omega, along])
			assert_near(rad_to_deg(out.angle_to(Vector3(cos(turned), 0.0, -sin(turned)))), 0.0, 1.5, "omega %s along %s direction %s" % [omega, along, out])


func test_edge_hits_leave_along_the_contact_normal_and_a_hair_past_the_edge_misses() -> void:
	for hz: float in TICK_HZ:
		var dt := 1.0 / hz
		var reach := BAT.radius + SiegeSim.BOMB_R
		for c in [[0.0, true], [0.5 * reach, true], [0.9 * reach, true], [-0.9 * reach, true], [reach + 0.01, false]]:
			var off: float = c[0]
			var w := blank()
			hanging_bomb(w, PIVOT, 0.9, off)
			swing(w, PIVOT, 0.5, -10.0, 0.4, 0.22, dt)
			assert_true(hits(w).size() == (1 if c[1] else 0), "%s Hz off %.3f: %d hits" % [hz, off, hits(w).size()])
			if not c[1]:
				continue
			var lift := rad_to_deg(asin(hits(w)[0].out.normalized().y))
			var expected := rad_to_deg(asin(off / reach))
			assert_near(lift, expected, 6.0, "%s Hz off %.3f lift" % [hz, off])


func test_bat_size_follows_its_settings() -> void:
	for hz: float in TICK_HZ:
		var dt := 1.0 / hz
		# radius, length, bomb distance from the pivot (ring at 0.5), bomb height off the swing plane, hit
		for c in [[0.03, 0.6, 0.9, 0.10, true], [0.03, 0.6, 0.9, 0.12, false], [0.12, 0.6, 0.9, 0.19, true],
				[0.05, 0.4, 1.05, 0.0, false], [0.05, 0.6, 1.05, 0.0, true]]:
			var bat := {"radius": c[0], "length": c[1]}
			var w := blank()
			hanging_bomb(w, PIVOT, c[2], c[3])
			swing(w, PIVOT, 0.5, -10.0, 0.4, 0.22, dt, bat)
			assert_true(hits(w).size() == (1 if c[4] else 0), "%s Hz bat %s bomb at %s off %s: %d hits" % [hz, bat, c[2], c[3], hits(w).size()])


func test_still_bat_reflects_an_incoming_bomb_about_the_contact_normal() -> void:
	for hz: float in TICK_HZ:
		var dt := 1.0 / hz
		var w := blank()
		var across := Transform3D(Basis(Vector3.UP, -PI / 2.0), Vector3(-0.6, 1.3, -0.6))
		var v_in := Vector3(1.0, 0.0, 1.0).normalized() * 12.0
		var touch := Vector3(-0.2, 1.3, -0.6 - BAT.radius - SiegeSim.BOMB_R)
		var b := w.add_bomb(touch - v_in * 0.05, v_in, 9.0)
		for i in int(round(0.11 / dt)):
			w.step(dt, BAT.merged({"from": across, "to": across, "dt": dt}))
		assert_true(hits(w).size() == 1, "%s Hz: %d hits" % [hz, hits(w).size()])
		assert_near(b.vel.x, v_in.x, 0.3, "%s Hz: tangential kept" % hz)
		assert_near(b.vel.z, -SiegeSim.RESTITUTION * v_in.z, 0.3, "%s Hz: normal reversed with restitution" % hz)


func test_grounded_bomb_swiped_rolls_away_and_blows_far_from_the_wall() -> void:
	for hz: float in TICK_HZ:
		var dt := 1.0 / hz
		var w := blank()
		var low := Vector3(0.0, SiegeSim.BOMB_R, 0.3)
		var b := hanging_bomb(w, low, 0.9, 0.0)
		run(w, 0.2)
		assert_true(b.landed and w.bombs.size() == 1, "bomb did not settle")
		swing(w, low, 0.5, 10.0, -0.4, 0.13, dt)
		assert_true(hits(w).size() == 1 and w.bombs.size() == 1, "%s Hz: hits %d bombs %d" % [hz, hits(w).size(), w.bombs.size()])
		assert_true(b.vel.x < -3.0 and absf(b.vel.y) < 1e-6, "rolling at %s" % b.vel)
		var start: Vector3 = b.pos
		run(w, 5.0)
		assert_true(w.bombs.is_empty(), "rolling armed bomb never blew")
		var blast: Dictionary = w.events.filter(func(e: Dictionary) -> bool: return e.kind == "explode")[0]
		assert_true(blast.pos.distance_to(start) > SiegeWorld.WALL_RANGE, "stopped %.2f m away" % blast.pos.distance_to(start))
		assert_true(w.wall_alive() == SiegeWorld.WALL_SEGMENTS, "wall %d" % w.wall_alive())


func test_grounded_bomb_scooped_from_below_centre_flies() -> void:
	for hz: float in TICK_HZ:
		var dt := 1.0 / hz
		var w := blank()
		var b := w.add_bomb(Vector3(0.0, SiegeSim.BOMB_R, -1.0), Vector3.ZERO, 9.0)
		run(w, 0.1)
		var across := Basis(Vector3.UP, -PI / 2.0)
		for k in 6:
			var from := Transform3D(across, Vector3(-0.4, 0.0, -0.7 - 0.1 * k))
			w.step(dt, BAT.merged({"from": from, "to": from.translated(Vector3(0.0, 0.0, -0.1)), "dt": dt}))
		assert_true(b.armed and not b.landed and b.vel.y > 1.0, "%s Hz: vel %s landed %s" % [hz, b.vel, b.landed])


func test_ground_is_the_walk_then_the_moat_then_the_field() -> void:
	var w := blank()
	var moat := SiegeWorld.moat_y(w.field_y)
	# x, z -> expected ground height
	for c in [[0.0, 0.5, 0.0], [10.0, 2.5, 0.0], [0.0, -4.0, moat], [0.0, -60.0, w.field_y]]:
		assert_near(w.ground(Vector3(c[0], 9.0, c[1])), c[2], 0.05, "ground at x %s z %s" % [c[0], c[1]])
	assert_true(moat < -2.0, "moat surface at %.2f" % moat)


func test_bomb_falling_short_blows_in_the_moat_and_spares_the_wall() -> void:
	var w := blank()
	var b := w.add_bomb(Vector3(0.0, 2.0, -4.0), Vector3.ZERO, 1.5)
	b.armed = true
	run(w, 1.5)
	var blasts: Array = w.events.filter(func(e: Dictionary) -> bool: return e.kind == "explode")
	assert_true(blasts.size() == 1, "%d blasts" % blasts.size())
	assert_near(blasts[0].pos.y, SiegeWorld.moat_y(w.field_y) + SiegeSim.BOMB_R, 0.01, "blast height")
	assert_true(w.wall_alive() == SiegeWorld.WALL_SEGMENTS, "wall %d" % w.wall_alive())


func test_unhit_bomb_short_of_the_wall_lies_in_the_moat_until_its_fuse() -> void:
	var w := blank()
	var b := w.add_bomb(Vector3(0.5, 1.0, -5.0), Vector3.ZERO, 2.0)
	run(w, 1.5)
	assert_true(b.landed and w.bombs.size() == 1, "landed %s" % b.landed)
	assert_near(b.pos.y, SiegeWorld.moat_y(w.field_y) + SiegeSim.BOMB_R, 0.01, "rests on the water")


func test_catapults_and_barrels_stand_on_the_ground_and_lob_from_it() -> void:
	var w := SiegeWorld.new()
	w.auto = false
	w.distance = 15.0
	w.catapults_start = 4
	w.new_game()
	for c: Dictionary in w.catapults:
		assert_near(c.pos.y, w.ground(c.pos), 1e-4, "catapult at %s" % c.pos)
		var b := w.lob_from(c)
		assert_true(b.pos.is_equal_approx(c.pos + SiegeWorld.LAUNCH_OFFSET), "launch %s from %s" % [b.pos, c.pos])
	for b: Dictionary in w.barrels:
		assert_near(b.pos.y, w.ground(b.pos) + SiegeWorld.BARREL_H / 2.0, 1e-4, "barrel at %s" % b.pos)


func blasts(w: SiegeWorld) -> Array:
	return w.events.filter(func(e: Dictionary) -> bool: return e.kind == "explode")


func test_unhit_bomb_flying_low_is_stopped_by_the_parapet_and_drops_in_front() -> void:
	for x in [0.0, 6.0, -10.0]:
		var w := blank()
		var b := w.add_bomb(Vector3(x, 0.6, -4.0), Vector3(0.0, 2.0, 12.0), 9.0)
		var furthest := -INF
		for i in int(2.0 / DT):
			w.step(DT)
			furthest = maxf(furthest, b.pos.z)
		assert_true(furthest < SiegeWorld.WALL_Z - SiegeWorld.WALL_T / 2.0, "x %s got to z %.2f" % [x, furthest])
		assert_true(b.pos.y < 0.0, "x %s still up at %s" % [x, b.pos])


func test_returned_bomb_blows_on_the_stone_it_flies_into() -> void:
	var tower := Vector3(SiegeWorld.TOWER_X, 0.0, SiegeWorld.TOWER_Z)
	var reach := SiegeSim.BOMB_R
	# start, velocity, the blast must lie within 0.15 m of this point seen from above
	for c in [[tower + Vector3(0.0, 2.0, -6.0), Vector3(0.0, 0.0, 15.0), tower + Vector3(0.0, 0.0, -SiegeWorld.DRUM_R - reach)],
			[tower + Vector3(0.0, 3.6, -6.0), Vector3(0.0, 0.0, 15.0), tower + Vector3(0.0, 0.0, -SiegeWorld.TOWER_R - reach)],
			# the foot's flare beside the tower, where the ditch runs round it: radius 2.95 at 4 m below the walk
			[tower + Vector3(4.0, -4.0, 0.0), Vector3(-15.0, 0.0, 0.0), tower + Vector3(2.95 + reach, 0.0, 0.0)],
			[Vector3(0.0, SiegeSim.BOMB_R, 1.5), Vector3(0.0, 0.0, 5.0), Vector3(0.0, SiegeSim.BOMB_R, SiegeWorld.WALK_BACK - SiegeWorld.REAR_T - reach)]]:
		var w := blank()
		var b := w.add_bomb(c[0], c[1], 9.0)
		b.armed = true
		b.landed = c[0].y <= SiegeSim.BOMB_R
		run(w, 1.0)
		assert_true(blasts(w).size() == 1, "from %s: %d blasts" % [c[0], blasts(w).size()])
		var at: Vector3 = blasts(w)[0].pos
		assert_true(Vector2(at.x - c[2].x, at.z - c[2].z).length() < 0.15, "from %s blew at %s" % [c[0], at])


func test_bomb_flies_through_the_open_gap_under_a_tower_roof() -> void:
	var w := blank()
	var gap_y := (SiegeWorld.MERLON_TOP_Y + SiegeWorld.EAVE_Y) / 2.0
	var b := w.add_bomb(Vector3(SiegeWorld.TOWER_X, gap_y + 0.15, SiegeWorld.TOWER_Z - 6.0), Vector3(0.0, 0.0, 40.0), 9.0)
	b.armed = true
	run(w, 0.25)
	assert_true(blasts(w).is_empty() and b.pos.z > SiegeWorld.TOWER_Z + SiegeWorld.TOWER_R, "blasts %s, bomb at %s" % [blasts(w), b.pos])


func test_bomb_dropped_on_a_tower_roof_slides_off_to_the_ground() -> void:
	var w := blank()
	var b := w.add_bomb(Vector3(SiegeWorld.TOWER_X - 1.5, 8.0, SiegeWorld.TOWER_Z), Vector3.ZERO, 9.0)
	run(w, 4.0)
	var off_axis := Vector2(b.pos.x - SiegeWorld.TOWER_X, b.pos.z - SiegeWorld.TOWER_Z).length()
	assert_true(b.landed and off_axis > SiegeWorld.ROOF_R, "landed %s at %s" % [b.landed, b.pos])


func test_near_miss_reports_its_closest_approach() -> void:
	var w := blank()
	hanging_bomb(w, PIVOT, 0.9, 0.2)
	swing(w, PIVOT, 0.5, -10.0, 0.4, 0.22, DT)
	w.bombs[0].fuse = 0.0
	w.step(DT, {})
	var miss: Array = w.events.filter(func(e: Dictionary) -> bool: return e.kind == "miss")
	assert_true(miss.size() == 1, "%d miss events" % miss.size())
	assert_near(miss[0].gap, 0.2 - BAT.radius - SiegeSim.BOMB_R, 0.01, "closest gap")


func near_misses(w: SiegeWorld) -> Array:
	return w.events.filter(func(e: Dictionary) -> bool: return e.kind == "near_miss")


# The bat passes 0.2 m from the bomb's centre on the given side, its surface 7 cm off.
func test_a_swing_that_misses_says_once_where_the_bat_passed_and_how_far() -> void:
	for c in [[Vector3(0.0, 0.2, -0.9), "7 cm under"], [Vector3(0.0, -0.2, -0.9), "7 cm over"], [Vector3(0.0, 0.0, -1.4), "7 cm short"]]:
		var w := blank()
		w.add_bomb(PIVOT + c[0], Vector3.ZERO, 9.0)
		swing(w, PIVOT, 0.5, -10.0, 0.4, 0.6, DT)
		var near := near_misses(w)
		assert_true(near.size() == 1, "%s: %d near misses" % [c[1], near.size()])
		assert_true(near.size() == 1 and near[0].words == c[1], "%s" % [near])


func test_a_bomb_that_never_came_near_the_bat_is_no_near_miss() -> void:
	var w := blank()
	w.add_bomb(PIVOT + Vector3(0.0, 1.5, -0.9), Vector3.ZERO, 9.0)
	swing(w, PIVOT, 0.5, -10.0, 0.4, 0.6, DT)
	assert_true(near_misses(w).is_empty(), "%s" % [near_misses(w)])


func test_lob_passes_through_aim_point_despite_drag() -> void:
	var from := Vector3(3.0, 2.0, -30.0)
	for aim in [Vector3(0.2, 1.4, -0.7), Vector3(-0.4, 1.6, -0.9)]:
		for flight_s in [1.2, 2.0, 3.5]:
			var far := from + Vector3(0.0, 0.0, -30.0)
			for start in [from, far]:
				var v := SiegeSim.solve_lob(start, aim, flight_s)
				var miss := SiegeSim.position_at(start, v, flight_s).distance_to(aim)
				assert_true(miss < 0.05, "from %s aim %s T %s missed by %.3f m" % [start, aim, flight_s, miss])


func spread(values: Array) -> float:
	var mean: float = values.reduce(func(a: float, v: float) -> float: return a + v, 0.0) / values.size()
	return sqrt(values.reduce(func(a: float, v: float) -> float: return a + (v - mean) * (v - mean), 0.0) / values.size())


func test_lob_randomness_follows_its_settings() -> void:
	# scatter m, flight spread s, wild chance -> min and max spread of the aim's x (m) and of flight time (s)
	for c in [[0.0, 0.0, 0.0, 0.0, 0.01, 0.0, 0.01], [1.0, 0.6, 0.0, 0.3, 1.0, 0.25, 0.5], [1.0, 0.6, 0.5, 0.8, 3.0, 0.25, 0.5]]:
		var w := blank()
		w.rng.seed = 7
		w.scatter = c[0]
		w.flight_spread = c[1]
		w.wild = c[2]
		var lobs: Array = range(200).map(func(_i: int) -> Dictionary: return w.lob())
		var xs: Array = lobs.map(func(b: Dictionary) -> float: return b.aim.x)
		var ts: Array = lobs.map(func(b: Dictionary) -> float: return b.flight)
		var label := "scatter %s spread %s wild %s" % [c[0], c[1], c[2]]
		assert_true(spread(xs) >= c[3] and spread(xs) <= c[4], "%s: aim x spread %.2f" % [label, spread(xs)])
		assert_true(spread(ts) >= c[5] and spread(ts) <= c[6], "%s: flight spread %.2f" % [label, spread(ts)])


func test_catapults_join_over_time_up_to_the_max_at_varied_bearings_and_ranges() -> void:
	var w := SiegeWorld.new()
	w.auto = false
	w.catapults_start = 1
	w.catapults_max = 4
	w.ramp_s = 10.0
	w.new_game()
	w.start()
	var counts := []
	for t in [5.0, 10.0, 20.0, 60.0]:
		run(w, t - w.time + DT)
		counts.append(w.catapults.size())
	assert_true(counts == [1, 2, 3, 4], "counts %s" % [counts])
	for a: Dictionary in w.catapults:
		var d := Vector2(a.pos.x, a.pos.z).length()
		assert_true(d >= 0.69 * w.distance and d <= 1.31 * w.distance, "range %.1f" % d)
		assert_true(absf(a.bearing) <= deg_to_rad(w.spread_deg) + 1e-6, "bearing %.1f" % rad_to_deg(a.bearing))
		for o: Dictionary in w.catapults:
			assert_true(o == a or absf(o.bearing - a.bearing) > deg_to_rad(8.0), "bearings %.1f %.1f" % [rad_to_deg(a.bearing), rad_to_deg(o.bearing)])


func test_every_catapult_lobs() -> void:
	var w := SiegeWorld.new()
	w.catapults_start = 3
	w.new_game()
	w.start()
	var sources := {}
	for i in int(3.0 * w.period / DT):
		w.step(DT)
		for e: Dictionary in w.events:
			if e.kind == "lob":
				sources[e.cat] = true
		w.events.clear()
	assert_true(sources.size() == 3, "lobbed from %s" % [sources.keys()])


func test_hit_bomb_blast_chains_through_barrels_with_delay() -> void:
	var w := blank()
	w.barrels = [barrel_at(0.0), barrel_at(3.0), barrel_at(6.0)]
	var bomb := w.add_bomb(Vector3(-2.9, 1.0, -20.0), Vector3.ZERO, 9.0)
	bomb.armed = true
	run(w, 0.6)
	assert_true(w.bombs.is_empty(), "armed bomb did not explode on the ground")
	assert_true(alive_flags(w) == [false, true, true], "first blast: %s" % [alive_flags(w)])
	run(w, 0.4)
	assert_true(alive_flags(w) == [false, false, true], "second barrel: %s" % [alive_flags(w)])
	run(w, 0.4)
	assert_true(alive_flags(w) == [false, false, false], "third barrel: %s" % [alive_flags(w)])
	assert_true(w.score == 30, "score %d" % w.score)


func test_catapult_dies_on_third_blast_and_respawns_with_another_cluster() -> void:
	var w := SiegeWorld.new()
	w.auto = false
	w.start()
	var c: Dictionary = w.catapults[0]
	var clusters: int = c.clusters
	for i in 2:
		w.explode(c.pos + Vector3(0.0, 0.1, 0.0))
	assert_true(c.hp == 1, "hp %d" % c.hp)
	w.score = 0
	w.explode(c.pos + Vector3(0.0, 0.1, 0.0))
	assert_true(c.hp == 0 and w.score >= 50, "hp %d score %d" % [c.hp, w.score])
	run(w, SiegeWorld.RESPAWN_S + 0.2)
	assert_true(c.hp == SiegeWorld.CATAPULT_HP and c.clusters == clusters + 1, "no respawn: %s" % [c])
	var mine: Array = w.barrels.filter(func(b: Dictionary) -> bool: return b.cat == c.id)
	assert_true(mine.size() == c.clusters * SiegeWorld.CLUSTER, "barrels %d" % mine.size())


func test_fuse_end_near_player_costs_exactly_one_segment() -> void:
	var w := blank()
	w.add_bomb(Vector3(0.3, 0.08, 1.0), Vector3.ZERO, 0.5)
	run(w, 0.4)
	assert_true(w.wall_alive() == SiegeWorld.WALL_SEGMENTS, "exploded early")
	run(w, 0.3)
	assert_true(w.wall_alive() == SiegeWorld.WALL_SEGMENTS - 1 and w.bombs.is_empty(), "alive %d" % w.wall_alive())


func test_waits_with_harmless_practice_lobs_until_one_is_batted() -> void:
	var w := SiegeWorld.new()
	w.add_bomb(Vector3(0.3, 0.08, 1.0), Vector3.ZERO, 0.5)
	run(w, 30.0)
	assert_true(not w.started and w.time == 0.0 and w.catapults.size() == w.catapults_start, "started %s time %s" % [w.started, w.time])
	assert_true(w.wall_alive() == SiegeWorld.WALL_SEGMENTS and w.score == 0, "wall %d score %d" % [w.wall_alive(), w.score])
	assert_true(w.next_id > 3, "%d practice lobs" % (w.next_id - 1))
	w.lob()
	w.hit_nearest(Vector3(0.0, 4.0, -12.0))
	assert_true(w.started, "batting a practice bomb starts the game")


func test_fuse_end_far_from_player_costs_nothing() -> void:
	var w := blank()
	w.add_bomb(Vector3(0.0, 0.08, -12.0), Vector3.ZERO, 0.5)
	run(w, 0.7)
	assert_true(w.wall_alive() == SiegeWorld.WALL_SEGMENTS and w.bombs.is_empty(), "alive %d bombs %d" % [w.wall_alive(), w.bombs.size()])


func test_puppet_swings_the_bat_hand_from_settings() -> void:
	var app: Node = SIEGE.new()
	app.settings = Settings.new(SIEGE.SCHEMA, "")
	app.settings.values.hand = "left"
	app.world = blank()
	# A wide lob can land out of reach, and then no hand swings.
	app.world.wild = 0.0
	app.world.lob()
	var p := Puppet.new()
	p.start_puppet()
	var moved := {"left": 0.0, "right": 0.0}
	for i in 225:
		SiegeCues.run(p, app)
		p.step(DT)
		app.world.step(DT)
		for h in moved:
			moved[h] = maxf(moved[h], p.hands[h].pos.distance_to(Puppet.REST[h]))
	assert_true(moved.left > 0.3 and moved.right < 0.01, "left %.2f right %.2f" % [moved.left, moved.right])
	p.free()
	app.free()
