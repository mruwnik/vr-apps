class_name LullLevel
extends RefCounted

# Level files (res://lull/levels/*.json): format in README.md. validate() lists every problem as "path: why".

const FORMAT := "lull-level/1"
const TRIGGERS := ["start", "time", "cleared", "zone", "broken", "any"]
const STATES := ["walk", "aim", "swing", "cool"]
# The wearer: enemies that hold back (keep beyond CLOSE_M) need a gun in reach: one lying within REACH_M of the start, or a
# gunner on the floor that comes within CLOSE_M, close enough to take it from. "gunless": true opts out. A design
# rule checked over every shipped level by test_level.gd, not a format error: test levels are free to break it.
const CLOSE_M := 1.2
const REACH_M := 1.3


static func read(path: String) -> Dictionary:
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return d if d is Dictionary else {}


static func validate(l: Dictionary, cat: Dictionary) -> Array[String]:
	var c := LullCheck.new()
	c.dict(l, "", ["format", "name", "floor", "player", "obstacles", "items", "waves", "board", "card", "lights", "gunless"])
	if l.get("format") != FORMAT:
		c.fail("format", "must be \"%s\"" % FORMAT)
	if c.dict(l.get("floor", {}), "floor", ["size"]):
		c.vec(l.get("floor", {}), "size", "floor", 2, true)
	if c.dict(l.get("player"), "player", ["at", "yaw"]):
		c.vec(l.player, "at", "player", 2)
		c.number(l.player, "yaw", "player", -INF, false)
	c.flag(l, "gunless", "")
	for spot in ["board", "card"]:
		if l.has(spot):
			c.vec(l, spot, "", 3)
	var obstacles := c.list(l, "obstacles", "")
	for i in obstacles.size():
		var p := LullCheck.at("obstacles", i)
		if not c.dict(obstacles[i], p, ["kind", "at", "size", "yaw", "id"]):
			continue
		c.one_of(obstacles[i], "kind", p, cat.kinds)
		c.vec(obstacles[i], "at", p, 3)
		c.vec(obstacles[i], "size", p, 3, true)
		c.number(obstacles[i], "yaw", p, -INF, false)
	check_items(c, l, "", cat)
	var obstacle_ids := {}
	for o in obstacles:
		if o is Dictionary and o.get("id", "") != "":
			obstacle_ids[o.id] = true
	if l.has("lights") and not obstacle_ids.has(l.lights):
		c.fail("lights", "no obstacle has id %s" % [l.lights])
	var waves := c.list(l, "waves", "")
	var ids := {}
	for i in waves.size():
		var id: Variant = waves[i].get("id") if waves[i] is Dictionary else null
		if not id is String or ids.has(id):
			c.fail(LullCheck.at("waves", i) + ".id", "must be a unique name")
		ids[id] = i
	for i in waves.size():
		var p := LullCheck.at("waves", i)
		if not c.dict(waves[i], p, ["id", "trigger", "delay", "spawns", "items"]):
			continue
		check_items(c, waves[i], p, cat)
		trigger(c, waves[i].get("trigger"), p + ".trigger", ids, obstacle_ids)
		c.number(waves[i], "delay", p, 0.0, false)
		var spawns := c.list(waves[i], "spawns", p)
		for j in spawns.size():
			spawn(c, spawns[j], LullCheck.at(p + ".spawns", j), cat)
	for i in waves.size():
		if waves[i] is Dictionary and waits_on(waves, i, ids, {}):
			c.fail("cycle", "wave %s waits on itself through \"cleared\" triggers" % waves[i].get("id"))
	return c.errors


static func check_items(c: LullCheck, d: Dictionary, path: String, cat: Dictionary) -> void:
	var items := c.list(d, "items", path, false)
	for i in items.size():
		var p := LullCheck.at(LullCheck.at(path, "items"), i)
		if not c.dict(items[i], p, ["weapon", "at", "yaw"]):
			continue
		c.one_of(items[i], "weapon", p, cat.weapons)
		c.vec(items[i], "at", p, 3)
		c.number(items[i], "yaw", p, -INF, false)


static func trigger(c: LullCheck, t: Variant, path: String, ids: Dictionary, obstacle_ids: Dictionary) -> void:
	if not c.dict(t, path, ["on", "t", "wave", "at", "size", "of", "obstacle"]) or not c.one_of(t, "on", path, TRIGGERS):
		return
	match t.on:
		"time":
			c.number(t, "t", path, 0.0)
		"cleared":
			c.one_of(t, "wave", path, ids)
		"zone":
			c.vec(t, "at", path, 3)
			c.vec(t, "size", path, 3, true)
		"broken":
			c.one_of(t, "obstacle", path, obstacle_ids)
		"any":
			var of := c.list(t, "of", path)
			if of.is_empty():
				c.fail(path + ".of", "needs at least one trigger")
			for i in of.size():
				trigger(c, of[i], LullCheck.at(path + ".of", i), ids, obstacle_ids)


static func spawn(c: LullCheck, s: Variant, path: String, cat: Dictionary) -> void:
	var ai_keys: Array = cat.ai.values().reduce(func(acc: Array, a: Dictionary) -> Array: return acc + a.keys(), [])
	ai_keys = ai_keys.filter(func(k: String) -> bool: return k != "shield")
	if not c.dict(s, path, ["body", "ai", "weapon", "at", "yaw", "state", "state_s"] + ai_keys):
		return
	c.one_of(s, "body", path, cat.bodies)
	c.vec(s, "at", path, 3 if s.get("at") is Array and s.at.size() == 3 else 2)
	c.one_of(s, "state", path, STATES, false)
	c.number(s, "state_s", path, 0.0, false)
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


# Every enemy comes to melee range, or a gun is to hand, or the level opts out (see CLOSE_M).
static func gun_in_reach(l: Dictionary, cat: Dictionary) -> bool:
	if l.get("gunless", false):
		return true
	var spawns: Array = l.waves.reduce(func(acc: Array, w: Dictionary) -> Array: return acc + w.spawns, [])
	# One on a ledge never comes down, whatever its keep.
	var comes_close := func(s: Dictionary) -> bool: return s.at.size() == 2 and s.get("keep", cat.ai[s.ai].keep) <= CLOSE_M
	var start := Vector2(l.player.at[0], l.player.at[1])
	# Items a wave brings count: a gun that lands within reach later still answers.
	var items: Array = l.waves.reduce(func(acc: Array, w: Dictionary) -> Array: return acc + w.get("items", []), l.get("items", []))
	var on_table: bool = items.any(func(i: Dictionary) -> bool:
		return cat.weapons[i.weapon].has("gun") and Vector2(i.at[0], i.at[2]).distance_to(start) <= REACH_M)
	var to_take := spawns.any(func(s: Dictionary) -> bool: return comes_close.call(s) and cat.weapons.get(s.get("weapon", ""), {}).has("gun"))
	return on_table or to_take or spawns.all(comes_close)
