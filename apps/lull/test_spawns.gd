extends Testing

# Scripted scenes: waves on broken obstacles, enemies that start mid-action or on a ledge, overhead obstacles, and
# taking an enemy's weapon out of its hand.

const DT := 1.0 / 90.0
const HEAD := Vector3(0, 1.65, 0)


func level(obstacles: Array, waves: Array) -> Dictionary:
	return {"format": LullLevel.FORMAT, "name": "t", "floor": {"size": [40, 40]}, "player": {"at": [0, 0]},
			"obstacles": obstacles, "items": [], "waves": waves}


func wave(id: String, trigger: Dictionary, spawns: Array) -> Dictionary:
	return {"id": id, "trigger": trigger, "delay": 0.0, "spawns": spawns}


func gunner(at: Array, extra := {}) -> Dictionary:
	return {"body": "human", "ai": "gunner", "weapon": "pistol", "at": at}.merged(extra)


func world(l: Dictionary, hand := Vector3(0, -5, 5)) -> LullWorld:
	var errs := LullLevel.validate(l, LullCatalog.shared())
	assert_true(errs.is_empty(), str(errs))
	var w := LullWorld.new(LullCatalog.shared())
	w.load_level(l)
	place(w, hand)
	return w


func place(w: LullWorld, right: Vector3) -> void:
	w.set_player(Transform3D(Basis.IDENTITY, HEAD), Transform3D(Basis.IDENTITY, Vector3(0, -5, 5)), Transform3D(Basis.IDENTITY, right))


func run(w: LullWorld, seconds: float) -> Array:
	var all: Array = []
	for i in int(round(seconds / DT)):
		w.step(DT, DT)
		all.append_array(w.events)
		w.events.clear()
	return all


func shots_by(events: Array, id: int) -> int:
	return events.filter(func(e: Dictionary) -> bool: return e.kind == "shot" and e.by is int and e.by == id).size()


func test_a_wave_waits_for_its_obstacle_to_break() -> void:
	var w := world(level([{"kind": "glass", "at": [0, 0, -3], "size": [2, 2, 0.04], "id": "pane"}], [
		wave("in", {"on": "broken", "obstacle": "pane"}, [gunner([0, -9], {"aim_s": 99.0})])]))
	run(w, 2.0)
	assert_true(w.enemies.is_empty(), "nothing before the glass breaks")
	w.damage(w.obstacles[0], Vector3(0, 1, -3), Vector3.FORWARD)
	run(w, DT)
	assert_true(w.enemies.size() == 1, "the wave comes when it breaks")


func test_a_broken_trigger_must_name_an_obstacle_id() -> void:
	var l := level([{"kind": "glass", "at": [0, 0, -3], "size": [2, 2, 0.04], "id": "pane"}],
			[wave("in", {"on": "broken", "obstacle": "door"}, [gunner([0, -9])])])
	var errs := LullLevel.validate(l, LullCatalog.shared())
	assert_true(errs.any(func(e: String) -> bool: return e.begins_with("waves[0].trigger.obstacle")), str(errs))


# A gunner 4 m off with aim_s 1 fires after a second; one that starts with 0.2 s of aiming left fires at once.
func test_an_enemy_can_start_mid_aim() -> void:
	for c in [[{}, 0], [{"state": "aim", "state_s": 0.2}, 1]]:
		var w := world(level([], [wave("a", {"on": "start"}, [gunner([0, -4], c[0])])]))
		var ev := run(w, 0.4)
		assert_true(shots_by(ev, w.enemies[0].id) == c[1], "%s: %d shots" % [c[0], shots_by(ev, w.enemies[0].id)])


func test_an_enemy_stands_on_a_ledge_and_shoots_down() -> void:
	var w := world(level([{"kind": "solid", "at": [0, 2.3, 3], "size": [3, 0.2, 1.2]}],
			[wave("a", {"on": "start"}, [gunner([0, 2.5, 3], {"keep": 12.0, "aim_s": 0.3})])]))
	var ev := run(w, 1.0)
	var e: Dictionary = w.enemies[0]
	assert_near(e.pos.y, 2.5, 1e-3, "stays on the ledge")
	assert_true(shots_by(ev, e.id) >= 1, "sees and shoots the player below")


# A roof over the way in is no wall; a bench across it is.
func test_only_obstacles_at_body_height_block_walking() -> void:
	for c in [[2.3, true], [0.0, false]]:
		var w := world(level([{"kind": "solid", "at": [0, c[0], -2], "size": [6, 0.45, 0.4]}],
				[wave("a", {"on": "start"}, [{"body": "human", "ai": "brawler", "weapon": "club", "at": [0, -4], "aim_s": 99.0}])]))
		run(w, 2.5)
		assert_true((w.enemies[0].state == "aim") == c[1], "slab at %s m: %s at %s" % [c[0], w.enemies[0].state, w.enemies[0].pos])


func test_an_empty_hand_takes_the_gun_out_of_an_enemy_hand() -> void:
	var w := world(level([], [wave("a", {"on": "start"}, [gunner([0, -1.2], {"keep": 1.0, "aim_s": 99.0})])]))
	run(w, 0.3)
	var e: Dictionary = w.enemies[0]
	var gun: Dictionary = e.item
	place(w, gun.xf.origin - LullWorld.PALM)
	w.step(0.0, DT)
	assert_true(w.grab("right") and w.hands.right.item == gun, "took the gun")
	assert_true(e.item.is_empty() and e.state == "stagger", "the enemy is left empty-handed, staggering")
	e.ai.aim_s = 0.1
	var ev := run(w, 3.0)
	assert_true(shots_by(ev, e.id) == 0 and w.over == "" and e.state == "walk", "an unarmed enemy only walks: %s" % e.state)


# A wave can bring things with it: a pistol that lands within reach when the wave comes.
func test_a_wave_brings_its_items() -> void:
	var w := world(level([], [{"id": "a", "trigger": {"on": "time", "t": 1.0}, "delay": 0.0, "spawns": [],
			"items": [{"weapon": "pistol", "at": [0.3, 0.9, -0.6], "yaw": 80}]}]))
	run(w, 0.5)
	assert_true(w.items.is_empty(), "nothing before the wave")
	run(w, 1.0)
	assert_true(w.items.size() == 1 and w.items[0].weapon == "pistol" and w.items[0].state == "rest", "the pistol came: %s" % [w.items])


# After repeated deaths every enemy takes longer to aim or wind up, a mid-aim start included; nothing else changes.
func test_aim_ease_slows_the_aim_and_the_windup() -> void:
	var w := world(level([], [{"id": "a", "trigger": {"on": "start"}, "delay": 0.0, "spawns": [
		{"body": "human", "ai": "gunner", "weapon": "pistol", "at": [0, -6], "yaw": 180, "state": "aim", "state_s": 1.0},
		{"body": "human", "ai": "brawler", "weapon": "club", "at": [2, -6], "yaw": 180}]}]))
	w.aim_ease = 1.5
	w.load_level(w.level)
	run(w, 0.01)
	var gunner: Dictionary = w.enemies[0]
	var brawler: Dictionary = w.enemies[1]
	assert_near(gunner.ai.aim_s, 1.5 * LullCatalog.shared().ai.gunner.aim_s, 1e-6, "gunner aim_s")
	assert_near(gunner.timer, 1.5, 0.05, "the mid-aim start is slowed too")
	assert_near(brawler.ai.aim_s, 1.5 * LullCatalog.shared().ai.brawler.aim_s, 1e-6, "brawler windup")
	assert_near(brawler.ai.walk, LullCatalog.shared().ai.brawler.walk, 1e-6, "brawler walks as fast")
