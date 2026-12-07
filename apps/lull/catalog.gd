class_name LullCatalog
extends RefCounted

# What levels refer to by name: obstacle kinds, weapons, AI presets and bodies, read from res://lull/data.
# A Dictionary {"kinds", "weapons", "ai", "bodies"} so tests can copy and break it.

const DIR := "res://lull/data"
const BLOCKS := ["move", "shots", "sight"]
const STYLES := ["block", "slats", "foliage", "field", "crate", "glass"]
const HITS := ["blunt", "edge", "point"]
# Damage classes: a weapon volume's hit, or a bullet.
const CLASSES := ["blunt", "edge", "point", "bullet"]
const ATTACKS := ["shoot", "swing"]

static var cache := {}


static func shared() -> Dictionary:
	if cache.is_empty():
		cache = load_dir(DIR)
	return cache


static func load_dir(dir: String) -> Dictionary:
	var bodies := {}
	for f in DirAccess.get_files_at(dir.path_join("bodies")):
		if f.ends_with(".json"):
			bodies[f.get_basename()] = read(dir.path_join("bodies").path_join(f))
	return {"kinds": read(dir.path_join("kinds.json")), "weapons": read(dir.path_join("weapons.json")),
			"ai": read(dir.path_join("ai.json")), "bodies": bodies}


static func read(path: String) -> Dictionary:
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return d if d is Dictionary else {}


static func validate(cat: Dictionary) -> Array[String]:
	var c := LullCheck.new()
	for k in cat.kinds:
		kind(c, cat.kinds[k], "kinds." + k)
	for w in cat.weapons:
		weapon(c, cat.weapons[w], "weapons." + w)
	for a in cat.ai:
		ai(c, cat.ai[a], "ai." + a)
	for b in cat.bodies:
		body(c, cat.bodies[b], "bodies." + b)
	return c.errors


static func kind(c: LullCheck, k: Variant, path: String) -> void:
	if not c.dict(k, path, ["blocks", "hp", "shield", "pierce", "look"]):
		return
	c.number(k, "shield", path, 0.0, false)
	for i in c.list(k, "blocks", path).size():
		c.one_of({"x": k.blocks[i]}, "x", LullCheck.at(path + ".blocks", i), BLOCKS)
	c.number(k, "hp", path, 1, false)
	c.flag(k, "pierce", path)
	if c.dict(k.get("look", {}), path + ".look", ["style", "color"]):
		c.one_of(k.get("look", {}), "style", path + ".look", STYLES)


static func weapon(c: LullCheck, w: Variant, path: String) -> void:
	if not c.dict(w, path, ["mass", "hold", "grip", "flight", "volumes", "gun"]):
		return
	c.one_of(w, "hold", path, ["pistol"], false)
	c.number(w, "mass", path, 0.01)
	if w.has("grip"):
		c.vec(w, "grip", path, 3)
	if w.has("flight") and c.dict(w.flight, path + ".flight", ["weathervane"]):
		c.number(w.flight, "weathervane", path + ".flight", 0.0)
	var vols := c.list(w, "volumes", path)
	if vols.is_empty():
		c.fail(path + ".volumes", "needs at least one")
	for i in vols.size():
		var p := LullCheck.at(path + ".volumes", i)
		if not c.dict(vols[i], p, ["a", "b", "r", "hit", "look", "damage"]):
			continue
		c.number(vols[i], "damage", p, 0.0, false)
		c.vec(vols[i], "a", p, 3)
		c.vec(vols[i], "b", p, 3)
		c.number(vols[i], "r", p, 0.001)
		c.one_of(vols[i], "hit", p, HITS)
	if w.has("gun") and c.dict(w.gun, path + ".gun", ["muzzle", "rounds", "speed", "r", "round_mass", "damage"]):
		c.vec(w.gun, "muzzle", path + ".gun", 3)
		for k in ["rounds", "speed", "r", "round_mass"]:
			c.number(w.gun, k, path + ".gun", 0.0)
		c.number(w.gun, "damage", path + ".gun", 0.0, false)


static func ai(c: LullCheck, a: Variant, path: String) -> void:
	if not c.dict(a, path, ["attack", "walk", "keep", "aim_s", "swing_s", "cooldown_s", "health", "shield"]):
		return
	c.number(a, "health", path, 0.01)
	if c.dict(a.get("shield"), path + ".shield", CLASSES):
		for k in CLASSES:
			c.number(a.shield, k, path + ".shield", 0.0)
	c.one_of(a, "attack", path, ATTACKS)
	for k in ["walk", "keep", "aim_s", "cooldown_s"]:
		c.number(a, k, path, 0.01)
	c.number(a, "swing_s", path, 0.01, a.get("attack") == "swing")


static func body(c: LullCheck, b: Variant, path: String) -> void:
	if not c.dict(b, path, ["radius", "points", "parts", "braces", "gait", "arm", "eyes", "look"]):
		return
	c.number(b, "radius", path, 0.01)
	var points: Dictionary = b.get("points", {})
	if points.is_empty():
		c.fail(path + ".points", "missing")
	for n in points:
		c.vec(points, n, path + ".points", 3)
	var parts := c.list(b, "parts", path)
	for i in parts.size():
		var p := LullCheck.at(path + ".parts", i)
		if not c.dict(parts[i], p, ["name", "a", "b", "r", "sever", "damage"]):
			continue
		c.number(parts[i], "damage", p, 0.0, false)
		c.one_of(parts[i], "a", p, points)
		c.one_of(parts[i], "b", p, points)
		c.number(parts[i], "r", p, 0.001)
		c.flag(parts[i], "sever", p)
	var cut := LullBody.severed_points(b)
	var braces := c.list(b, "braces", path, false)
	for i in braces.size():
		var p := LullCheck.at(path + ".braces", i)
		var pair: Variant = braces[i]
		if not (pair is Array and pair.size() == 2 and pair.all(func(n: Variant) -> bool: return n in points)):
			c.fail(p, "must be two point names")
		elif pair.any(func(n: String) -> bool: return n in cut):
			c.fail(p, "would hold a severable limb on: braces join trunk points only")
	var swings: Array = b.get("gait", {}).get("swings", [])
	c.number(b.get("gait", {}), "stride", path + ".gait", 0.01)
	for i in swings.size():
		chain(c, swings[i], LullCheck.at(path + ".gait.swings", i), points)
	chain(c, b.get("arm", {}), path + ".arm", points)
	c.one_of(b, "eyes", path, points)


static func chain(c: LullCheck, s: Dictionary, path: String, points: Dictionary) -> void:
	c.one_of(s, "pivot", path, points)
	var pts := c.list(s, "points", path)
	for i in pts.size():
		c.one_of({"p": pts[i]}, "p", LullCheck.at(path + ".points", i), points)
