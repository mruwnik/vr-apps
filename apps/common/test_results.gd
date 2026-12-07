extends Testing

const PATH := "user://test_results_best.json"


func song(score: int, misses := 1) -> Dictionary:
	return {"headline": "SONG COMPLETE", "slug": "groove-120", "song": "Groove", "difficulty": "normal", "score": score,
			"timings": {"on": 6, "early": 2, "late": 1}, "misses": misses, "max_combo": 5, "seconds": 125.0}


# Each song's score is offered to its song and difficulty's best: NEW BEST shows only when it beats the saved one,
# otherwise the best does; the best is in the file, so it outlasts the app.
func test_the_board_shows_the_song_and_new_best_only_when_beaten() -> void:
	DirAccess.remove_absolute(PATH)
	var game := GameFlow.new(null)
	var kcal := [10.0]
	var board := Results.new(game, PATH, func() -> float: return kcal[0])
	var heard := []
	game.cue = func(c: String) -> bool:
		heard.append(c)
		return true
	var plays := [[300, true, "best 300"], [200, false, "best 300"], [301, true, "best 301"], [301, false, "best 301"]]
	for p in plays:
		game.start()
		assert_true(not board.visible, "hidden in play")
		kcal[0] += 12.5
		heard.clear()
		var r := board.finish(song(p[0]))
		assert_true(heard == ["success" if p[1] else "down"], "a new best is heard: %s" % [heard])
		assert_true(r.new_best == p[1] and board.label.text.contains("NEW BEST") == p[1] and board.label.text.contains(p[2]) != p[1],
				"%d: %s" % [p[0], board.label.text])
		assert_true(board.visible and game.state == "over", "shown at game over")
	assert_true(Best.of(PATH, "groove-120:normal") == 301, "saved by slug and difficulty: %s" % [Best.read(PATH)])
	var text: String = board.label.text
	for want in ["SONG COMPLETE", "Groove · normal", "score 301", "accuracy 90%", "max combo 5", "on 6 · early 2 · late 1 · miss 1", "12.5 kcal · 2:05"]:
		assert_true(text.contains(want), "%s in %s" % [want, text])
	assert_true(not text.contains("FULL COMBO"), "a miss is no full combo")
	board.finish(song(10, 0))
	assert_true(board.label.text.contains("FULL COMBO") and board.label.text.contains("accuracy 100%"), board.label.text)
	board.finish(song(10).merged({"note": "tough going? try easy"}))
	assert_true(board.label.text.ends_with("\ntough going? try easy"), "an app's note ends the board: %s" % board.label.text)
	var failed := board.finish(song(999).merged({"failed": true}))
	assert_true(not failed.new_best and Best.of(PATH, "groove-120:normal") == 301, "a failed run sets no best: %s" % board.label.text)
	game.stop()
	assert_true(not board.visible, "gone on stop")
	board.free()
	game.free()
	DirAccess.remove_absolute(PATH)


# Any game's end, not only a song's: its own lines, then the kcal and time of the game, above the prompt.
func test_any_game_ends_on_its_lines_with_kcal_and_time() -> void:
	var game := GameFlow.new(null)
	var kcal := [10.0]
	var board := Results.new(game, PATH, func() -> float: return kcal[0])
	game.start()
	kcal[0] += 12.5
	board.finish_lines("GAME OVER\nscore 177   NEW BEST", 125.0)
	assert_true(board.label.text == "GAME OVER\nscore 177   NEW BEST\n12.5 kcal · 2:05", board.label.text)
	assert_true(board.visible and game.state == "over", "shown at game over")
	var prompt_top: float = (game.plate.mesh as QuadMesh).size.y / 2.0 + game.plate.position.y
	var board_bottom: float = board.position.y - (board.plate.mesh as QuadMesh).size.y / 2.0
	assert_true(board_bottom > prompt_top, "above the prompt: %.3f over %.3f" % [board_bottom, prompt_top])
	board.free()
	game.free()


# A failed or weak run points at the easier way to keep playing: easy, or no fail once already on easy.
func test_a_hard_run_points_at_easy_or_no_fail() -> void:
	DirAccess.remove_absolute(PATH)
	# difficulty, failed, misses (of 9 hits), the advice
	var cases := [["normal", false, 1, ""], ["normal", false, 4, "tough going? try easy"], ["normal", true, 1, "tough going? try easy"],
			["easy", true, 1, "tough going? try no fail"], ["easy", false, 4, ""]]
	for c in cases:
		var r := Results.complete(song(100, c[2]).merged({"difficulty": c[0], "failed": c[1], "note": "app line"}, true), PATH, 0.0)
		assert_true(r.note == "\n".join(["app line", c[3]]).strip_edges(), "%s: %s" % [c, r.note])
	DirAccess.remove_absolute(PATH)

