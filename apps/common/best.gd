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


# Offers `score`: "NEW BEST", or the best still to beat.
static func verdict(path: String, key: String, score: int) -> String:
	var was := of(path, key)
	return "NEW BEST" if offer(path, key, score) else "best %d" % was


# Lower is better (fewest swings, fastest time), in its own file: the best for `key`, or null before the first.
static func least(path: String, key: String) -> Variant:
	var v: Variant = read(path).get(key)
	return float(v) if v != null else null


# Saves `value` and returns true when it is the first or beats the best for `key`.
static func offer_least(path: String, key: String, value: float) -> bool:
	var all := read(path)
	if all.has(key) and value >= float(all[key]):
		return false
	all[key] = value
	FileAccess.open(path, FileAccess.WRITE).store_string(JSON.stringify(all))
	return true


# Offers `value`: "NEW BEST", or the best still to beat written with `fmt` ("%.1f s").
static func verdict_least(path: String, key: String, value: float, fmt := "%d") -> String:
	var was: Variant = least(path, key)
	return "NEW BEST" if offer_least(path, key, value) else "best " + fmt % was
