extends Testing


func test_combo_multiplier_steps_up_to_four() -> void:
	var mults: Array[int] = []
	for streak in [0, 1, 2, 3, 4, 5, 6, 40]:
		mults.append(BeatJudge.combo_mult(streak))
	assert_true(mults == [1, 1, 2, 2, 3, 3, 4, 4], "got %s" % [mults])
	assert_true(BeatJudge.streak_after(3, 50) == 4, "on-beat kill extends")
	assert_true(BeatJudge.streak_after(3, 25) == 0, "near-beat kill breaks")


func test_points_and_labels_by_offset() -> void:
	var cases := [[0.0, 50, "on"], [-0.05, 50, "on"], [0.08, 25, "late 80 ms"], [-0.1, 25, "early 100 ms"], [0.3, 10, "late 300 ms"]]
	for c in cases:
		assert_true(BeatJudge.shot_points(c[0]) == c[1] and BeatJudge.label(c[0]) == c[2],
				"%s: %d %s" % [c[0], BeatJudge.shot_points(c[0]), BeatJudge.label(c[0])])
