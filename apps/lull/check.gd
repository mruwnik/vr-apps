class_name LullCheck
extends RefCounted

# Collects "path: problem" lines while walking a JSON tree; the level and catalog validators share it.

var errors: Array[String] = []


func fail(path: String, why: String) -> void:
	errors.append("%s: %s" % [path, why])


func dict(d: Variant, path: String, allowed: Array) -> bool:
	if not d is Dictionary:
		fail(path, "must be an object")
		return false
	for k in d:
		if k not in allowed:
			fail(at(path, k), "unknown field")
	return true


func list(d: Dictionary, key: String, path: String, need := true) -> Array:
	if not d.has(key):
		if need:
			fail(at(path, key), "missing")
		return []
	if not d[key] is Array:
		fail(at(path, key), "must be a list")
		return []
	return d[key]


func number(d: Dictionary, key: String, path: String, lo := -INF, need := true) -> void:
	if not d.has(key):
		if need:
			fail(at(path, key), "missing")
		return
	if not (d[key] is float or d[key] is int) or d[key] < lo:
		fail(at(path, key), "must be a number >= %s" % lo)


func vec(d: Dictionary, key: String, path: String, n: int, positive := false) -> void:
	var v: Variant = d.get(key)
	var ok: bool = v is Array and v.size() == n and v.all(func(x: Variant) -> bool: return (x is float or x is int) and (not positive or x > 0))
	if not ok:
		fail(at(path, key), "must be %d %snumbers" % [n, "positive " if positive else ""])


func one_of(d: Dictionary, key: String, path: String, options: Variant, need := true) -> bool:
	if not d.has(key):
		if need:
			fail(at(path, key), "missing")
		return false
	if d[key] not in options:
		fail(at(path, key), "%s is not one of %s" % [d[key], options.keys() if options is Dictionary else options])
		return false
	return true


func flag(d: Dictionary, key: String, path: String) -> void:
	if d.has(key) and not d[key] is bool:
		fail(at(path, key), "must be true or false")


static func at(path: String, key: Variant) -> String:
	if key is int:
		return "%s[%d]" % [path, key]
	return key if path.is_empty() else "%s.%s" % [path, key]
