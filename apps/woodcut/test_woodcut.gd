extends Testing

const AXE_KG := 1.5
const WOODCUT := preload("res://woodcut/woodcut.gd")


const PERSISTENT_SWINGS := 400


# The rule tests' depths are sized for the large tree.
func tree(r: float = WoodcutSim.SIZES.large) -> WoodcutSim:
	var s := WoodcutSim.new()
	s.new_tree(0.0, r)
	return s


# A swing at the trunk surface on `bearing`, height `y`: pitch 0 is a horizontal chop, 45 comes down onto the
# notch roof; roll twists the edge plane about the swing line; `lateral` moves the hit sideways along the edge, the
# swing still straight in along -bearing. The haft trails on the -lateral side.
func cut(s: WoodcutSim, y: float, bearing: float, speed := 15.0, pitch := 0.0, roll := 0.0, mass := AXE_KG, lateral := 0.0) -> Dictionary:
	var out := WoodcutSim.bearing_dir(bearing)
	var along := Vector3.UP.cross(out)
	var p := s.centre + along * lateral + out * sqrt(s.radius * s.radius - lateral * lateral) + Vector3(0, y, 0)
	var dir := (-out * cos(deg_to_rad(pitch)) + Vector3.DOWN * sin(deg_to_rad(pitch))).normalized()
	var edge := along.rotated(dir, deg_to_rad(roll))
	return s.strike(p - dir * 0.1, p + dir * 0.5, dir * speed, edge, mass)


func kerf(kind: String, bearing: float, y: float, depth: float) -> Dictionary:
	var out := WoodcutSim.bearing_dir(bearing)
	var normal := Vector3.UP if kind == "flat" else (Vector3.UP - out).normalized()
	return {"point": Vector3(0, y, -1) + out * 0.25, "normal": normal, "depth": depth, "bearing": bearing, "kind": kind}


func test_fresh_kerf_then_aligned_hit() -> void:
	var s := tree()
	assert_near(cut(s, 0.9, 0.0).alignment, 0.3, 1e-6, "fresh kerf")
	assert_near(cut(s, 0.9, 0.0).alignment, 1.0, 1e-3, "same plane")
	assert_true(s.kerfs.size() == 1, "one kerf")


func test_clean_swing_adds_two_and_a_half_cm() -> void:
	var s := tree()
	cut(s, 0.9, 0.0)
	assert_near(cut(s, 0.9, 0.0, 15.0).added, 0.025, 5e-4, "15 m/s")


func test_wobbly_swing_adds_a_few_mm() -> void:
	var s := tree()
	cut(s, 0.9, 0.0)
	var added: float = cut(s, 0.9, 0.0, 6.0, 0.0, 15.0).added
	assert_true(added > 0.002 and added < 0.005, "6 m/s at 15 deg adds %s" % added)


# The whole axe collides, not only its edge: wherever a strike leaves the edge, the drawn head and haft are out of the
# wood, however long one spot is hammered.
func test_the_whole_axe_fits_every_cut() -> void:
	var s := tree()
	var ends := []
	for i in 60:
		var r := cut(s, 0.9, 0.0)
		if r.has("edge_at"):
			ends.append(r)
	var k: Dictionary = s.kerfs[0]
	var pose := func(r: Dictionary) -> Transform3D:
		var d: Vector3 = r.edge_at - k.point
		return s.axe_pose(k, d.dot(k.side), -signf(Vector3.UP.cross(WoodcutSim.bearing_dir(0.0)).dot(k.side)), d.dot(k.in), WoodcutSim.HANDLE_FELLING_M)
	var buried := ends.filter(func(r: Dictionary) -> bool:
		return WoodcutAxeLook.body_points(WoodcutSim.HANDLE_FELLING_M).any(func(q: Vector3) -> bool: return s.wood(pose.call(r) * q)))
	assert_true(ends.size() == 60 and buried.is_empty() and k.depth > WoodcutSim.BIT_M,
			"%d strikes reached the wood, %d left the axe buried, %.3f m deep" % [ends.size(), buried.size(), k.depth])


# Chopping always gets somewhere: a strike the head can't enter knocks wood off where it touches, so any persistent
# chopping at the notch and then the back cut fells the tree, however naive.
func test_persistent_chopping_always_fells() -> void:
	var stuck := []
	for r in [WoodcutSim.SIZES.medium, WoodcutSim.SIZES.large]:
		stuck.append_array(stuck_patterns(r))
	assert_true(stuck.is_empty(), "still standing after %d swings: %s" % [PERSISTENT_SWINGS, stuck])


func stuck_patterns(r: float) -> Array:
	var stuck := []
	for c in [["one spot", [0.0], 0.0], ["haft side last", [0.55, 0.3, 0.0, -0.3, -0.55, -0.8], 0.0], ["two spots", [-0.5, 0.5], 0.0],
			["random", [], 0.0], ["sloppy", [], 15.0]]:
		var s := tree(r)
		var rng := RandomNumberGenerator.new()
		rng.seed = 7
		var n := 0
		while s.phase == "standing" and n < PERSISTENT_SWINGS:
			var lateral: float = (c[1][n % c[1].size()] if not c[1].is_empty() else rng.randf_range(-0.9, 0.9)) * s.radius
			var roll := rng.randf_range(-c[2], c[2])
			n += 1
			if s.notch().get("depth", 0.0) < 0.6 * r:
				cut(s, [0.85, 1.0][n % 2], s.marker_deg, 15.0, [0.0, 45.0][n % 2], roll, AXE_KG, lateral)
				continue
			cut(s, 0.9, s.marker_deg + 180.0, 15.0, 0.0, roll, AXE_KG, lateral)
		if s.phase != "falling":
			stuck.append("r %.2f %s: notch %.3f back %.3f" % [r, c[0], s.notch().get("depth", 0.0), s.back().get("depth", 0.0)])
	return stuck


# A hit is resolved on the frame it lands, so its worst case must fit well inside a 90 Hz frame (target 1 ms).
# Each swing arrives as the axe's per-frame segments; each strike's time is its best of two identical runs,
# so scheduler noise doesn't count. The bound is loose: it catches a regression, not a slow machine.
func test_a_strike_fits_in_a_frame() -> void:
	var runs := [[], []]
	for times: Array in runs:
		var s := tree()
		var rng := RandomNumberGenerator.new()
		rng.seed = 7
		var n := 0
		while s.phase == "standing" and n < PERSISTENT_SWINGS:
			n += 1
			var notching: bool = s.notch().get("depth", 0.0) < 0.15
			var out := WoodcutSim.bearing_dir(s.marker_deg if notching else s.marker_deg + 180.0)
			var along := Vector3.UP.cross(out)
			var lateral := rng.randf_range(-0.9, 0.9) * s.radius
			var dir := (-out + (Vector3.DOWN if notching and n % 2 == 0 else Vector3.ZERO)).normalized()
			var edge := along.rotated(dir, deg_to_rad(rng.randf_range(-15.0, 15.0)))
			var a := s.centre + along * lateral + out * sqrt(s.radius * s.radius - lateral * lateral) + Vector3(0, 0.9 if n % 2 else 1.0, 0) - dir * 0.1
			var us := 0
			for frame in 8:
				var t0 := Time.get_ticks_usec()
				var r := s.strike(a, a + dir * 15.0 / 90.0, dir * 15.0, edge, AXE_KG)
				us = Time.get_ticks_usec() - t0
				if not r.is_empty():
					break
				a += dir * 15.0 / 90.0
			times.append(us)
	var best := range(runs[0].size()).map(func(i: int) -> int: return mini(runs[0][i], runs[1][i]))
	assert_true(best.size() > 100 and best.max() < 3000, "%d strikes, worst %d us" % [best.size(), best.max()])


# Widened across the trunk, the notch makes room for the haft and goes deeper.
func test_a_notch_chopped_wide_goes_deeper() -> void:
	var s := tree()
	for i in 12:
		for lateral in [-0.18, -0.12, -0.06, 0.0, 0.06]:
			cut(s, 0.9, 0.0, 15.0, 0.0, 0.0, AXE_KG, lateral)
	assert_true(s.kerfs.size() == 1 and s.kerfs[0].depth > 0.14, "wide notch %.3f m deep" % s.kerfs[0].depth)


func test_misaligned_hit_glances() -> void:
	var s := tree()
	cut(s, 0.9, 0.0)
	var depth: float = s.kerfs[0].depth
	var r := cut(s, 0.9, 0.0, 15.0, 0.0, 30.0)
	assert_true(r.kind == "glance", "kind %s" % r.kind)
	assert_near(s.kerfs[0].depth, depth, 1e-9, "depth untouched")


func test_hit_beyond_four_cm_starts_a_new_kerf() -> void:
	var s := tree()
	cut(s, 0.9, 0.0)
	cut(s, 0.84, 0.0)
	assert_true(s.kerfs.size() == 2, "two kerfs")


func test_notch_depth_is_the_shallower_kerf() -> void:
	var s := tree()
	s.kerfs = [kerf("flat", 0, 0.85, 0.2), kerf("diag", 0, 1.0, 0.12)]
	assert_near(s.notch().depth, 0.12, 1e-9, "min of the two")


func test_roof_below_floor_is_no_notch() -> void:
	var s := tree()
	s.kerfs = [kerf("flat", 0, 0.85, 0.2), kerf("diag", 0, 0.7, 0.2)]
	assert_true(s.notch().is_empty(), "no notch")


func fell_with(notch: float, back: float, back_y := 0.9, back_bearing := 180.0) -> WoodcutSim:
	var s := tree()
	s.kerfs = [kerf("flat", 0, 0.85, notch), kerf("diag", 0, 1.0, notch), kerf("flat", back_bearing, back_y, back)]
	s.check_fall()
	return s


func test_tree_stands_until_the_hinge_is_under_three_cm() -> void:
	assert_true(fell_with(0.15, 0.30).phase == "standing", "hinge 5 cm")
	assert_true(fell_with(0.15, 0.33).phase == "falling", "hinge 2 cm")


func test_back_cut_must_sit_just_above_the_notch_floor() -> void:
	assert_true(fell_with(0.15, 0.33, 0.6).phase == "standing", "below the floor")
	assert_true(fell_with(0.15, 0.33, 1.2).phase == "standing", "far above")


func test_fall_bearing_is_notch_bearing_bent_to_thin_hinge() -> void:
	assert_near(fell_with(0.15, 0.33).fall_deg, 0.0, 1e-6, "straight back cut")
	assert_near(fell_with(0.15, 0.33, 0.9, 200.0).fall_deg, -10.0, 1e-6, "back cut 20 deg off")
	assert_near(fell_with(0.15, 0.33, 0.9, 224.0).fall_deg, -20.0, 1e-6, "bend capped at 20")


func test_fall_ends_with_ten_rounds_to_split() -> void:
	var s := fell_with(0.15, 0.33)
	s.advance(WoodcutSim.FALL_S + 0.1)
	assert_true(s.phase == "splitting" and s.rounds.size() == 10, "splitting")


func split(s: WoodcutSim, lateral: float, speed := 10.0, edge_deg := 0.0) -> Dictionary:
	var r: Dictionary = s.rounds[0]
	var g := WoodcutSim.bearing_dir(r.grain_deg)
	var side := Vector3.UP.cross(g)
	var p: Vector3 = WoodcutSim.BLOCK_CENTRE + side * (r.shift + lateral) + Vector3(0, WoodcutSim.ROUND_TOP, 0)
	return s.strike(p + Vector3.UP * 0.1, p - Vector3.UP * 0.1, Vector3.DOWN * speed, g.rotated(Vector3.UP, deg_to_rad(edge_deg)), AXE_KG)


func splitting() -> WoodcutSim:
	var s := fell_with(0.15, 0.33)
	s.advance(WoodcutSim.FALL_S + 0.1)
	return s


func test_centre_hit_along_grain_splits() -> void:
	var s := splitting()
	assert_true(split(s, 0.02).kind == "split" and s.rounds_done == 1, "split")


func test_off_centre_hit_takes_a_slab() -> void:
	var s := splitting()
	var r := split(s, 0.1)
	assert_true(r.kind == "slab" and s.rounds_done == 0 and s.rounds[0].r < 0.25, "slab")


func test_weak_or_cross_grain_hit_bounces() -> void:
	assert_true(split(splitting(), 0.0, 5.0).kind == "bounce", "5 m/s is 19 J")
	assert_true(split(splitting(), 0.0, 10.0, 40.0).kind == "bounce", "across the grain")


func test_ten_splits_finish_the_game() -> void:
	var s := splitting()
	for i in 10:
		split(s, 0.0)
	assert_true(s.phase == "done", "done")


# The haft needs room, so both cuts are chopped across the trunk, from the haft's side over to the head's.
func test_clean_swings_across_the_trunk_fell_the_default_tree() -> void:
	var s := tree(WoodcutSim.TRUNK_R)
	var n := 0
	var back := s.marker_deg + 180.0
	var across := [-0.8, -0.55, -0.3, 0.0, 0.3, 0.55]
	var i := 0
	while s.phase == "standing" and n < 200:
		var lateral: float = across[i % across.size()] * s.radius
		i += 1
		n += 1
		if s.notch().get("depth", 0.0) < 0.6 * s.radius:
			cut(s, 0.85, s.marker_deg, 15.0, 0.0, 0.0, AXE_KG, lateral)
			cut(s, 0.85 + 0.6 * s.radius, s.marker_deg, 15.0, 45.0, 0.0, AXE_KG, lateral)
			n += 1
			continue
		cut(s, 0.9, back, 15.0, 0.0, 0.0, AXE_KG, lateral)
	assert_true(s.phase == "falling" and n <= 70, "fell after %d swings" % n)
	assert_near(s.error_deg, 0.0, 1e-6, "on the marker")


func test_axe_basis_keeps_handle_and_rolls_from_reference() -> void:
	var d := Vector3(0, 0, -1)
	var b := WoodcutSim.axe_basis(d, Vector3(0.3, 1, 0.5))
	assert_near((-b.z).distance_to(d), 0.0, 1e-6, "handle")
	assert_near(b.y.dot(d), 0.0, 1e-6, "plane normal is perpendicular to the handle")
	assert_near(b.determinant(), 1.0, 1e-6, "proper rotation")


func test_calibration_puts_plane_normal_on_wand_y() -> void:
	var wand := Basis(Vector3(1, 2, 3).normalized(), 1.1)
	var d := (wand * Vector3(0, 0, -1))
	var v := d.cross(Vector3(0.2, 1, 0.1)).normalized() * 9.0
	var grip := WoodcutSim.calibrated_grip(wand, d, v)
	var want := d.cross(v).normalized()
	assert_near((wand * grip).y.distance_to(want), 0.0, 1e-6, "plane normal")
	assert_near((wand * grip).y.dot(d), 0.0, 1e-6, "perpendicular")


func test_fit_velocity_recovers_constant_motion() -> void:
	var pts: Array = [Vector3(0, 0, 0), Vector3(0.1, 0, 0), Vector3(0.2, 0, 0), Vector3(0.3, 0, 0)]
	assert_near(WoodcutSim.fit_velocity(pts, 0.01).x, 10.0, 1e-6, "10 m/s")


func test_puppet_leads_with_the_hand_from_settings() -> void:
	var app: Node = WOODCUT.new()
	app.settings = Settings.new(WOODCUT.SCHEMA, "")
	app.settings.values.hand = "left"
	app.sim.new_tree(0.0)
	var p := Puppet.new()
	p.start_puppet()
	WoodcutCues.run(p, app)
	assert_true(p.memo.lead == "left" and p.memo.rear == "right", "lead %s" % p.memo.get("lead"))
	p.free()
	app.axe.free()
	app.free()


# Away from both sides the tree is marked to fall to, with the bend a skewed back cut adds.
func test_board_stands_clear_of_where_the_tree_falls() -> void:
	var s := WoodcutSim.new()
	var at := WoodcutSim.bearing_of(WOODCUT.BOARD_AT - s.centre)
	for side in [90.0, 270.0]:
		assert_true(absf(WoodcutSim.diff_deg(at, side)) > WoodcutSim.MARKER_SPREAD_DEG + WoodcutSim.BEND_MAX_DEG, "board at %.0f deg" % at)


func test_board_teaches_then_judges_the_fall_in_plain_words() -> void:
	var s := WoodcutSim.new()
	s.new_tree(90.0)
	var fresh := "\n".join(WOODCUT.board_lines(s, null)).to_lower()
	assert_true("trigger" in fresh and "notch" in fresh and "back cut" in fresh and "arrow" in fresh, fresh)
	s.phase = "splitting"
	s.fall_deg = 98.0
	s.error_deg = 8.0
	var felled := "\n".join(WOODCUT.board_lines(s, null))
	assert_true("8° off the flag" in felled and "deg" not in felled, felled)
	s.phase = "done"
	s.swings = 40
	var done := "\n".join(WOODCUT.board_lines(s, 35.0))
	assert_true("40 swings" in done and "best 35" in done, done)


# The last split ends the game with the result on the board above the prompt, with kcal and time; the shared restart (both triggers, or the
# page's start) brings a fresh tree.
func test_finished_tree_restarts_with_the_shared_gesture() -> void:
	var app: Node = WOODCUT.new()
	app.settings = Settings.new(WOODCUT.SCHEMA, "")
	app.view = preload("res://woodcut/view.gd").new()
	app.view.sim = app.sim
	app.game = GameFlow.new(null, "chop")
	app.wire_game()
	app.sim.new_tree(90.0)
	app.sim.swings = 50
	app.sim.error_deg = 4.0
	app.sim.phase = "done"
	app.finish_tree()
	assert_true(app.game.state == "over" and "chop again" in app.game.prompt.text, "over: %s %s" % [app.game.state, app.game.prompt.text])
	var result: String = app.results.label.text
	assert_true(app.results.visible and "50 swings" in result and "4° off the flag" in result and "kcal" in result,
			"the result above the prompt: %s" % result)
	app.game.start()
	assert_true(app.sim.phase == "standing" and app.sim.swings == 0, "new tree: %s %d" % [app.sim.phase, app.sim.swings])
	for n: Node in [app.view, app.game, app.axe, app]:
		n.free()
