extends Testing

const BEST := "user://test_archery_best.json"


func shoot(s: ArcherySession, scores: Array) -> void:
	for x: int in scores:
		s.add(x)


func test_arrows_make_ends_of_six_and_a_session_of_ends() -> void:
	var s := ArcherySession.new(70.0, 2)
	shoot(s, [9, 8, 10, 7, 0, 6])
	assert_true(s.ends == [[9, 8, 10, 7, 0, 6]] and s.current.is_empty() and s.total() == 40 and not s.done(), "%s" % [s.ends])
	shoot(s, [10, 10, 9, 9, 8, 8])
	assert_true(s.done() and s.total() == 94 and s.arrows() == 12, "total %d arrows %d" % [s.total(), s.arrows()])


func test_a_finished_session_is_the_best_only_when_it_beats_the_saved_one_at_its_distance_and_length() -> void:
	DirAccess.remove_absolute(BEST)
	var runs := [[70.0, 50, true], [70.0, 40, false], [30.0, 45, true], [70.0, 51, true]]
	for r in runs:
		var s := ArcherySession.new(r[0], 1)
		shoot(s, [r[1] - 5, 1, 1, 1, 1, 1])
		assert_true(s.record(BEST) == r[2], "%s" % [r])
	assert_true(ArcherySession.new(70.0, 1).best(BEST) == 51 and ArcherySession.new(70.0, 2).best(BEST) == 0, "%s" % [Best.read(BEST)])
	DirAccess.remove_absolute(BEST)


# The finished session as the end board shows it: total against the best, each end, arrows (kcal and time are the
# results board's).
func test_a_finished_session_reads_its_total_ends_and_arrows() -> void:
	var s := ArcherySession.new(18.0, 2)
	shoot(s, [9, 8, 10, 7, 0, 6, 10, 10, 9, 9, 8, 8])
	assert_true(s.result_lines(50, true) == "18 m: 94   NEW BEST\nends 40 54\n12 arrows", s.result_lines(50, true))
	assert_true(s.result_lines(120, false).begins_with("18 m: 94   best 120"), s.result_lines(120, false))
