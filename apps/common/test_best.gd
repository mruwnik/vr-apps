extends Testing

const PATH := "user://test_best.json"


func test_a_score_is_the_best_only_when_it_beats_the_saved_one_for_its_key() -> void:
	DirAccess.remove_absolute(PATH)
	var offers := [["70 m", 30, true], ["70 m", 20, false], ["70 m", 31, true], ["18 m", 5, true], ["70 m", 31, false]]
	for o in offers:
		assert_true(Best.offer(PATH, o[0], o[1]) == o[2], "%s %s" % [o[0], o[1]])
	assert_true(Best.of(PATH, "70 m") == 31 and Best.of(PATH, "18 m") == 5 and Best.of(PATH, "50 m") == 0, "%s" % [Best.read(PATH)])
	DirAccess.remove_absolute(PATH)
