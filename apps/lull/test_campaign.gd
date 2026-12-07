extends Testing

const DT := 1.0 / 30.0
const STAND := Vector3(0, 1.65, 0)
# A scene must be clear within this much game time when every enemy dies the moment it is ready to attack.
const CLEAR_WITHIN_S := 120.0
# Items within reach of the start: this far out from the player, between these heights.
const REACH_M := 1.3
const ITEM_Y := [0.5, 1.8]
# Nothing that blocks movement stands this close to the player's start.
const CLEAR_R := 0.3
const SAVE := "user://test_lull_progress.json"


func scenes() -> Array:
	var out := []
	for name in LullCampaign.names():
		var c := LullCampaign.read(name)
		for s in c.scenes:
			out.append([name, s.level, LullLevel.read(LullCampaign.scene_path(name, s.level))])
	return out


func test_every_campaign_and_its_scenes_validate() -> void:
	assert_true(not LullCampaign.names().is_empty(), "no campaigns")
	for name in LullCampaign.names():
		var errs := LullCampaign.validate(LullCampaign.read(name), name, LullCatalog.shared())
		assert_true(errs.is_empty(), "%s: %s" % [name, errs])


func test_broken_campaigns_name_the_offending_field() -> void:
	var name: String = LullCampaign.names()[0]
	var cases := [
		[func(c: Dictionary) -> void: c.format = "lull-campaign/9", "format"],
		[func(c: Dictionary) -> void: c.scenes = [], "scenes"],
		[func(c: Dictionary) -> void: c.scenes[0].level = "atlantis", "scenes[0].level"],
		[func(c: Dictionary) -> void: c.scenes[1].erase("line"), "scenes[1].line"],
		[func(c: Dictionary) -> void: c.scenes[1].level = c.scenes[0].level, "scenes[1].level"],
		[func(c: Dictionary) -> void: c.encore = 1, "encore"],
	]
	for k in cases:
		var c := LullCampaign.read(name)
		k[0].call(c)
		var errs := LullCampaign.validate(c, name, LullCatalog.shared())
		assert_true(errs.any(func(e: String) -> bool: return e.begins_with(k[1])), "want %s, got %s" % [k[1], errs])


func test_each_campaign_uses_every_obstacle_kind_and_weapon() -> void:
	for name in LullCampaign.names():
		var kinds := {}
		var weapons := {}
		for s in scenes().filter(func(s: Array) -> bool: return s[0] == name):
			for o in s[2].obstacles:
				kinds[o.kind] = true
			for i in s[2].get("items", []):
				weapons[i.weapon] = true
			for w in s[2].waves:
				for e in w.spawns:
					weapons[e.get("weapon", "")] = true
		for k in LullCatalog.shared().kinds:
			assert_true(kinds.has(k), "%s: kind %s unused" % [name, k])
		for k in LullCatalog.shared().weapons:
			assert_true(weapons.has(k), "%s: weapon %s unused" % [name, k])


func test_the_start_is_clear_and_the_items_are_within_reach() -> void:
	for s in scenes():
		var w := LullWorld.new(LullCatalog.shared())
		w.load_level(s[2])
		var at := w.spawn_point().origin
		for o in w.obstacles:
			if "move" not in o.def.blocks:
				continue
			for y in [0.3, 1.0, 1.65]:
				assert_true(LullGeom.box_depth(at + Vector3(0, y, 0), o.xf, o.half + Vector3.ONE * CLEAR_R) < 0.0,
						"%s: a %s stands on the start" % [s[1], o.kind])
		for it in w.items:
			var p: Vector3 = it.xf.origin
			assert_true(Vector2(p.x - at.x, p.z - at.z).length() <= REACH_M and p.y >= ITEM_Y[0] and p.y <= ITEM_Y[1],
					"%s: %s at %s is out of reach" % [s[1], it.weapon, p])


# The board and the how-to card stand where the player sees them from the start, not behind a wall.
func test_the_board_and_the_card_are_in_sight_from_the_start() -> void:
	for s in scenes():
		var w := LullWorld.new(LullCatalog.shared())
		w.load_level(s[2])
		var eye := w.spawn_point() * STAND
		for spot in [["board", LullApp.board_spot(s[2], false)], ["card", LullApp.card_spot(s[2])]]:
			assert_true(w.line_clear(eye, w.spawn_point() * spot[1], ["sight"]), "%s: the %s at %s is hidden" % [s[1], spot[0], spot[1]])
	# The finished campaign's score table (a dozen lines) stands in the last scene.
	for name in LullCampaign.names():
		var c := LullCampaign.read(name)
		var w := LullWorld.new(LullCatalog.shared())
		w.load_level(LullLevel.read(LullCampaign.scene_path(name, c.scenes[-1].level)))
		var mid := LullApp.board_spot(w.level, true, 12)
		for at in [mid, mid + Vector3.UP * 6.0 * LullApp.LINE_M]:
			assert_true(w.line_clear(w.spawn_point() * STAND, w.spawn_point() * at, ["sight"]), "%s: the final board at %s is hidden" % [name, at])


# Every enemy gets to where it can attack the player standing at the start, and dies there; the scene then clears.
# A wave that only a zone could trigger, or an enemy that never finds a way in, fails this.
func test_each_scene_clears_with_every_enemy_reaching_the_player() -> void:
	for s in scenes():
		var w := LullWorld.new(LullCatalog.shared())
		w.load_level(s[2])
		var head := w.spawn_point() * STAND
		var away := Transform3D(Basis.IDENTITY, head + Vector3(0, -5, 5))
		var reached := {}
		var t := 0.0
		while w.over == "" and t < CLEAR_WITHIN_S:
			w.set_player(Transform3D(Basis.IDENTITY, head), away, away)
			w.step(DT, DT)
			w.events.clear()
			for e in w.alive():
				if e.state in ["aim", "swing", "cool"]:
					reached[e.id] = true
					w.kill_enemy(e, 0, Vector3.ZERO)
			t += DT
		var spawned := w.enemies.size()
		assert_true(w.over == "clear", "%s: not clear after %d s (%s), %d of %d enemies reached the player" % [s[1], t, w.over, reached.size(), spawned])


func campaign() -> LullCampaign:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	return LullCampaign.new(LullCampaign.names()[0], SAVE)


func test_clearing_a_scene_scores_it_and_unlocks_the_next() -> void:
	var c := campaign()
	c.start(0)
	assert_true(c.unlocked == 1 and not c.can_start(1), "only the first scene is open")
	c.died()
	c.died()
	assert_true(c.index == 0 and c.deaths[0] == 2, "a death stays on the scene")
	c.cleared(300)
	assert_true(c.index == 1 and c.unlocked == 2 and c.scores[0] == 300, "cleared: next scene, unlocked, scored")
	var again := LullCampaign.new(c.name, SAVE)
	assert_true(again.unlocked == 2 and again.best[0] == 300, "progress is saved")
	assert_true("best 300\n" in again.summary(), "a saved best reads as a whole number: %s" % again.summary())
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))


func test_the_last_clear_finishes_with_per_scene_and_total_scores() -> void:
	var c := campaign()
	c.start(0)
	var n := c.size()
	for i in n:
		c.cleared(100 * (i + 1))
	assert_true(c.finished() and c.total() == 100 * n * (n + 1) / 2, "total %d" % c.total())
	var lines := c.summary().split("\n")
	assert_true(lines.size() == n + 1 and lines[-1].contains(str(c.total())), c.summary())
	assert_true(c.can_start(n - 1), "every scene unlocked")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))


func test_a_better_score_replaces_the_best_and_a_worse_one_does_not() -> void:
	var c := campaign()
	for score in [200, 500, 100]:
		c.start(0)
		c.cleared(score)
	assert_true(c.best[0] == 500, "best %s" % c.best[0])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
