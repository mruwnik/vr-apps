extends Testing

const Slash := preload("res://slash/slash.gd")
const View := preload("res://slash/view.gd")
const DT := 1.0 / 90.0
# Physics ticks at the headset's refresh: Quest 72, Vive 90, Index 144.
const RATES := [1.0 / 72.0, 1.0 / 90.0, 1.0 / 144.0]
const SWIPE_S := 6.0 / 90.0
const HEAD := Vector3(0.0, 1.7, 0.0)
const BLADE_REACH := Vector3(0.0, 0.0, 0.9)
# 120 bpm with 3 m blocks.
const SPD := 6.0


func note(t: float, col := 1, row := 1, hand := "r", dir := 3) -> Dictionary:
	return {"t": t, "col": col, "row": row, "hand": hand, "dir": dir}


func world(notes := [], obstacles := [], bombs := []) -> SlashWorld:
	var w := SlashWorld.new()
	w.load_map({"slug": "t", "bpm": 120.0, "notes": notes, "obstacles": obstacles, "bombs": bombs}, 3.0)
	return w


# The blade lies along z, so a sideways tip move sweeps a quad across the track. The block is at its
# arrival plane halfway through the swipe.
func swipe(w: SlashWorld, hand: String, from: Vector3, to: Vector3, mid_now: float, seconds := SWIPE_S, dt := DT) -> void:
	var frames := maxi(roundi(seconds / dt), 1)
	var s := Swing.new()
	for i in frames + 1:
		var tip := from.lerp(to, float(i) / frames)
		s.push(tip + BLADE_REACH, tip, dt)
		w.step(mid_now + (i - frames / 2.0) * dt, dt, {hand: s.motion()}, HEAD)


func run(w: SlashWorld, head: Vector3, seconds := 4.0, dt := DT) -> void:
	for i in int(seconds / dt):
		w.step(i * dt, dt, {}, head)


func test_note_reaches_the_hit_plane_exactly_at_its_time() -> void:
	for bpm in [90.0, 120.0, 174.0]:
		for block_m in [2.0, 3.0, 5.0]:
			var spd := SlashSim.speed(bpm, block_m)
			assert_near(SlashSim.note_z(7.3, 7.3, spd), SlashSim.HIT_Z, 1e-6, "at t")
			assert_near(SlashSim.note_z(7.3, 7.3 - 60.0 / bpm, spd), SlashSim.HIT_Z - block_m, 1e-6, "one beat out is one block")


func test_everything_is_timed_to_the_plane_the_player_stands_on() -> void:
	var wall := {"t": 2.0, "kind": "wall", "col": 0, "width": 2, "beats": 1}
	for dt in RATES:
		for stand in [0.0, 0.7, -0.4]:
			var w := world([note(2.0)], [wall])
			w.stand_z = stand
			assert_near(w.note_center(w.notes[0], 2.0).z, stand + SlashSim.HIT_Z, 1e-6, "note at the hit plane on the beat, stand %s" % stand)
			assert_near(w.slab_front_z(wall, 2.0), stand, 1e-6, "wall front at the head on the beat, stand %s" % stand)
			swipe(w, "r", Vector3(-0.9, 1.5, stand - 1.0), Vector3(0.35, 1.5, stand - 1.0), 2.0, SWIPE_S, dt)
			assert_true(w.cuts == 1, "swing in front of the stand cuts, stand %s at %d Hz" % [stand, roundi(1.0 / dt)])
			run(w, Vector3(-0.5, 1.2, stand), 4.0, dt)
			assert_true(w.health == 9, "wall reaches the head where it stands, stand %s at %d Hz: health %d" % [stand, roundi(1.0 / dt), w.health])


func test_stand_hint_says_which_way_to_step_and_what_it_costs() -> void:
	var cases := [
		[Vector3(0.05, 1.7, 0.1), ""],
		[Vector3(0.0, 1.7, 0.3), "step forward 30 cm: blocks reach you 50 ms late"],
		[Vector3(0.0, 1.7, -0.3), "step back 30 cm: blocks reach you 50 ms early"],
		[Vector3(0.4, 1.7, 0.0), "step left 40 cm"],
		[Vector3(-0.4, 1.7, 0.0), "step right 40 cm"],
	]
	for c in cases:
		assert_true(SlashSim.stand_hint(c[0], 0.0, SPD) == c[1], "%s: '%s'" % [c[0], SlashSim.stand_hint(c[0], 0.0, SPD)])
	assert_true(SlashSim.stand_hint(Vector3(0.0, 1.7, 1.3), 1.0, SPD).begins_with("step forward 30 cm"), "relative to the stand plane")


func test_the_arrow_shown_is_the_cut_that_scores() -> void:
	for dir in SlashSim.DIRS.size():
		var shown: Vector2 = View.arrow(dir)
		assert_near(shown.distance_to(SlashSim.DIRS[dir]), 0.0, 1e-6, "dir %d drawn along DIRS" % dir)
		var along := Vector3(shown.x, shown.y, 0.0) * 5.0
		var n := note(0.0, 1, 1, "r", dir)
		assert_true(SlashSim.judge(n, "r", along, 100.0, 0.0).kind == "cut", "dir %d: swing along the arrow cuts" % dir)
		assert_true(SlashSim.judge(n, "r", -along, 100.0, 0.0) == {"kind": "bad", "why": "wrong way", "score": 0}, "dir %d: swing against it is the wrong way" % dir)
		var turned := Vector3(shown.rotated(deg_to_rad(90.0)).x, shown.rotated(deg_to_rad(90.0)).y, 0.0) * 5.0
		assert_true(SlashSim.judge(n, "r", turned, 100.0, 0.0).why == "wrong way", "dir %d: swing a quarter turn off is the wrong way" % dir)
		assert_true(SlashSim.judge(n, "l", along, 100.0, 0.0).why == "wrong colour", "dir %d: other blade is the wrong colour" % dir)


func test_swept_quad_catches_a_blade_that_tunnels_through_the_block_between_frames() -> void:
	var w := world([note(2.0)])
	swipe(w, "r", Vector3(-0.9, 1.5, -1.0), Vector3(0.35, 1.5, -1.0), 2.0, 0.05, 0.05)
	assert_true(w.cuts == 1, "25 m/s over one 50 ms frame cut the 0.5 m block")


func test_swipes_that_pass_beside_or_against_the_block_do_not_cut() -> void:
	var cases := [
		["beside", "r", Vector3(-0.9, 2.6, -1.0), Vector3(0.35, 2.6, -1.0), 0, 0, "miss"],
		["against the arrow", "r", Vector3(0.35, 1.5, -1.0), Vector3(-0.9, 1.5, -1.0), 0, 1, "wrong way"],
		["wrong hand", "l", Vector3(-0.9, 1.5, -1.0), Vector3(0.35, 1.5, -1.0), 0, 1, "wrong colour"],
		["too slow", "r", Vector3(-0.2, 1.5, -1.0), Vector3(-0.1, 1.5, -1.0), 0, 0, "too slow"],
	]
	for dt in RATES:
		for c in cases:
			var w := world([note(2.0)])
			w.combo = 5
			swipe(w, c[1], c[2], c[3], 2.0, SWIPE_S, dt)
			var at := "%s at %d Hz" % [c[0], roundi(1.0 / dt)]
			assert_true(w.cuts == c[4], "%s: cuts %d" % [at, w.cuts])
			assert_true(w.misses == c[5] and (w.combo == 0) == (c[5] == 1), "%s: misses %d combo %d" % [at, w.misses, w.combo])
			w.step(3.0, dt, {}, HEAD)
			var lost := w.events.filter(func(e: Dictionary) -> bool: return e.kind != "cut")
			assert_true(lost.size() == 1 and lost[0].why == c[6], "%s: the lost block says '%s': %s" % [at, c[6], lost])


func test_swing_factor_saturates_at_100_degrees() -> void:
	for c in [[0.0, 0.0], [50.0, 0.5], [100.0, 1.0], [170.0, 1.0]]:
		assert_near(SlashSim.swing_factor(c[0]), c[1], 1e-6, "%s degrees" % c[0])


func test_swing_measures_the_angle_swept_by_the_blade_in_the_window() -> void:
	var deg_per_s := 900.0
	for dt in RATES:
		var s := Swing.new()
		for i in int(0.3 / dt):
			var a := deg_to_rad(i * dt * deg_per_s)
			s.push(Vector3.ZERO, Vector3(cos(a), sin(a), 0.0), dt)
		assert_near(s.swing, deg_per_s * SlashSim.SWING_WINDOW_S, deg_per_s * dt, "%d Hz: %.1f deg" % [roundi(1.0 / dt), s.swing])


func test_fit_velocity_recovers_constant_motion() -> void:
	var v := Vector3(4.0, -2.0, 1.0)
	for dt in RATES:
		var tips: Array[Vector3] = []
		for i in SlashSim.FIT_FRAMES:
			tips.append(Vector3(1.0, 1.0, 1.0) + v * i * dt)
		assert_near(SlashSim.fit_velocity(tips, dt).distance_to(v), 0.0, 1e-4, "velocity at %d Hz" % roundi(1.0 / dt))


func test_head_in_a_slab_costs_exactly_one_health_however_long_it_stays() -> void:
	var wall := {"t": 2.0, "kind": "wall", "col": 0, "width": 2, "beats": 1}
	var long_wall := {"t": 2.0, "kind": "wall", "col": 0, "width": 2, "beats": 3}
	var ceiling := {"t": 2.0, "kind": "ceiling", "col": 0, "width": 4, "beats": 1}
	var cases := [
		["in the wall", wall, Vector3(-0.5, 1.2, 0.0), 9],
		["leaned out of the wall", wall, Vector3(0.6, 1.2, 0.0), 10],
		["standing over the wall", wall, Vector3(-0.5, 1.9, 0.0), 10],
		["inside a three beat wall", long_wall, Vector3(-0.5, 1.2, 0.0), 9],
		["standing under the ceiling", ceiling, Vector3(0.0, 1.7, 0.0), 9],
		["ducked under the ceiling", ceiling, Vector3(0.0, 1.1, 0.0), 10],
	]
	for c in cases:
		var w := world([], [c[1]])
		run(w, c[2])
		assert_true(w.health == c[3], "%s: health %d" % [c[0], w.health])


func test_bomb_touch_resets_combo_and_costs_health() -> void:
	for dt in RATES:
		var w := world([], [], [{"t": 2.0, "col": 1, "row": 1}])
		w.combo = 7
		swipe(w, "l", Vector3(-0.9, 1.5, -1.0), Vector3(0.35, 1.5, -1.0), 2.0, SWIPE_S, dt)
		assert_true(w.combo == 0 and w.health == 9, "%d Hz: combo %d health %d" % [roundi(1.0 / dt), w.combo, w.health])


# The results board's numbers: a scripted song cut on, on, early and late (the blade where the block is then), with the
# last block let go.
func test_a_song_tallies_its_timings_misses_and_best_combo() -> void:
	var w := world([note(2.0), note(3.0), note(4.0), note(5.0), note(6.0)])
	for cut in [[2.0, -1.0], [3.0, -1.0], [3.85, -1.9], [5.1, -0.5]]:
		swipe(w, "r", Vector3(-0.9, 1.5, cut[1]), Vector3(0.35, 1.5, cut[1]), cut[0])
	run(w, HEAD, 7.0)
	var r := w.tally()
	assert_true(r.timings == {"on": 2, "early": 1, "late": 1} and r.misses == 1 and r.max_combo == 4 and r.score == w.score, "%s" % [r])


func test_a_note_left_alone_is_a_miss_when_it_passes() -> void:
	var w := world([note(1.0)])
	w.combo = 3
	run(w, HEAD, 2.0)
	assert_true(w.misses == 1 and w.combo == 0, "misses %d combo %d" % [w.misses, w.combo])


func test_finishing_leaves_nothing_live_and_counts_nothing() -> void:
	var w := world([note(5.0), note(6.0)], [{"t": 5.0, "kind": "wall", "col": 0, "width": 2, "beats": 1}], [{"t": 5.5, "col": 1, "row": 1}])
	run(w, HEAD, 1.0)
	w.finish()
	assert_true((w.notes + w.bombs + w.obstacles).all(func(i: Dictionary) -> bool: return i.done), "every item done")
	assert_true(w.misses == 0 and w.events.is_empty(), "misses %d events %s" % [w.misses, w.events])


func test_practice_mode_never_hurts() -> void:
	var w := world([], [{"t": 1.0, "kind": "ceiling", "col": 0, "width": 4, "beats": 1}])
	w.health_max = 0
	w.new_game()
	run(w, HEAD, 3.0)
	assert_true(not w.over, "practice never ends the game")


func test_map_checker_flags_what_the_generator_must_never_produce() -> void:
	var crowded := {"bpm": 120.0, "notes": [note(0.0), note(0.25)], "obstacles": [], "bombs": []}
	var one_handed := {"bpm": 120.0, "notes": [note(0.0, 0, 0, "l"), note(0.5, 1, 0, "l"), note(1.0, 0, 1, "l"), note(1.5, 1, 1, "l")], "obstacles": [], "bombs": []}
	var out_of_grid := {"bpm": 120.0, "notes": [note(0.0, 4, 3, "x", 9)], "obstacles": [], "bombs": []}
	for m in [crowded, one_handed, out_of_grid]:
		assert_true(not SlashSim.map_problems(m).is_empty(), "problem expected in %s" % [m])


func test_committed_maps_are_sound() -> void:
	for file in DirAccess.get_files_at("res://slash/maps"):
		var map: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://slash/maps/" + file))
		assert_true(map is Dictionary, file + " parses")
		assert_true(SlashSim.map_problems(map).is_empty(), "%s: %s" % [file, SlashSim.map_problems(map)])


func test_schema_defaults_are_values_the_page_can_set() -> void:
	for e: Dictionary in Slash.schema().filter(func(e: Dictionary) -> bool: return e.type != "action"):
		assert_true(Settings.coerce(e, e.default) == e.default, "%s default %s" % [e.key, e.default])
	var song: Dictionary = Slash.schema().filter(func(e: Dictionary) -> bool: return e.key == "song")[0]
	assert_true(song.default in song.options, "the default song has a map: %s" % [song.options])


# Plays `map` with the puppet's cues: the blades are the puppet's hands, as blade.gd samples them in the app.
func puppet_session(map: Dictionary) -> SlashWorld:
	var w := SlashWorld.new()
	w.load_map(map, 3.0)
	var p := Puppet.new()
	p.start_puppet()
	var swings := {"l": Swing.new(), "r": Swing.new()}
	var end: float = map.notes.back().t + 1.0
	var t := -1.0
	while t < end and not w.over:
		SlashCues.run(p, w, t)
		p.step(DT)
		var motions := {}
		for hand: String in swings:
			var pose: Transform3D = p.out["left" if hand == "l" else "right"]
			swings[hand].push(pose.origin, pose.origin + pose.basis * Vector3(0.0, 0.0, -0.9), DT)
			motions[hand] = swings[hand].motion()
		w.step(t, DT, motions, p.out.head.origin)
		t += DT
	p.free()
	return w


# A steady player cuts nearly every block along its arrow and dodges every wall and ceiling, at every difficulty of
# one song. Its blade can still clip a bomb or the other hand's block on the way to the next wind-up, as a player's can.
func test_the_puppet_cuts_nearly_every_block_and_dodges_every_slab() -> void:
	for f in ["groove-120.easy.json", "groove-120.json", "groove-120.hard.json"]:
		var map: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://slash/maps/" + f))
		var w := puppet_session(map)
		var lost := w.events.filter(func(e: Dictionary) -> bool: return e.kind != "cut")
		var slabs := lost.filter(func(e: Dictionary) -> bool: return e.kind in ["wall", "ceiling"])
		assert_true(w.cuts >= 0.98 * map.notes.size(), "%s: cut %d of %d; first lost %s" % [f, w.cuts, map.notes.size(), lost.slice(0, 3)])
		assert_true(slabs.is_empty(), "%s: hit by %s" % [f, slabs])


# Between songs the eclipse dims: it stands right behind the results board and the prompt.
func test_the_eclipse_dims_between_songs() -> void:
	var stage := SlashStage.new()
	var glow := {}
	for between in [false, true]:
		stage.between = between
		stage.beat(0.0, 0.5, 1.0, 0.0)
		glow[between] = stage.eclipse_mat.get_shader_parameter("light")
	assert_true(glow[false] == 1.0 and glow[true] < 0.5, "glow %s" % [glow])
	stage.free()
