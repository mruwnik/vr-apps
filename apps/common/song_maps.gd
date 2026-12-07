class_name SongMaps
extends RefCounted
# The rhythm games' maps: <song>.json is normal, <song>.<difficulty>.json the others, in one folder per game.

const DIFFICULTIES := ["easy", "normal", "hard"]


# One entry per song, whatever its difficulties.
static func songs(files: PackedStringArray) -> Array:
	var out := []
	for f in files:
		var song := f.get_slice(".", 0)
		if f.get_extension() == "json" and song not in out:
			out.append(song)
	out.sort()
	return out


# The map for song at difficulty, else normal, else whichever exists; "" if the song has none.
static func file(song: String, difficulty: String, files: PackedStringArray) -> String:
	for d in [difficulty, "normal"] + DIFFICULTIES:
		var f := song + (".json" if d == "normal" else ".%s.json" % d)
		if f in files:
			return f
	return ""


# Each song's title from songs/<slug>.beats.json, or its slug when it has none.
static func titles(slugs: Array, songs_dir := Music.default_songs_dir) -> Dictionary:
	var out := {}
	for slug: String in slugs:
		var path := songs_dir.path_join(slug + ".beats.json")
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
		out[slug] = data.title if data is Dictionary and str(data.get("title", "")) != "" else slug
	return out
