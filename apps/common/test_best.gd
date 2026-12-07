extends Testing

const PATH := "user://test_best.json"


func test_a_score_is_the_best_only_when_it_beats_the_saved_one_for_its_key() -> void:
	DirAccess.remove_absolute(PATH)
	var offers := [["70 m", 30, true], ["70 m", 20, false], ["70 m", 31, true], ["18 m", 5, true], ["70 m", 31, false]]
	for o in offers:
		assert_true(Best.offer(PATH, o[0], o[1]) == o[2], "%s %s" % [o[0], o[1]])
	assert_true(Best.of(PATH, "70 m") == 31 and Best.of(PATH, "18 m") == 5 and Best.of(PATH, "50 m") == 0, "%s" % [Best.read(PATH)])
	DirAccess.remove_absolute(PATH)


# The line a game-over prompt shows: a new best says so, else the best to beat.
func test_verdict_offers_the_score_and_says_how_it_went() -> void:
	DirAccess.remove_absolute(PATH)
	assert_true(Best.verdict(PATH, "score", 40) == "NEW BEST", "first")
	assert_true(Best.verdict(PATH, "score", 25) == "best 40", "lower")
	assert_true(Best.verdict(PATH, "score", 41) == "NEW BEST" and Best.of(PATH, "score") == 41, "beaten")
	DirAccess.remove_absolute(PATH)


# Fewest swings, fastest time: lower is better, and there is no best until the first.
func test_least_keeps_the_lowest_and_has_none_before_the_first() -> void:
	DirAccess.remove_absolute(PATH)
	assert_true(Best.least(PATH, "small") == null, "none yet")
	var offers := [["small", 40.0, true], ["small", 45.0, false], ["small", 31.5, true], ["large", 90.0, true]]
	for o in offers:
		assert_true(Best.offer_least(PATH, o[0], o[1]) == o[2], "%s %s" % [o[0], o[1]])
	assert_true(Best.least(PATH, "small") == 31.5 and Best.least(PATH, "large") == 90.0, "%s" % [Best.read(PATH)])
	assert_true(Best.verdict_least(PATH, "small", 33.0, "%.1f s") == "best 31.5 s", "slower")
	assert_true(Best.verdict_least(PATH, "small", 30.0, "%.1f s") == "NEW BEST", "faster")
	DirAccess.remove_absolute(PATH)
