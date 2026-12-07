extends Testing

const STARTER := "res://lull/levels/first_light.json"


func starter() -> Dictionary:
	return LullLevel.read(STARTER)


func errors_after(edit: Callable) -> Array[String]:
	var level := starter()
	edit.call(level)
	return LullLevel.validate(level, LullCatalog.shared())


func test_the_catalog_and_every_shipped_level_validate() -> void:
	assert_true(LullCatalog.validate(LullCatalog.shared()).is_empty(), str(LullCatalog.validate(LullCatalog.shared())))
	for file in DirAccess.get_files_at("res://lull/levels"):
		var errs := LullLevel.validate(LullLevel.read("res://lull/levels".path_join(file)), LullCatalog.shared())
		assert_true(errs.is_empty(), "%s: %s" % [file, errs])


func test_the_starter_level_uses_every_obstacle_kind_and_weapon() -> void:
	var level := starter()
	var kinds: Array = level.obstacles.map(func(o: Dictionary) -> String: return o.kind)
	var weapons: Array = level.items.map(func(i: Dictionary) -> String: return i.weapon)
	for k in LullCatalog.shared().kinds:
		assert_true(k in kinds, "kind %s unused" % k)
	for w in LullCatalog.shared().weapons:
		assert_true(w in weapons, "weapon %s not placed" % w)


func test_broken_levels_name_the_offending_field() -> void:
	var cases := [
		[func(l: Dictionary) -> void: l.erase("format"), "format"],
		[func(l: Dictionary) -> void: l.format = "lull-level/9", "format"],
		[func(l: Dictionary) -> void: l.player.erase("at"), "player.at"],
		[func(l: Dictionary) -> void: l.obstacles[1].kind = "lava", "obstacles[1].kind"],
		[func(l: Dictionary) -> void: l.obstacles[2].size = [1, 0, 1], "obstacles[2].size"],
		[func(l: Dictionary) -> void: l.obstacles[2].at = [1, 2], "obstacles[2].at"],
		[func(l: Dictionary) -> void: l.items[0].weapon = "bazooka", "items[0].weapon"],
		[func(l: Dictionary) -> void: l.waves[1].trigger.wave = "nope", "waves[1].trigger.wave"],
		[func(l: Dictionary) -> void: l.waves[0].trigger = {"on": "cleared", "wave": "second"}, "cycle"],
		[func(l: Dictionary) -> void: l.waves[1].id = "first", "waves[1].id"],
		[func(l: Dictionary) -> void: l.waves[0].trigger.on = "moonrise", "waves[0].trigger.on"],
		[func(l: Dictionary) -> void: l.waves[2].trigger.of[0].erase("size"), "waves[2].trigger.of[0].size"],
		[func(l: Dictionary) -> void: l.waves[0].spawns[0].body = "kraken", "waves[0].spawns[0].body"],
		[func(l: Dictionary) -> void: l.waves[0].spawns[1].ai = "sniper", "waves[0].spawns[1].ai"],
		[func(l: Dictionary) -> void: l.waves[0].spawns[1].weapon = "laser", "waves[0].spawns[1].weapon"],
		[func(l: Dictionary) -> void: l.waves[0].delay = -1, "waves[0].delay"],
		[func(l: Dictionary) -> void: l.surprise = 1, "surprise"],
	]
	for c in cases:
		var errs := errors_after(c[0])
		assert_true(errs.any(func(e: String) -> bool: return e.begins_with(c[1])), "want %s, got %s" % [c[1], errs])


func test_broken_bodies_are_caught() -> void:
	var cases := [
		[func(b: Dictionary) -> void: b.parts[0].b = "halo", "bodies.human.parts[0].b"],
		[func(b: Dictionary) -> void: b.braces.append(["elbow_l", "chest"]), "bodies.human.braces[13]"],
		[func(b: Dictionary) -> void: b.gait.swings[0].pivot = "tail", "bodies.human.gait.swings[0].pivot"],
		[func(b: Dictionary) -> void: b.eyes = "third_eye", "bodies.human.eyes"],
	]
	for c in cases:
		var cat := LullCatalog.shared().duplicate(true)
		c[0].call(cat.bodies.human)
		var errs := LullCatalog.validate(cat)
		assert_true(errs.any(func(e: String) -> bool: return e.begins_with(c[1])), "want %s, got %s" % [c[1], errs])
