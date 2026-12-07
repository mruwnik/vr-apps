extends Testing


func test_one_entry_per_song_whatever_its_difficulties() -> void:
	var files := PackedStringArray(["groove-120.json", "groove-120.easy.json", "groove-120.hard.json", "new-song.hard.json", "notes.txt"])
	assert_true(SongMaps.songs(files) == ["groove-120", "new-song"], "%s" % [SongMaps.songs(files)])


func test_the_difficulty_or_the_nearest_there_is() -> void:
	var files := PackedStringArray(["a.json", "a.easy.json", "b.hard.json"])
	var cases := [["a", "easy", "a.easy.json"], ["a", "normal", "a.json"], ["a", "hard", "a.json"], ["b", "easy", "b.hard.json"], ["c", "normal", ""]]
	for c in cases:
		assert_true(SongMaps.file(c[0], c[1], files) == c[2], "%s %s: %s" % [c[0], c[1], SongMaps.file(c[0], c[1], files)])


# One title per song everywhere (picker, board, results, /state): never a slug where a title exists, never a track number.
func test_titles_come_from_the_songs_beats_files_else_the_slug() -> void:
	var dir := ProjectSettings.globalize_path("user://test_song_titles")
	DirAccess.make_dir_recursive_absolute(dir)
	FileAccess.open(dir.path_join("a-100.beats.json"), FileAccess.WRITE).store_string(JSON.stringify({"title": "A 100"}))
	FileAccess.open(dir.path_join("b.beats.json"), FileAccess.WRITE).store_string(JSON.stringify({"bpm": 90}))
	FileAccess.open(dir.path_join("amerika.beats.json"), FileAccess.WRITE).store_string(JSON.stringify({"title": "05 - Amerika"}))
	var titles := SongMaps.titles(["a-100", "b", "c", "amerika"], dir)
	assert_true(titles == {"a-100": "A 100", "b": "b", "c": "c", "amerika": "Amerika"}, "%s" % [titles])
	assert_true(SongMaps.title("amerika", dir) == "Amerika", SongMaps.title("amerika", dir))
	var settings := Settings.new([{"key": "song", "type": "choice", "options": ["a-100", "b"], "default": "a-100", "names": titles}], "")
	assert_true(SongMaps.shown(settings) == "A 100", "the picked song's title, as the picker names it: %s" % SongMaps.shown(settings))
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	DirAccess.remove_absolute(dir)
