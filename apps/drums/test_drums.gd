extends Testing

const MAPS := "res://drums/maps"
const STANCE := Vector3(0, 1.65, 0)
const DT := 1.0 / 90.0
const FAST := 4.0
const STROKE_S := 0.2


func world_with(notes: Array) -> DrumsWorld:
	var w := DrumsWorld.new()
	w.new_game(notes, STANCE)
	return w


func note(t: float, kind := "don", drum := "mid", extra := {}) -> Dictionary:
	return {"t": t, "kind": kind, "drum": drum, "hand": "r"}.merged(extra, true)


# The tip at `at` (offset from the drum's centre in its face plane, along the face's own x) `depth` in front of it.
func spot(w: DrumsWorld, drum: String, radial: float, depth: float) -> Vector3:
	var d: Dictionary = w.drums[drum]
	var across: Vector3 = d.normal.cross(Vector3.FORWARD if absf(d.normal.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT).normalized()
	return d.centre + across * radial + d.normal * depth


# Strokes [side, drum, at, speed, radial]: the side's tip goes straight through the face `radial` from its centre at
# time `at`, for STROKE_S either side of it. Frames of dt; a hand with no stroke going is untracked.
func play(w: DrumsWorld, strokes: Array, dt := DT) -> void:
	var t := snappedf(strokes.front()[2] - STROKE_S, dt)
	while t < strokes.back()[2] + STROKE_S:
		t += dt
		var tips := {}
		for s: Array in strokes:
			if absf(t - s[2]) <= STROKE_S:
				tips[s[0]] = spot(w, s[1], s[4] if s.size() > 4 else 0.0, (s[2] - t) * (s[3] if s.size() > 3 else FAST))
		w.step(t, dt, tips)


func events_of(w: DrumsWorld, kind: String) -> Array:
	return w.happened.filter(func(e: Dictionary) -> bool: return e.kind == kind)


func test_a_tip_through_the_face_is_a_hit_through_the_rim_band_a_rim_hit_outside_nothing() -> void:
	var w := world_with([])
	var r: float = w.drums.mid.r
	for c in [[0.0, "face"], [r - 0.01, "face"], [r + DrumsSim.layout.rim * 0.5, "rim"], [r + DrumsSim.layout.rim + 0.02, ""]]:
		var hit := DrumsSim.cross(w.drums.mid, spot(w, "mid", c[0], 0.05), spot(w, "mid", c[0], -0.05), DT)
		var got := "" if hit.is_empty() else "rim" if hit.rim else "face"
		assert_true(got == c[1], "at %.2f m from the centre: %s, want %s" % [c[0], got, c[1]])
	assert_true(DrumsSim.cross(w.drums.mid, spot(w, "mid", 0, -0.05), spot(w, "mid", 0, 0.05), DT).is_empty(), "from behind is no hit")
	assert_true(DrumsSim.cross(w.drums.mid, spot(w, "mid", 0, 0.05), spot(w, "mid", 0.1, 0.02), DT).is_empty(), "skimming above is no hit")


func test_the_drums_stand_round_the_player_low_high_and_to_the_sides() -> void:
	var w := world_with([])
	assert_true(w.drums.low_l.centre.y < 0.45 and w.drums.high_r.centre.y > 1.75, "low %.2f, high %.2f" % [w.drums.low_l.centre.y, w.drums.high_r.centre.y])
	assert_true(w.drums.side_l.centre.x < -0.5 and w.drums.side_r.centre.x > 0.5, "sides")
	for id: String in w.drums:
		var d: Dictionary = w.drums[id]
		var toward := Vector3(STANCE.x - d.centre.x, 0, STANCE.z - d.centre.z).normalized()
		assert_true(d.normal.dot(toward) > 0.2 and d.normal.dot(toward.cross(Vector3.UP)) < 1e-4, "%s faces the player" % id)


func test_a_strike_must_be_fast_enough_and_scores_more_the_harder_it_is() -> void:
	var points := []
	for speed in [0.5, DrumsSim.MIN_STRIKE + 0.1, DrumsSim.FULL_STRIKE + 1.0]:
		var w := world_with([note(2.0)])
		play(w, [["right", "mid", 2.0, speed]])
		points.append(w.score)
	assert_true(points[0] == 0 and points[1] > 0 and points[2] > points[1], "points by speed %s" % [points])
	assert_true(points[2] == 2 * BeatJudge.shot_points(0.0), "a full-strength hit doubles the timing points: %s" % [points])


# Each note is judged by BeatJudge against its own time; the combo grows on hits within NEAR_BEAT_S and resets on a
# sloppier hit or a miss; nothing else costs anything.
func test_notes_are_judged_by_timing_and_build_the_combo() -> void:
	var offsets := [0.0, 0.05, -0.1, 0.0, 0.14, 0.0]
	var notes := []
	for i in offsets.size():
		notes.append(note(2.0 + i))
	var w := world_with(notes)
	play(w, range(offsets.size()).map(func(i: int) -> Array: return ["right" if i % 2 else "left", "mid", 2.0 + i + offsets[i], DrumsSim.FULL_STRIKE]))
	var got := events_of(w, "hit").map(func(e: Dictionary) -> Array: return [e.points, e.streak])
	assert_true(got == [[100, 1], [200, 2], [100, 3], [300, 4], [20, 0], [100, 1]], "points and streak %s" % [got])
	assert_true(w.timings == {"on": 4, "early": 1, "late": 1}, "timings %s" % [w.timings])
	var x := world_with([note(2.0), note(3.0)])
	play(x, [["right", "mid", 2.0], ["right", "mid", 2.6], ["right", "side_l", 4.5]])
	assert_true(x.misses == 1 and x.streak == 0 and events_of(x, "stray").size() == 2, "miss %d streak %d" % [x.misses, x.streak])
	assert_near(x.accuracy(), 0.5, 1e-6, "one of two notes hit")


func test_rim_notes_want_the_rim_and_faces_want_the_face() -> void:
	var r: float = DrumsSim.layout.drums.mid.r + DrumsSim.layout.rim * 0.5
	var w := world_with([note(2.0, "rim"), note(3.0)])
	play(w, [["right", "mid", 2.0], ["right", "mid", 3.0, FAST, r], ["left", "side_l", 4.0]])
	assert_true(w.misses == 2, "wrong part: both missed (%d)" % w.misses)
	var ok := world_with([note(2.0, "rim"), note(3.0)])
	play(ok, [["right", "mid", 2.0, FAST, r], ["right", "mid", 3.0]])
	assert_true(events_of(ok, "hit").size() == 2, "right part: both hit")


func test_a_big_hit_wants_both_sticks_together() -> void:
	var both := world_with([note(2.0, "big")])
	play(both, [["left", "mid", 2.0, FAST, -0.08], ["right", "mid", 2.03, FAST, 0.08]])
	var one := world_with([note(2.0, "big")])
	play(one, [["right", "mid", 2.0], ["left", "mid", 2.03 + DrumsWorld.BOTH_S]])
	assert_true(events_of(both, "big").size() == 1 and both.score == 2 * one.score and one.score > 0, "both %d, one %d" % [both.score, one.score])


func test_a_roll_counts_every_hit_while_it_lasts_and_never_breaks_the_combo() -> void:
	var w := world_with([note(1.0), note(2.0, "roll", "mid", {"end": 3.0})])
	play(w, [["right", "mid", 1.0]] + range(6).map(func(k: int) -> Array: return ["left" if k % 2 else "right", "mid", 2.0 + k * 0.2]) + [["left", "side_l", 4.0]])
	assert_true(w.roll_hits == 6 and w.streak == 1 and w.misses == 0, "roll hits %d, streak %d" % [w.roll_hits, w.streak])
	assert_true(w.full_combo(), "full combo")
	var short := world_with([note(2.0, "roll", "mid", {"end": 3.0})])
	play(short, [["right", "mid", 2.0], ["left", "side_l", 4.0]])
	assert_true(not short.full_combo() and short.streak == 0 and short.misses == 0, "one hit is too short a roll")


# The same strokes judged at different frame rates give the same hits, times and scores: strikes are timed where the
# tip's path goes through the face, not at the frame.
func test_judging_does_not_depend_on_the_frame_rate() -> void:
	var results := []
	for hz in [30.0, 72.0, 90.0, 144.0]:
		var w := world_with([note(2.0), note(2.5), note(3.0, "rim"), note(3.5, "big")])
		var rim: float = DrumsSim.layout.drums.mid.r + DrumsSim.layout.rim * 0.5
		play(w, [["right", "mid", 2.013, 3.0], ["left", "mid", 2.457, 2.0], ["right", "mid", 3.021, 5.0, rim], ["left", "mid", 3.49, FAST, -0.08],
				["right", "mid", 3.52, FAST, 0.08]], 1.0 / hz)
		results.append([w.score, events_of(w, "hit").map(func(e: Dictionary) -> String: return "%.4f %.3f" % [e.offset, e.strength])])
	assert_true(results[0][1].size() == 4, "every note hit: %s" % [results[0]])
	for r in results:
		assert_true(r == results[0], "%s vs %s" % [r, results[0]])


# The puppet, steady and without noise, plays every committed chart through without a miss, every roll long enough
# and every big hit with both sticks.
func test_the_perfect_puppet_full_combos_every_chart() -> void:
	var files := Array(DirAccess.get_files_at(MAPS)).filter(func(f: String) -> bool: return f.ends_with(".json"))
	assert_true(files.size() >= 3, "charts %s" % [files])
	for f: String in files:
		var chart: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(MAPS.path_join(f)))
		var w := world_with(chart.notes)
		var p := Puppet.new()
		p.home = STANCE
		p.pos_noise_mm = 0.0
		p.aim_noise_deg = 0.0
		p.start_puppet()
		var t := 0.0
		var end: float = chart.notes.back().get("end", chart.notes.back().t) + 1.0
		while t < end:
			DrumsCues.run(p, w, t)
			p.step(DT)
			t += DT
			w.step(t, DT, {"left": DrumsSim.tip(p.out.left), "right": DrumsSim.tip(p.out.right)})
		var off := events_of(w, "hit").filter(func(e: Dictionary) -> bool: return absf(e.offset) > BeatJudge.ON_BEAT_S)
		assert_true(w.full_combo(), "%s: misses %d, short rolls %d, single bigs %d, first %s" % [f, w.misses, w.short_rolls(), w.single_bigs(),
				events_of(w, "miss").slice(0, 3)])
		assert_true(off.is_empty(), "%s: hits off the beat %s" % [f, off.slice(0, 3)])
		p.free()
