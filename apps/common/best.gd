class_name Best
# Best scores kept across sessions, by key, in one JSON file per app (user://<app>_best.json).


static func read(path: String) -> Dictionary:
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else {}
	return d if d is Dictionary else {}


static func of(path: String, key: String) -> int:
	return int(read(path).get(key, 0))


# Saves `score` and returns true when it beats the best for `key`.
static func offer(path: String, key: String, score: int) -> bool:
	var all := read(path)
	if score <= int(all.get(key, 0)):
		return false
	all[key] = score
	FileAccess.open(path, FileAccess.WRITE).store_string(JSON.stringify(all))
	return true
