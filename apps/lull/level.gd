class_name LullLevel
extends RefCounted

# Level files (res://lull/levels/*.json): format in README.md. validate() lists every problem as "path: why".

const FORMAT := "lull-level/1"
const TRIGGERS := ["start", "time", "cleared", "zone", "any"]


static func read(path: String) -> Dictionary:
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return d if d is Dictionary else {}


static func validate(l: Dictionary, cat: Dictionary) -> Array[String]:
	var c := LullCheck.new()
	c.dict(l, "", ["format", "name", "floor", "player", "obstacles", "items", "waves"])
	if l.get("format") != FORMAT:
		c.fail("format", "must be \"%s\"" % FORMAT)
	if c.dict(l.get("floor", {}), "floor", ["size"]):
		c.vec(l.get("floor", {}), "size", "floor", 2, true)
	if c.dict(l.get("player"), "player", ["at", "yaw"]):
		c.vec(l.player, "at", "player", 2)
		c.number(l.player, "yaw", "player", -INF, false)
	var obstacles := c.list(l, "obstacles", "")
	for i in obstacles.size():
		var p := LullCheck.at("obstacles", i)
		if not c.dict(obstacles[i], p, ["kind", "at", "size", "yaw", "id"]):
			continue
		c.one_of(obstacles[i], "kind", p, cat.kinds)
		c.vec(obstacles[i], "at", p, 3)
		c.vec(obstacles[i], "size", p, 3, true)
		c.number(obstacles[i], "yaw", p, -INF, false)
	var items := c.list(l, "items", "", false)
	for i in items.size():
		var p := LullCheck.at("items", i)
		if not c.dict(items[i], p, ["weapon", "at", "yaw"]):
			continue
		c.one_of(items[i], "weapon", p, cat.weapons)
		c.vec(items[i], "at", p, 3)
		c.number(items[i], "yaw", p, -INF, false)
	var waves := c.list(l, "waves", "")
	var ids := {}
	for i in waves.size():
		var id: Variant = waves[i].get("id") if waves[i] is Dictionary else null
		if not id is String or ids.has(id):
			c.fail(LullCheck.at("waves", i) + ".id", "must be a unique name")
		ids[id] = i
	for i in waves.size():
		var p := LullCheck.at("waves", i)
		if not c.dict(waves[i], p, ["id", "trigger", "delay", "spawns"]):
			continue
		trigger(c, waves[i].get("trigger"), p + ".trigger", ids)
		c.number(waves[i], "delay", p, 0.0, false)
		var spawns := c.list(waves[i], "spawns", p)
		for j in spawns.size():
			spawn(c, spawns[j], LullCheck.at(p + ".spawns", j), cat)
	for i in waves.size():
		if waves[i] is Dictionary and waits_on(waves, i, ids, {}):
			c.fail("cycle", "wave %s waits on itself through \"cleared\" triggers" % waves[i].get("id"))
	return c.errors


static func trigger(c: LullCheck, t: Variant, path: String, ids: Dictionary) -> void:
	if not c.dict(t, path, ["on", "t", "wave", "at", "size", "of"]) or not c.one_of(t, "on", path, TRIGGERS):
		return
	match t.on:
		"time":
			c.number(t, "t", path, 0.0)
		"cleared":
			c.one_of(t, "wave", path, ids)
		"zone":
			c.vec(t, "at", path, 3)
			c.vec(t, "size", path, 3, true)
		"any":
			var of := c.list(t, "of", path)
			if of.is_empty():
				c.fail(path + ".of", "needs at least one trigger")
			for i in of.size():
				trigger(c, of[i], LullCheck.at(path + ".of", i), ids)


static func spawn(c: LullCheck, s: Variant, path: String, cat: Dictionary) -> void:
	var ai_keys: Array = cat.ai.values().reduce(func(acc: Array, a: Dictionary) -> Array: return acc + a.keys(), [])
	ai_keys = ai_keys.filter(func(k: String) -> bool: return k != "shield")
	if not c.dict(s, path, ["body", "ai", "weapon", "at", "yaw"] + ai_keys):
		return
	c.one_of(s, "body", path, cat.bodies)
	c.vec(s, "at", path, 2)
	c.number(s, "yaw", path, -INF, false)
	var weapon_ok := c.one_of(s, "weapon", path, cat.weapons, false)
	if not c.one_of(s, "ai", path, cat.ai):
		return
	if cat.ai[s.ai].attack == "shoot" and not (weapon_ok and cat.weapons[s.weapon].has("gun")):
		c.fail(path + ".weapon", "a shooting AI needs a weapon with a gun")
	for k in s:
		if k in ai_keys and k != "attack" and k != "shield":
			c.number(s, k, path, 0.01)


# Wave i, followed through its "cleared" triggers, comes back to a wave already on the path.
static func waits_on(waves: Array, i: int, ids: Dictionary, seen: Dictionary) -> bool:
	if seen.has(i):
		return true
	var deps := cleared_waves(waves[i].get("trigger", {}))
	return deps.any(func(id: Variant) -> bool:
		return ids.has(id) and waits_on(waves, ids[id], ids, seen.merged({i: true})))


static func cleared_waves(t: Variant) -> Array:
	if not t is Dictionary:
		return []
	if t.get("on") == "cleared":
		return [t.get("wave")]
	return t.get("of", []).reduce(func(acc: Array, o: Variant) -> Array: return acc + cleared_waves(o), []) if t.get("on") == "any" else []
