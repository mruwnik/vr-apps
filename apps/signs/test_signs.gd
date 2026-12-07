extends Testing

const HEAD_FWD := Vector3(0, 0, -1)
const SIGNS := ["bolt", "shield", "fire", "frost", "quake", "firebolt"]
const ACCEPT := 0.8
# Hand tremor is slow: noise correlated over about 14 samples (150 ms at 90 Hz), not white.
const HAND_MEMORY := 0.93


# A human stroke along a template: uneven sample spacing, drawn at `size` metres, rotated, with Gaussian noise.
func drawn(sign: String, size: float, rot_deg: float, noise_m: float, seed_: int, reverse := false) -> PackedVector2Array:
	return drawn_from(SignsSim.defs[sign], size, rot_deg, noise_m, seed_, reverse)


func drawn_from(def: PackedVector2Array, size: float, rot_deg: float, noise_m: float, seed_: int, reverse := false) -> PackedVector2Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_
	var ts: Array[float] = []
	for i in 90:
		ts.append(rng.randf())
	ts.sort()
	var out := PackedVector2Array()
	var line := SignsSim.resample(def, 400)
	var wobble := Vector2.ZERO
	for t in ts:
		wobble = wobble * HAND_MEMORY + Vector2(rng.randfn(), rng.randfn()) * noise_m * sqrt(1.0 - HAND_MEMORY * HAND_MEMORY)
		out.append((line[int(t * 399.0)] * size).rotated(deg_to_rad(rot_deg)) + wobble)
	if reverse:
		out.reverse()
	return out


func lift(pts: PackedVector2Array, depth_wobble := 0.0, seed_ := 1) -> PackedVector3Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_
	var out := PackedVector3Array()
	for p in pts:
		out.append(Vector3(p.x, p.y + 1.4, -0.5 + rng.randfn(0.0, depth_wobble)))
	return out


func judge(pts: PackedVector2Array, min_size := 0.2) -> Dictionary:
	return SignsSim.judge(lift(pts), HEAD_FWD, SignsSim.template_set(), min_size, ACCEPT)


func score_of(result: Dictionary, sign: String) -> float:
	for r in result.ranked:
		if r.sign == sign:
			return r.score
	return -1.0


func test_resample_gives_n_evenly_spaced_points() -> void:
	var pts := PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 3)])
	var r := SignsSim.resample(pts, 9)
	assert_true(r.size() == 9, "count %d" % r.size())
	for i in range(1, r.size()):
		assert_near(r[i].distance_to(r[i - 1]), 4.0 / 8.0, 0.1, "spacing %d" % i)
	assert_near(r[0].x, 0.0, 1e-6, "first")
	assert_near(r[-1].y, 3.0, 1e-6, "last")


func test_identical_stroke_scores_one_and_other_signs_score_lower() -> void:
	var result := judge(drawn("frost", 0.6, 0.0, 0.0, 3))
	assert_true(result.ok and result.sign == "frost", "frost recognised: %s" % [result])
	assert_true(result.score > 0.97, "clean score %f" % result.score)
	assert_true(score_of(result, "frost") == result.score, "ranked carries the best per sign")


func test_each_default_sign_scores_at_least_0_9_tilted_and_scaled_with_1cm_tremor() -> void:
	for sign in SIGNS:
		for size in [0.4, 0.6, 1.0]:
			for rot in [-40.0, 0.0, 25.0, 40.0]:
				var result := judge(drawn(sign, size, rot, 0.01 * size / 0.6, int(size * 100 + rot + 7)))
				assert_true(result.sign == sign and result.score >= 0.9,
						"%s size %.1f rot %.0f -> %s %.3f" % [sign, size, rot, result.sign, result.score])


func test_each_default_sign_is_still_accepted_with_2cm_tremor_on_a_0_6m_sign() -> void:
	for sign in SIGNS:
		for seed_ in 12:
			var result := judge(drawn(sign, 0.6, (seed_ - 6) * 6.0, 0.02, seed_ + 100))
			assert_true(result.sign == sign, "%s seed %d -> %s %.3f" % [sign, seed_, result.sign, result.score])


func test_signs_drawn_in_either_direction_are_recognised() -> void:
	for sign in SIGNS:
		for rot in [-30.0, 0.0, 30.0]:
			var result := judge(drawn(sign, 0.6, rot, 0.01, 11, true))
			assert_true(result.sign == sign and result.score >= 0.9, "%s reversed rot %.0f -> %s %.3f" % [sign, rot, result.sign, result.score])


func test_confusable_signs_stay_below_the_accept_threshold() -> void:
	for a in ["bolt", "quake", "frost", "firebolt", "fire"]:
		for b in ["bolt", "quake", "frost", "firebolt", "fire"]:
			if a == b:
				continue
			for reverse in [false, true]:
				var result := judge(drawn(a, 0.6, 0.0, 0.02, 5, reverse))
				assert_true(score_of(result, b) < ACCEPT, "%s drawn (reversed %s) scores %.3f as %s" % [a, reverse, score_of(result, b), b])


# Sloppy or partial versions of a sign may be rejected, but never accepted as a different sign.
func test_near_misses_of_firebolt_and_quake_are_never_taken_for_the_other() -> void:
	var cases := [
		{"pts": [Vector2(-0.5, 1), Vector2(0, 0), Vector2(0.5, 1)], "allowed": ["quake"]},
		{"pts": [Vector2(-0.5, 1), Vector2(-0.25, 0), Vector2(0, 0.5), Vector2(0.25, 0), Vector2(0.5, 1)], "allowed": ["firebolt"]},
		{"pts": [Vector2(-0.5, 1), Vector2(-0.2, 0), Vector2(0, 0.8), Vector2(0.3, 0), Vector2(0.5, 0.7)], "allowed": ["firebolt"]},
		{"pts": [Vector2(-0.5, 1), Vector2(-0.25, 0), Vector2(0, 0.7), Vector2(0.25, 0)], "allowed": ["bolt"]},
		{"pts": [Vector2(-0.5, 1), Vector2(-0.25, 0), Vector2(0, 0.7), Vector2(0.25, 0), Vector2(0.5, 1), Vector2(0.75, 0)], "allowed": []},
	]
	for c in cases:
		var def := PackedVector2Array(c.pts)
		for seed_ in 8:
			for reverse in [false, true]:
				var result := judge(drawn_from(def, 0.6, (seed_ - 4) * 10.0, 0.02, seed_ + 50, reverse))
				assert_true(result.sign == "" or result.sign in c.allowed, "%s reversed %s -> %s %.3f" % [c.pts, reverse, result.sign, result.score])


func test_scribble_is_rejected_as_unclear() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	var pts := PackedVector2Array()
	for i in 60:
		pts.append(Vector2(rng.randf_range(-0.3, 0.3), rng.randf_range(-0.3, 0.3)))
	var result := judge(pts)
	assert_true(not result.ok and result.reason == "unclear", "scribble: %s" % [result])
	assert_true(SignsSim.feedback(result) == "almost: %s?" % result.ranked[0].sign, "the wearer hears the nearest: %s" % SignsSim.feedback(result))


func test_stroke_below_min_size_is_ignored_with_a_bigger_hint() -> void:
	var small := drawn("bolt", 0.3, 0.0, 0.0, 2)
	var result := judge(small, 0.5)
	assert_true(not result.ok and result.reason == "bigger", "small: %s" % [result])
	assert_near(result.size, 0.3, 0.02, "size is the box side in metres")
	assert_true(SignsSim.feedback(result) == "bigger", SignsSim.feedback(result))
	assert_true(judge(small, 0.2).ok, "same stroke passes a smaller min_size")


func test_tap_with_a_few_points_is_ignored() -> void:
	var result := SignsSim.judge(PackedVector3Array([Vector3(0, 1, -0.5), Vector3(0.01, 1, -0.5)]), HEAD_FWD, SignsSim.template_set(), 0.2, ACCEPT)
	assert_true(not result.ok and result.reason == "short", "tap: %s" % [result])


func test_projection_ignores_depth_wobble() -> void:
	var flat := drawn("fire", 0.6, 0.0, 0.0, 4)
	var clean := SignsSim.judge(lift(flat), HEAD_FWD, SignsSim.template_set(), 0.2, ACCEPT)
	var wobbly := SignsSim.judge(lift(flat, 0.15), HEAD_FWD, SignsSim.template_set(), 0.2, ACCEPT)
	assert_true(wobbly.sign == "fire", "wobbly -> %s" % wobbly.sign)
	assert_near(wobbly.score, clean.score, 1e-6, "depth does not change the score")


func test_projection_follows_the_way_the_head_faces() -> void:
	var flat := drawn("bolt", 0.6, 0.0, 0.0, 6)
	for yaw in [0.0, 70.0, -130.0, 180.0]:
		var fwd := Basis(Vector3.UP, deg_to_rad(yaw)) * HEAD_FWD
		var pts := PackedVector3Array()
		for p in flat:
			pts.append(Basis(Vector3.UP, deg_to_rad(yaw)) * Vector3(p.x, p.y + 1.4, -0.5))
		var result := SignsSim.judge(pts, fwd, SignsSim.template_set(), 0.2, ACCEPT)
		assert_true(result.sign == "bolt" and result.score > 0.97, "yaw %.0f -> %s %.3f" % [yaw, result.sign, result.score])


func test_projection_axes_are_right_and_up_as_seen_by_the_wearer() -> void:
	var p := SignsSim.project(PackedVector3Array([Vector3(0.5, 2.0, -3.0)]), HEAD_FWD)
	assert_near(p[0].x, 0.5, 1e-6, "right is +x")
	assert_near(p[0].y, 2.0, 1e-6, "up is +y")


func test_trained_template_makes_a_new_shape_recognised_as_that_sign() -> void:
	var star := PackedVector2Array([Vector2(0, 1), Vector2(0.6, -0.8), Vector2(-0.9, 0.3), Vector2(0.9, 0.3), Vector2(-0.6, -0.8), Vector2(0, 1)])
	var stroke := SignsSim.resample(star, 80)
	var before := SignsSim.judge(lift(stroke), HEAD_FWD, SignsSim.template_set(), 0.2, ACCEPT)
	assert_true(not before.ok, "unknown shape rejected first: %s" % [before])
	var set := SignsSim.template_set({"bolt": [SignsSim.normalize(stroke)]})
	var after := SignsSim.judge(lift(stroke), HEAD_FWD, set, 0.2, ACCEPT)
	assert_true(after.ok and after.sign == "bolt", "after training: %s" % [after])


func world(seed_ := 1) -> SignsWorld:
	var w := SignsWorld.new()
	w.rng.seed = seed_
	w.auto_waves = false
	return w


const HAND := Vector3(0.3, 1.2, -0.4)
const HEAD := Vector3(0, 1.6, 0)


func run(w: SignsWorld, seconds: float) -> void:
	for i in int(seconds * 90.0):
		w.step(1.0 / 90.0, HEAD)


func test_bolt_ray_hits_what_the_wand_points_at_and_nothing_else() -> void:
	var cases := [
		{"kind": "bat", "at": Vector3(0.3, 1.2, -10), "hp": 0},
		{"kind": "wraith", "at": Vector3(0.3, 1.2, -10), "hp": 0},
		{"kind": "golem", "at": Vector3(0.3, 1.2, -10), "hp": 2},
		{"kind": "bat", "at": Vector3(3.0, 1.2, -10), "hp": 1},
	]
	for c in cases:
		var w := world()
		var e := w.spawn(c.kind, c.at)
		w.cast("bolt", "r", HAND, Vector3(0, 0, -1), HEAD)
		assert_true(e.hp == c.hp, "%s at %s hp %d, wanted %d" % [c.kind, c.at, e.hp, c.hp])


func test_golem_takes_three_bolts() -> void:
	var w := world()
	var e := w.spawn("golem", Vector3(0.3, 1.2, -10))
	for i in 3:
		w.cast("bolt", "r", HAND, Vector3(0, 0, -1), HEAD)
	assert_true(e.hp <= 0 and w.kills == 1, "golem hp %d kills %d" % [e.hp, w.kills])


func test_frost_freezes_inside_the_cone_and_a_bolt_shatters_a_frozen_golem() -> void:
	var w := world()
	var near := w.spawn("golem", Vector3(0.3, 1.2, -2.0))
	var far := w.spawn("golem", Vector3(0.3, 1.2, -9.0))
	var side := w.spawn("golem", Vector3(-3.0, 1.2, -2.0))
	w.cast("frost", "r", HAND, Vector3(0, 0, -1), HEAD)
	assert_true(near.frozen_until > w.time and far.frozen_until <= w.time and side.frozen_until <= w.time, "only the golem in the cone froze")
	var z: float = near.pos.z
	run(w, 1.0)
	assert_near(near.pos.z, z, 1e-6, "frozen golem does not move")
	w.cast("bolt", "r", HAND, (near.pos - HAND).normalized(), HEAD)
	assert_true(near.hp <= 0, "one bolt shatters it")


func test_frozen_enemies_thaw_after_three_seconds() -> void:
	var w := world()
	var e := w.spawn("golem", Vector3(0.3, 1.2, -2.5))
	w.cast("frost", "r", HAND, Vector3(0, 0, -1), HEAD)
	var z: float = e.pos.z
	run(w, 3.2)
	assert_true(e.pos.z > z + 0.05, "walking again after thaw")


func test_fire_line_kills_walking_golems_but_not_wraiths_or_bats() -> void:
	for c in [{"kind": "golem", "dead": true}, {"kind": "wraith", "dead": false}, {"kind": "bat", "dead": false}]:
		var w := world()
		var e := w.spawn(c.kind, Vector3(0.3, 1.2, -5.0))
		w.cast("fire", "r", HAND, Vector3(0, 0, -1), HEAD)
		run(w, 0.5)
		assert_true((e.hp <= 0) == c.dead, "%s dead=%s wanted %s" % [c.kind, e.hp <= 0, c.dead])


func test_flames_burn_for_four_seconds_then_go_out() -> void:
	var w := world()
	w.cast("fire", "r", HAND, Vector3(0, 0, -1), HEAD)
	run(w, 3.5)
	assert_true(w.flames.size() == 1, "still burning at 3.5 s")
	run(w, 1.0)
	assert_true(w.flames.is_empty(), "out after 4 s")
	var late := w.spawn("golem", Vector3(0.3, 1.2, -5.0))
	run(w, 0.3)
	assert_true(late.hp > 0, "no flame left to burn it")


func test_fire_is_only_six_metres_long() -> void:
	var w := world()
	var e := w.spawn("golem", Vector3(0.3, 1.2, -9.0))
	w.cast("fire", "r", HAND, Vector3(0, 0, -1), HEAD)
	run(w, 0.3)
	assert_true(e.hp > 0, "9 m out is past the flame")


func test_quake_needs_something_within_three_metres_then_shoves_melee_enemies_five() -> void:
	var w := world()
	var far := w.spawn("golem", Vector3(0, 1.2, -3.5))
	var r := w.cast("quake", "r", HAND, Vector3(0, 0, -1), HEAD)
	assert_true(r.effect == "fizzle", "nothing within 3 m: %s" % [r])
	var near := w.spawn("golem", Vector3(0, 1.2, -2.5))
	var bat := w.spawn("bat", Vector3(0, 1.7, -2.0))
	var z_far: float = far.pos.z
	var z_near: float = near.pos.z
	var z_bat: float = bat.pos.z
	w.cast("quake", "r", HAND, Vector3(0, 0, -1), HEAD)
	run(w, 1.0)
	assert_true(near.pos.z < z_near - 3.9, "near golem shoved back: %f" % (near.pos.z - z_near))
	assert_true(far.pos.z < z_far - 3.9, "golem at 3.5 m is inside the 4 m ring too: %f" % (far.pos.z - z_far))
	assert_near(bat.pos.z, z_bat, 0.01, "flying bats are not melee enemies")


func test_shield_stops_a_projectile_aimed_at_the_head() -> void:
	var w := world()
	w.shoot_at(Vector3(0, 1.6, -12), HEAD)
	w.cast("shield", "r", Vector3(0.0, 1.5, -0.4), Vector3(0, 0, -1), HEAD)
	run(w, 3.0)
	assert_true(w.health == w.health_max and w.shots.is_empty(), "blocked, health %d" % w.health)


func test_projectile_without_a_shield_costs_one_health_and_a_lean_dodges_it() -> void:
	var w := world()
	w.shoot_at(Vector3(0, 1.6, -12), HEAD)
	run(w, 3.0)
	assert_true(w.health == w.health_max - 1, "hit, health %d" % w.health)
	var d := world()
	d.shoot_at(Vector3(0, 1.6, -12), HEAD)
	for i in 270:
		d.step(1.0 / 90.0, HEAD + Vector3(0.45, 0.0, 0.0))
	assert_true(d.health == d.health_max, "leaned out of the way, health %d" % d.health)


func test_shield_disc_lasts_two_seconds() -> void:
	var w := world()
	w.cast("shield", "r", Vector3(0.0, 1.5, -0.4), Vector3(0, 0, -1), HEAD)
	run(w, 1.9)
	assert_true(w.shields.size() == 1, "up at 1.9 s")
	run(w, 0.3)
	assert_true(w.shields.is_empty(), "gone at 2.2 s")


func test_two_circles_within_half_a_second_make_a_four_second_body_shield() -> void:
	var w := world()
	w.cast("shield", "l", Vector3(-0.3, 1.5, -0.4), Vector3(0, 0, -1), HEAD)
	run(w, 0.4)
	w.cast("shield", "r", Vector3(0.3, 1.5, -0.4), Vector3(0, 0, -1), HEAD)
	assert_true(w.shields.size() == 1 and w.shields[0].full, "merged into one full-body shield")
	run(w, 3.8)
	assert_true(w.shields.size() == 1, "still up at 3.8 s")
	run(w, 0.4)
	assert_true(w.shields.is_empty(), "gone after 4 s")
	w.shoot_at(Vector3(0, 1.6, -12), HEAD)
	w.cast("shield", "l", Vector3(-0.3, 1.5, -0.4), Vector3(0, 0, -1), HEAD)
	run(w, 0.7)
	w.cast("shield", "r", Vector3(0.3, 1.5, -0.4), Vector3(0, 0, -1), HEAD)
	assert_true(w.shields.size() == 2 and not w.shields[0].full, "0.7 s apart stays two discs")


func test_body_shield_stops_projectiles_from_behind() -> void:
	var w := world()
	w.cast("shield", "l", Vector3(-0.3, 1.5, -0.4), Vector3(0, 0, -1), HEAD)
	w.cast("shield", "r", Vector3(0.3, 1.5, -0.4), Vector3(0, 0, -1), HEAD)
	w.shoot_at(Vector3(0, 1.6, 8), HEAD)
	run(w, 3.0)
	assert_true(w.health == w.health_max, "blocked from behind, health %d" % w.health)


func test_melee_enemy_reaching_the_player_costs_health_and_goes_away() -> void:
	var w := world()
	w.spawn("golem", Vector3(0, 1.0, -1.5))
	run(w, 1.5)
	assert_true(w.health == w.health_max - 1 and w.enemies.is_empty(), "health %d enemies %d" % [w.health, w.enemies.size()])


func test_combo_counts_consecutive_accepted_strokes_and_a_reject_resets_it() -> void:
	var w := world()
	for i in 5:
		w.note_stroke(true)
	assert_true(w.combo == 5, "combo %d" % w.combo)
	var e := w.spawn("bat", Vector3(0.3, 1.2, -10))
	w.cast("bolt", "r", HAND, Vector3(0, 0, -1), HEAD)
	assert_true(w.score == 20 and e.hp == 0, "x2 at combo 5: score %d" % w.score)
	w.note_stroke(false)
	assert_true(w.combo == 0, "reset")


func test_game_ends_at_zero_health_and_newgame_restores_it() -> void:
	var w := world()
	w.health = 1
	w.spawn("golem", Vector3(0, 1.0, -1.0))
	run(w, 1.0)
	assert_true(w.over, "over")
	w.new_game()
	assert_true(not w.over and w.health == w.health_max and w.enemies.is_empty(), "fresh game")


func test_waves_grow_and_spawn_far_down_the_pass() -> void:
	var w := SignsWorld.new()
	w.rng.seed = 3
	run(w, 12.0)
	var first := w.spawned
	assert_true(first >= 2, "wave one spawned %d" % first)
	for e in w.enemies:
		assert_true(e.pos.z <= -0.5 and e.pos.z >= -27.0, "enemy at %s" % e.pos)


func kinds(w: SignsWorld) -> Array:
	return w.events.map(func(e: Dictionary) -> String: return e.kind if e.kind not in ["cast", "impact", "fizzle", "travel", "ready"] else "%s %s" % [e.kind, e.spell])


func test_every_sign_has_an_aim_and_range_model() -> void:
	for sign in SignsSim.defs:
		var s: Dictionary = SignsWorld.SPELLS.get(sign, {})
		assert_true(s.get("from") in ["hand", "floor", "feet"] and s.get("aim") in ["point", "flat", "none"] and s.get("range", 0.0) > 0.0
				and s.get("delivery") in ["ray", "projectile", "line", "cone", "ring", "disc"] and s.has("hits"), "%s: %s" % [sign, s])


func test_aim_predicts_what_a_ray_spell_hits_or_where_it_stops() -> void:
	var w := world()
	var bat := w.spawn("bat", Vector3(0.3, 1.2, -10))
	var at_bat := w.aim("bolt", HAND, Vector3(0, 0, -1), HEAD)
	assert_true(at_bat.hit == bat.id and at_bat.impact, "aimed at the bat: %s" % [at_bat])
	assert_near(at_bat.end.z, -10.0 + SignsWorld.KINDS.bat.radius, 0.01, "line ends on the bat's surface")
	var past := w.aim("bolt", HAND, Vector3(1, 0, -1).normalized(), HEAD)
	assert_true(past.hit == 0 and not past.impact, "nothing there: %s" % [past])
	assert_near(past.end.distance_to(HAND), SignsWorld.SPELLS.bolt.range, 0.01, "stops at the range")
	var down := w.aim("firebolt", HAND, Vector3(0, -1, -1).normalized(), HEAD)
	assert_true(down.ground and down.impact, "pointing down hits the ground: %s" % [down])
	assert_near(down.end.y, 0.0, 0.01, "on the floor")
	assert_near(down.end.z, -0.4 - 1.2, 0.01, "where the ray meets the floor")


func test_aim_lists_what_an_area_spell_would_catch() -> void:
	var w := world()
	var near := w.spawn("golem", Vector3(0.3, 1.2, -2.0))
	w.spawn("golem", Vector3(0.3, 1.2, -9.0))
	var cone := w.aim("frost", HAND, Vector3(0, 0, -1), HEAD)
	assert_true(cone.hits == [near.id], "frost cone catches the near golem: %s" % [cone])
	var line := w.aim("fire", HAND, Vector3(0, -0.3, -1).normalized(), HEAD)
	assert_near(line.a.y + line.b.y, 0.0, 1e-6, "fire lies on the floor")
	assert_near(line.a.distance_to(line.b), SignsWorld.FIRE_M, 1e-4, "six metres along the flattened aim")
	assert_true(not w.aim("fire", HAND, Vector3.DOWN, HEAD).valid, "straight down has no direction on the floor")
	assert_true(w.aim("quake", HAND, Vector3(0, 0, -1), HEAD).valid, "golem within 3 m")


func test_firebolt_flies_along_the_aim_and_explodes_where_the_preview_said() -> void:
	var w := world()
	var bat := w.spawn("bat", Vector3(0.3, 1.2, -12))
	var neighbour := w.spawn("wraith", Vector3(1.3, 1.2, -12))
	var outside := w.spawn("wraith", Vector3(-2.0, 1.2, -12))
	var golem := w.spawn("golem", Vector3(0.3, 1.0, -13.2))
	for e in [bat, neighbour, outside, golem]:
		e.speed = 0.0
		e.throw_at = INF
	var predicted := w.aim("firebolt", HAND, Vector3(0, 0, -1), HEAD)
	w.cast("firebolt", "right", HAND, Vector3(0, 0, -1), HEAD)
	assert_true(kinds(w) == ["cast firebolt", "travel firebolt"] and w.missiles.size() == 1, "launched: %s" % [kinds(w)])
	w.events.clear()
	var eta: float = (12.0 - 0.4 - SignsWorld.KINDS.bat.radius) / SignsWorld.FIREBOLT_SPEED
	run(w, eta - 0.05)
	assert_true(bat.hp > 0 and w.missiles.size() == 1, "still in flight just before it arrives")
	run(w, 0.1)
	var impact: Array = w.events.filter(func(e: Dictionary) -> bool: return e.kind == "impact")
	assert_true(impact.size() == 1 and w.missiles.is_empty(), "exploded once: %s" % [kinds(w)])
	assert_true(impact[0].pos.distance_to(predicted.end) < SignsWorld.FIREBOLT_SPEED / 90.0 + 0.01, "at the predicted point: %s vs %s" % [impact[0].pos, predicted.end])
	assert_true(bat.hp <= 0 and neighbour.hp <= 0 and outside.hp > 0, "blast kills within its radius only")
	assert_true(golem.hp == SignsWorld.KINDS.golem.hp - SignsWorld.FIREBOLT_DAMAGE, "golem in the blast loses %d: hp %d" % [SignsWorld.FIREBOLT_DAMAGE, golem.hp])


func test_firebolt_that_hits_nothing_fizzles_at_its_range() -> void:
	var w := world()
	w.cast("firebolt", "right", HAND, Vector3(0, 0.2, -1).normalized(), HEAD)
	w.events.clear()
	run(w, SignsWorld.FIREBOLT_M / SignsWorld.FIREBOLT_SPEED + 0.1)
	assert_true(kinds(w) == ["fizzle firebolt"] and w.events[0].reason == "range", "%s" % [w.events])
	assert_near(w.events[0].pos.distance_to(HAND), SignsWorld.FIREBOLT_M, 0.3, "at the range limit")


func test_firebolt_aimed_at_the_floor_explodes_there() -> void:
	var w := world()
	w.cast("firebolt", "right", HAND, Vector3(0, -1, -1).normalized(), HEAD)
	run(w, 0.5)
	var impact: Array = w.events.filter(func(e: Dictionary) -> bool: return e.kind == "impact")
	assert_true(impact.size() == 1, "%s" % [kinds(w)])
	assert_near(impact[0].pos.y, 0.0, 0.01, "on the floor")
	assert_true(impact[0].normal == Vector3.UP, "floor normal")


func test_every_cast_reports_cast_then_impact_or_fizzle() -> void:
	var cases := [
		{"sign": "bolt", "enemy": true, "want": ["cast bolt", "impact bolt"]},
		{"sign": "bolt", "enemy": false, "want": ["cast bolt", "fizzle bolt"]},
		{"sign": "frost", "enemy": true, "want": ["cast frost", "impact frost"]},
		{"sign": "fire", "enemy": true, "want": ["cast fire", "impact fire"]},
		{"sign": "quake", "enemy": true, "want": ["cast quake", "impact quake"]},
		{"sign": "quake", "enemy": false, "want": ["cast quake", "fizzle quake"]},
		{"sign": "shield", "enemy": false, "want": ["cast shield", "impact shield"]},
	]
	for c in cases:
		var w := world()
		var spawned := [w.spawn("golem", Vector3(0.3, 1.2, -2.0))] if c.enemy else []
		w.cast(c.sign, "right", HAND, Vector3(0, 0, -1), HEAD)
		assert_true(kinds(w).filter(func(k: String) -> bool: return k != "kill") == c.want, "%s enemy=%s: %s" % [c.sign, c.enemy, kinds(w)])
		assert_true(w.events[0].origin == HAND and w.events[0].dir == Vector3(0, 0, -1), "cast carries origin and dir")
		assert_true(spawned.size() == int(c.enemy), "setup")


func test_a_ready_spell_casts_on_the_next_click_or_fizzles_after_its_hold_time() -> void:
	var w := world()
	w.prime("right", "firebolt")
	assert_true(w.primed.right.sign == "firebolt" and w.missiles.is_empty(), "held, not cast")
	assert_true(w.release_primed("right", HAND, Vector3(0, 0, -1), HEAD).effect == "firebolt", "click casts")
	assert_true(w.primed.is_empty() and w.missiles.size() == 1, "launched")
	var idle := world()
	idle.prime("left", "bolt", HAND)
	run(idle, SignsWorld.READY_S - 0.1)
	assert_true(idle.primed.has("left"), "still held just before the hold time")
	run(idle, 0.2)
	assert_true(idle.primed.is_empty() and kinds(idle) == ["ready bolt", "fizzle bolt"] and idle.events[1].reason == "timeout" and idle.events[1].pos == HAND,
			"%s" % [idle.events])


func test_practice_targets_stand_still_never_attack_and_come_back() -> void:
	var w := world()
	w.practice()
	assert_true(w.enemies.size() >= 5 and w.enemies.all(func(e: Dictionary) -> bool: return e.kind == "target"), "targets: %d" % w.enemies.size())
	var far: float = w.enemies.map(func(e: Dictionary) -> float: return SignsWorld.flat(e.pos - HEAD).length()).max()
	assert_true(far > SignsWorld.FIREBOLT_M, "one target is out of range to show where the range ends: %.1f" % far)
	var first: Dictionary = w.enemies[0]
	var at: Vector3 = first.pos
	run(w, 5.0)
	assert_true(first.pos == at and w.shots.is_empty() and w.health == w.health_max and w.wave == 0, "still, harmless, no waves")
	w.cast("bolt", "right", HAND, (at - HAND).normalized(), HEAD)
	assert_true(first.hp <= 0, "hit")
	var count := w.enemies.size()
	run(w, SignsWorld.RESPAWN_S + 0.1)
	assert_true(w.enemies.size() == count + 1 and w.enemies.any(func(e: Dictionary) -> bool: return e.pos == at), "the target is back")


# A training pick from the HUD waits for the next stroke: the board says so, since the HUD is closed to draw it.
func test_the_board_asks_for_the_sign_being_trained() -> void:
	var app: Node = preload("res://signs/signs.gd").new()
	app.train_sign = "quake"
	assert_true(app.board_text().begins_with("TRAINING: draw quake now"), app.board_text())
	app.train_sign = ""
	assert_true(not app.board_text().contains("TRAINING"), app.board_text())
	app.free()


# At game over the pass empties, so no wraith stands through the GAME OVER prompt.
func test_game_over_clears_the_pass() -> void:
	var w := world()
	w.health = 1
	w.spawn("wraith", Vector3(0, 0, -0.5))
	w.spawn("golem", Vector3(0, 0, -20))
	run(w, 1.0)
	assert_true(w.over and w.enemies.is_empty() and w.missiles.is_empty(), "over %s, %d enemies" % [w.over, w.enemies.size()])


# Game over goes on the shared results board: how far, the score against the best, how well signs were read.
func test_game_over_lines_say_how_far_and_how_well() -> void:
	var app: Node = preload("res://signs/signs.gd").new()
	app.reset_stats()
	app.world.wave = 6
	app.world.kills = 23
	app.world.score = 950
	app.world.over = true
	app.stats.merge({"strokes": 20, "recognised": 16}, true)
	var lines: String = app.over_lines("NEW BEST")
	assert_true(lines == "GAME OVER\nwave 6 · 23 kills\nscore 950   NEW BEST\nsigns read 80% of 20", lines)
	assert_true(not app.board_text().contains("GAME OVER"), "once, on the results: %s" % app.board_text())
	app.free()
