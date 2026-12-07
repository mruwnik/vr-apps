extends Testing


func test_left_and_right_cycle_through_the_songs_and_wrap() -> void:
	var songs := ["a", "b", "c"]
	var cases := [["a", 1, "b"], ["c", 1, "a"], ["a", -1, "c"], ["b", -1, "a"], ["gone", 1, "a"]]
	for c in cases:
		assert_true(SongPicker.next(songs, c[0], c[1]) == c[2], "%s %+d: %s" % [c[0], c[1], SongPicker.next(songs, c[0], c[1])])


# The song line is the start prompt's last line, on its plate: clear of the boards under it, as readable as the prompt.
func test_flicks_change_the_song_and_difficulty_only_between_games() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_song_picker.json"))
	var settings := Settings.new([{"key": "song", "type": "choice", "default": "a", "options": ["a", "b"], "names": {"b": "B 120"}},
			{"key": "difficulty", "type": "choice", "default": "normal", "options": SongMaps.DIFFICULTIES}], "user://test_song_picker.json")
	var flow := GameFlow.new(null)
	var picker := SongPicker.new(settings, flow)
	picker.flicked(null, Vector2(1, 0))
	var lines := flow.prompt.text.split("\n")
	assert_true(settings.values.song == "b" and lines[0].begins_with("hold both") and lines[-1].contains("B 120"),
			"right picks the next, under the ask: %s / %s" % [settings.values.song, flow.prompt.text])
	var seen := []
	for dir in [1, 1, -1, -1, -1]:
		picker.flicked(null, Vector2(0, dir))
		seen.append(settings.values.difficulty)
	assert_true(settings.values.song == "b" and seen == ["hard", "hard", "normal", "easy", "easy"], "up and down: difficulty, no wrap: %s" % [seen])
	assert_true(flow.prompt.text.split("\n")[-1].contains("easy"), "shown on the line: %s" % flow.prompt.text)
	flow.start()
	picker.flicked(null, Vector2(-1, 0))
	picker.flicked(null, Vector2(0, 1))
	assert_true(settings.values.song == "b" and settings.values.difficulty == "easy", "not while a song plays")
	flow.blocked = func() -> bool: return true
	flow.show_prompt()
	assert_true(not flow.prompt.text.contains("B 120"), "not on the pause line: %s" % flow.prompt.text)
	picker.free()
	flow.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_song_picker.json"))
