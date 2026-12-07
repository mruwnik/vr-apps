extends Testing


func test_one_entry_per_song_whatever_its_difficulties() -> void:
	var files := PackedStringArray(["groove-120.json", "groove-120.easy.json", "groove-120.hard.json", "new-song.hard.json", "notes.txt"])
	assert_true(SongMaps.songs(files) == ["groove-120", "new-song"], "%s" % [SongMaps.songs(files)])


func test_the_difficulty_or_the_nearest_there_is() -> void:
	var files := PackedStringArray(["a.json", "a.easy.json", "b.hard.json"])
	var cases := [["a", "easy", "a.easy.json"], ["a", "normal", "a.json"], ["a", "hard", "a.json"], ["b", "easy", "b.hard.json"], ["c", "normal", ""]]
	for c in cases:
		assert_true(SongMaps.file(c[0], c[1], files) == c[2], "%s %s: %s" % [c[0], c[1], SongMaps.file(c[0], c[1], files)])
