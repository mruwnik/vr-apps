extends Testing

const MAPS := "res://drums/maps"
const STANCE := Vector3(0, 1.65, 0)
const DT := 1.0 / 90.0
const FAST := 4.0
const STROKE_S := 0.2
const VIEW := preload("res://drums/view.gd")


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


# The wrong part of the drum (the skin for a rim note, the rim for a skin note) is a partial: fewer points and no combo
# step, but not a miss, so the combo holds. Only the right part counts towards a full combo.
func test_the_wrong_part_of_the_drum_scores_a_little_and_keeps_the_combo() -> void:
	var r: float = DrumsSim.layout.drums.mid.r + DrumsSim.layout.rim * 0.5
	var w := world_with([note(1.0), note(2.0, "rim"), note(3.0), note(4.0)])
	play(w, [["right", "mid", 1.0], ["left", "mid", 2.0], ["right", "mid", 3.0, FAST, r], ["left", "mid", 4.0]])
	var wrong := events_of(w, "wrong")
	var hit := events_of(w, "hit")
	assert_true(w.misses == 0 and wrong.size() == 2 and w.wrong == 2 and hit.size() == 2, "misses %d, wrong %d, hits %d" % [w.misses, wrong.size(), hit.size()])
	assert_true(w.streak == 2 and hit.back().streak == 2, "the combo held through: %d" % w.streak)
	assert_true(wrong.all(func(e: Dictionary) -> bool: return e.points > 0 and e.points < hit.front().points), "partial points %s" % [wrong])
	assert_true(not w.full_combo(), "no full combo")
	var ok := world_with([note(2.0, "rim"), note(3.0)])
	play(ok, [["right", "mid", 2.0, FAST, r], ["right", "mid", 3.0]])
	assert_true(events_of(ok, "hit").size() == 2 and ok.full_combo(), "right part: both hit")


# A steady lean to one side (a lagging headset, or a player behind the beat) shows as a latency hint; a scatter round
# the beat does not. A weak song on anything above easy suggests easy.
@warning_ignore("integer_division")
func test_the_advice_points_a_steady_lean_at_latency_and_a_weak_song_at_easy() -> void:
	var cases := [[0.13, 0.0, "normal", "130 ms late"], [-0.09, 0.0, "hard", "90 ms early"], [0.0, 0.04, "normal", ""],
			[0.0, 0.04, "easy", ""]]
	for c: Array in cases:
		var notes := []
		for i in 20:
			notes.append(note(2.0 + i * 0.5))
		var w := world_with(notes)
		play(w, range(20).map(func(i: int) -> Array: return ["right" if i % 2 else "left", "mid", 2.0 + i * 0.5 + c[0] + c[1] * (1 if i % 2 else -1)]))
		var advice := w.advice(c[2])
		assert_true((advice == c[3] or advice.contains(c[3])) and advice.contains("latency") == (c[3] != ""), "%s: %s" % [c, advice])
	var weak := world_with(range(10).map(func(i: int) -> Dictionary: return note(2.0 + i)))
	play(weak, range(6).map(func(i: int) -> Array: return ["right" if i % 2 else "left", "mid", 2.0 + i]))
	weak.close(20.0)
	assert_true(weak.advice("normal").contains("easy") and weak.advice("easy") == "", "60%%: %s" % weak.advice("normal"))
	assert_true(weak.last_timing == "miss", "a miss replaces the last hit's timing: %s" % weak.last_timing)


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


# Drumming's effort for the workout layer: taiko-style drumming is about 3.5 MET at rest between hits, more the faster
# you hit and squat, and never above the cap until a real session says otherwise.
func test_drumming_effort_grows_with_hits_and_squats_up_to_a_cap() -> void:
	var mets := [DrumsSim.met(0.0, 0.0), DrumsSim.met(2.0, 0.0), DrumsSim.met(2.0, 1.0), DrumsSim.met(8.0, 4.0)]
	assert_true(mets[0] == DrumsSim.MET_BASE and mets[0] < mets[1] and mets[1] < mets[2] and mets[3] == DrumsSim.MET_CAP, "%s" % [mets])


# Quitting mid-song: the cues, edge arrows and floaters go with the song instead of hanging in the air.
func test_quitting_mid_song_clears_cues_arrows_and_floaters() -> void:
	var view: Node3D = VIEW.new()
	view.world = world_with([note(1.0), note(1.2, "don", "side_l"), note(1.4, "rim")])
	view.build()
	var camera := Node3D.new()
	view.add_arrows(camera)
	view.on_event({"kind": "miss", "drum": "mid"})
	view.sync(0.5, DT, 0.0, Transform3D(Basis.IDENTITY, STANCE), true)
	assert_true(view.cues.size() == 3 and view.popups.size() == 1 and view.arrows.values().any(func(a: Label3D) -> bool: return a.visible),
			"mid-song: cues %d, floaters %d" % [view.cues.size(), view.popups.size()])
	view.world.new_game([], STANCE)
	view.stop()
	view.sync(0.5 + DT, DT, 0.0, Transform3D(Basis.IDENTITY, STANCE), false)
	assert_true(view.cues.is_empty() and view.popups.is_empty() and view.bursts.is_empty()
			and not view.arrows.values().any(func(a: Label3D) -> bool: return a.visible),
			"after quitting: cues %d, floaters %d" % [view.cues.size(), view.popups.size()])
	camera.free()
	view.free()


# A set ends on its own summary: its songs' points, counts and time added up, kept as the set's own best, and its best
# and weakest song by accuracy (two lines, however long the set, so the board stays near eye height).
func test_a_set_sums_its_songs_into_its_own_result() -> void:
	var song := func(title: String, score: int, misses: int, combo: int) -> Dictionary:
		return {"song": title, "score": score, "timings": {"on": 8, "early": 1, "late": 1}, "misses": misses, "max_combo": combo,
				"seconds": 150.0, "full_combo": misses == 0, "accuracy": 10.0 / (10 + misses)}
	var r := preload("res://drums/drums.gd").set_result([song.call("Warm-up 100", 1000, 0, 10), song.call("Surge 150", 3000, 5, 40)],
			"workout set", "hard")
	assert_true(r.slug == "workout-set" and r.difficulty == "hard" and r.score == 4000 and r.misses == 5 and r.max_combo == 40, "%s" % r)
	assert_true(r.timings == {"on": 16, "early": 2, "late": 2} and r.seconds == 300.0 and not r.full_combo, "%s" % r)
	assert_true(r.note == "best: Warm-up 100 · 100%\nweakest: Surge 150 · 67%", r.note)
	var even := preload("res://drums/drums.gd").set_result([song.call("Warm-up 100", 1000, 0, 10), song.call("Surge 150", 3000, 0, 40)],
			"workout set", "hard")
	assert_true(even.note == "every song 100%", even.note)
