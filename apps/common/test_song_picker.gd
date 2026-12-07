extends Testing


func test_left_and_right_cycle_through_the_songs_and_wrap() -> void:
	var songs := ["a", "b", "c"]
	var cases := [["a", 1, "b"], ["c", 1, "a"], ["a", -1, "c"], ["b", -1, "a"], ["gone", 1, "a"]]
	for c in cases:
		assert_true(SongPicker.next(songs, c[0], c[1]) == c[2], "%s %+d: %s" % [c[0], c[1], SongPicker.next(songs, c[0], c[1])])


func test_a_flick_changes_the_song_only_between_games() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_song_picker.json"))
	var settings := Settings.new([{"key": "song", "type": "choice", "default": "a", "options": ["a", "b"], "names": {"b": "B 120"}}], "user://test_song_picker.json")
	var picker := SongPicker.new(settings, func() -> bool: return false)
	picker.flicked(null, Vector2(1, 0))
	assert_true(settings.values.song == "b" and picker.label.text.contains("B 120"), "right picks the next: %s / %s" % [settings.values.song, picker.label.text])
	picker.flicked(null, Vector2(0, 1))
	assert_true(settings.values.song == "b", "up and down leave it")
	picker.playing = func() -> bool: return true
	picker.flicked(null, Vector2(-1, 0))
	picker._process(0.0)
	assert_true(settings.values.song == "b" and not picker.visible, "not while a song plays, paused or not, and hidden")
	picker.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_song_picker.json"))
