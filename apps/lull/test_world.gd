extends Testing

const DT := 1.0 / 90.0
const HEAD := Vector3(0, 1.65, 0)


func level(obstacles: Array, spawns: Array, items: Array = [], waves: Array = []) -> Dictionary:
	var w := waves if not waves.is_empty() else [{"id": "a", "trigger": {"on": "start"}, "delay": 0.0, "spawns": spawns}]
	return {"format": LullLevel.FORMAT, "name": "t", "floor": {"size": [40, 40]}, "player": {"at": [0, 0]},
			"obstacles": obstacles, "items": items, "waves": w}


func world(l: Dictionary) -> LullWorld:
	assert_true(LullLevel.validate(l, LullCatalog.shared()).is_empty(), str(LullLevel.validate(l, LullCatalog.shared())))
	var w := LullWorld.new(LullCatalog.shared())
	w.load_level(l)
	w.set_player(Transform3D(Basis.IDENTITY, HEAD), far_hand(), far_hand())
	return w


# Hands parked out of the way, where nothing reaches them.
func far_hand() -> Transform3D:
	return Transform3D(Basis.IDENTITY, Vector3(0, -5, 5))


func run(w: LullWorld, seconds: float, scale := 1.0) -> Array:
	var all: Array = []
	for i in int(round(seconds / DT)):
		w.step(DT * scale, DT)
		all.append_array(w.events)
		w.events.clear()
	return all


func kinds(events: Array) -> Array:
	return events.map(func(e: Dictionary) -> String: return e.kind)


func gunner(x: float, z: float, extra := {}) -> Dictionary:
	return {"body": "human", "ai": "gunner", "weapon": "pistol", "at": [x, z]}.merged(extra)


func brawler(x: float, z: float, weapon := "club", extra := {}) -> Dictionary:
	return {"body": "human", "ai": "brawler", "weapon": weapon, "at": [x, z]}.merged(extra)


func box(kind: String, at: Array, size: Array, yaw := 0.0) -> Dictionary:
	return {"kind": kind, "at": at, "size": size, "yaw": yaw}


# A bare projectile flying from `from` toward -Z at `speed`, owned by nobody in particular.
func shot(w: LullWorld, from: Vector3, vel: Vector3) -> Dictionary:
	return w.add_projectile(from, vel, 0.025, "test")


# The enemy stands still and is posed, its parts ready to be hit.
func standing(w: LullWorld) -> Dictionary:
	run(w, DT)
	var e: Dictionary = w.enemies[0]
	e.ai.walk = 0.0
	e.ai.aim_s = 1e9
	# A still frame, so the body's velocity is that of standing.
	run(w, DT)
	return e


func test_waves_follow_their_triggers_and_delays() -> void:
	var waves := [
		{"id": "a", "trigger": {"on": "start"}, "delay": 1.0, "spawns": [gunner(0, -9, {"walk": 0.01})]},
		{"id": "b", "trigger": {"on": "cleared", "wave": "a"}, "delay": 0.5, "spawns": [gunner(2, -9, {"walk": 0.01})]},
		{"id": "c", "trigger": {"on": "time", "t": 30.0}, "spawns": [gunner(-2, -9, {"walk": 0.01})]},
		{"id": "d", "trigger": {"on": "any", "of": [{"on": "zone", "at": [1, 0, 0], "size": [0.5, 2.5, 0.5]}, {"on": "time", "t": 99.0}]}, "spawns": [gunner(-4, -9, {"walk": 0.01})]},
	]
	var w := world(level([], [], [], waves))
	run(w, 0.9)
	assert_true(w.enemies.is_empty(), "a waits for its delay")
	run(w, 0.2)
	assert_true(w.enemies.size() == 1, "a spawned: %d" % w.enemies.size())
	w.kill_enemy(w.enemies[0], 0, Vector3.ZERO)
	run(w, 0.4)
	assert_true(w.enemies.size() == 1, "b waits 0.5 s after a is cleared")
	run(w, 0.2)
	assert_true(w.enemies.size() == 2, "b spawned")
	w.set_player(Transform3D(Basis.IDENTITY, Vector3(1, 1.6, 0)), far_hand(), far_hand())
	run(w, DT * 2)
	assert_true(w.enemies.size() == 3, "d spawned when the head entered its zone")
	run(w, 30.0, 1.0)
	assert_true(w.enemies.size() == 4, "c spawned at t 30")


func test_frozen_time_freezes_enemies_and_shots() -> void:
	var w := world(level([], [brawler(0, -6)]))
	run(w, 0.5)
	var e: Dictionary = w.enemies[0]
	var p := shot(w, Vector3(3, 1, 0), Vector3(0, 0, -10))
	var at: Vector3 = e.pos
	var shot_at: Vector3 = p.pos
	run(w, 1.0, 0.0)
	assert_true(e.pos == at and p.pos == shot_at, "moved with the clock at 0")
	run(w, 1.0, 0.05)
	assert_near(at.distance_to(e.pos), 0.05 * e.ai.walk, 0.02, "walks at 5%")


func test_enemies_walk_around_what_blocks_movement_and_stop_at_their_range() -> void:
	for kind in ["solid", "fence", "hedge", "glass", "crate"]:
		var w := world(level([box(kind, [0, 0, -3], [3, 1.5, 0.3])], [brawler(0, -7)]))
		var inside := false
		for i in 40:
			run(w, 0.25)
			inside = inside or LullGeom.box_depth(w.enemies[0].pos + Vector3(0, 0.75, 0), w.obstacles[0].xf, w.obstacles[0].half) > -0.2
		var flat: Vector3 = w.enemies[0].pos * Vector3(1, 0, 1)
		assert_true(not inside, "%s: walked into it" % kind)
		assert_near(flat.length(), w.enemies[0].ai.keep, 0.25, "%s: stops at its range" % kind)


func test_a_ward_lets_enemies_walk_through() -> void:
	var w := world(level([box("ward", [0, 0, -3], [3, 2, 0.05])], [brawler(0, -5)]))
	run(w, 2.0)
	assert_true(w.enemies[0].pos.z > -2.5, "through the ward at %s" % w.enemies[0].pos)


func test_projectiles_meet_each_kind_by_its_flags() -> void:
	# kind, does the shot come out the far side, does the obstacle break
	for c in [["solid", false, false], ["fence", true, false], ["hedge", true, false], ["ward", false, false],
			["glass", true, true], ["crate", false, false]]:
		var w := world(level([box(c[0], [0, 0, -3], [3, 2, 0.3])], [], [], [{"id": "a", "trigger": {"on": "time", "t": 99.0}, "spawns": [gunner(0, -9)]}]))
		var p := shot(w, Vector3(0, 1, -1), Vector3(0, 0, -15))
		var ev := run(w, 0.5)
		assert_true((p.pos.z < -4.0) == c[1], "%s: shot at %s" % [c[0], p.pos])
		assert_true(w.obstacles[0].broken == c[2], "%s broken %s" % [c[0], w.obstacles[0].broken])
		assert_true(("shatter" in kinds(ev)) == c[2], "%s shatter event" % c[0])


func test_a_crate_breaks_after_its_hits() -> void:
	var w := world(level([box("crate", [0, 0, -3], [1, 1, 1])], [], [], [{"id": "a", "trigger": {"on": "time", "t": 99.0}, "spawns": [gunner(0, -9)]}]))
	for i in 3:
		assert_true(not w.obstacles[0].broken, "whole before shot %d" % i)
		shot(w, Vector3(0, 0.5, -1), Vector3(0, 0, -15))
		run(w, 0.3)
	assert_true(w.obstacles[0].broken and not w.shards.is_empty(), "broken into shards")


func test_a_gunner_with_sight_shoots_the_player_dead_and_a_hedge_hides_the_player() -> void:
	var w := world(level([], [gunner(0, -6)]))
	var ev := run(w, 4.0)
	assert_true("shot" in kinds(ev) and w.over == "dead", "open ground: %s, %s" % [kinds(ev), w.over])
	w = world(level([box("hedge", [0, 0, -5.4], [8, 2.2, 0.6])], [gunner(0, -6, {"walk": 0.01})]))
	ev = run(w, 4.0)
	assert_true("shot" not in kinds(ev) and w.over == "", "behind a hedge: %s" % [kinds(ev)])


# Taking aim is an event (the app pings a threat the player can't see).
func test_taking_aim_is_an_event() -> void:
	var w := world(level([], [gunner(0, -4)]))
	var aims: Array = run(w, 1.0).filter(func(e: Dictionary) -> bool: return e.kind == "aim")
	assert_true(aims.size() == 1 and aims[0].at.distance_to(Vector3(0, 1.5, -4)) < 0.6, "aim: %s" % [aims])


# The death says where it came from: a gunner ahead, a swing from the left.
func test_a_death_says_where_it_came_from() -> void:
	for c in [[gunner(0, -6), "shot", Vector3.FORWARD], [brawler(-1.0, 0.0, "club", {"aim_s": 0.1}), "swing", Vector3.LEFT]]:
		var w := world(level([], [c[0]]))
		var dead: Array = run(w, 6.0).filter(func(e: Dictionary) -> bool: return e.kind == "dead")
		assert_true(dead.size() == 1 and dead[0].by == c[1], "%s: %s" % [c[1], dead])
		var to: Vector3 = (dead[0].get("from", HEAD) - HEAD) * Vector3(1, 0, 1)
		assert_true(to.normalized().dot(c[2]) > 0.8, "%s came from %s" % [c[1], to])


func test_leaning_out_of_the_way_dodges_a_shot() -> void:
	var w := world(level([], [], [], [{"id": "a", "trigger": {"on": "time", "t": 99.0}, "spawns": [gunner(0, -9)]}]))
	shot(w, Vector3(0, 1.65, -6), Vector3(0, 0, 10))
	run(w, 0.3)
	w.set_player(Transform3D(Basis.IDENTITY, Vector3(0.5, 1.65, 0)), far_hand(), far_hand())
	run(w, 1.0)
	assert_true(w.over == "", "dodged")


# The held weapon swung through `target` across the frame, from `sweep` to the side to `sweep` past it.
func swing_through(w: LullWorld, side: String, target: Vector3, axis: Vector3, speed: float) -> Array:
	var all: Array = []
	var frames := 12
	for k in frames + 1:
		var u := float(k) / frames - 0.5
		var hand := target + axis * u * speed * DT * frames
		w.set_player(Transform3D(Basis.IDENTITY, HEAD), far_hand() if side == "right" else Transform3D(Basis.IDENTITY, hand), Transform3D(Basis.IDENTITY, hand) if side == "right" else far_hand())
		w.step(0.0, DT)
		all.append_array(w.events)
		w.events.clear()
	return all


func hold(w: LullWorld, weapon: String, side := "right") -> Dictionary:
	var item := w.add_item(weapon, Transform3D(Basis.IDENTITY, Vector3(0.3, 1.0, -0.4)))
	for i in 2:
		w.set_player(Transform3D(Basis.IDENTITY, HEAD), far_hand(), Transform3D(Basis.IDENTITY, Vector3(0.3, 1.0, -0.4)))
		w.step(0.0, DT)
	assert_true(w.grab(side), "grabbed %s" % weapon)
	return item


func test_a_held_weapon_hits_by_its_class_and_only_when_swung_fast() -> void:
	# weapon, swing direction, hand speed m/s, killed, severed. The hand passes 0.75 m in front of the chest, so the
	# weapon's working end (0.5-0.9 m out along -Z) crosses the body. Health 0.1: one hit through the shield kills.
	for c in [["club", Vector3.RIGHT, 4.0, true, false], ["club", Vector3.RIGHT, 0.6, false, false],
			["blade", Vector3.RIGHT, 4.0, true, true], ["spear", Vector3.FORWARD, 3.0, true, false],
			["spear", Vector3.RIGHT, 4.0, false, false], ["brick", Vector3.RIGHT, 4.0, true, false]]:
		var w := world(level([], [brawler(0, -1.4, "club", {"health": 0.1})]))
		var e := standing(w)
		hold(w, c[0])
		var reach := 0.75 if c[0] != "brick" else 0.0
		var chest: Vector3 = e.body.at("chest") if c[0] != "spear" or c[1] != Vector3.RIGHT else e.body.at("chest") + Vector3(0, 0, 0.35)
		var hand: Vector3 = chest + Vector3(0, 0, reach) - (c[1] * 0.2 if c[1] == Vector3.FORWARD else Vector3.ZERO)
		var ev := swing_through(w, "right", hand, c[1], c[2])
		assert_true(e.dead == c[3], "%s %s at %s: dead %s, %s" % [c[0], c[1], c[2], e.dead, kinds(ev)])
		assert_true(("sever" in kinds(ev)) == c[4], "%s sever %s" % [c[0], kinds(ev)])


# The hand moves at `vel` for `seconds`, then lets go while still moving.
func throw(w: LullWorld, vel: Vector3, seconds: float, scale: float) -> void:
	var start := Vector3(0.3, 1.0, -0.4)
	for k in int(round(seconds / DT)) + 1:
		w.set_player(Transform3D(Basis.IDENTITY, HEAD), far_hand(), Transform3D(Basis.IDENTITY, start + vel * DT * k))
		w.step(DT * scale, DT)
		w.events.clear()
	w.release("right")


func test_a_thrown_weapon_leaves_at_the_hand_speed_and_flies_it_in_game_time() -> void:
	# A throw ends at full speed; a slow game clock (0.25) makes it cover a quarter of the ground per real second.
	for scale in [1.0, 0.25]:
		var w := world(level([], [], [], [{"id": "a", "trigger": {"on": "time", "t": 99.0}, "spawns": [gunner(0, -9)]}]))
		w.throw_gain = 1.0
		var brick := hold(w, "brick")
		var vel := Vector3(-0.5, 2.0, -7.0)
		throw(w, vel, 0.15, scale)
		assert_near(brick.vel.length(), vel.length(), 0.03 * vel.length(), "release speed at scale %s" % scale)
		assert_near(brick.vel.angle_to(vel), 0.0, 0.03, "release direction")
		var at: Vector3 = brick.xf.origin
		run(w, 0.1, scale)
		assert_near(at.distance_to(brick.xf.origin), vel.length() * 0.1 * scale, 0.03, "flown in 0.1 s real at scale %s" % scale)


func test_only_a_player_throw_counts_as_in_flight_for_the_clock() -> void:
	var w := world(level([], [gunner(0, -9)]))
	var e := standing(w)
	w.kill_enemy(e, 1, Vector3(0, 2, 1))
	w.add_projectile(Vector3(0.3, 1.2, -1.0), Vector3(0, 0, -18), 0.025, "player")
	assert_true(not LullClock.throw_in_flight(w.items), "a bullet and a dead gunner's falling pistol are not throws")
	hold(w, "brick")
	throw(w, Vector3(0.0, 2.0, -5.0), 0.1, 1.0)
	assert_true(LullClock.throw_in_flight(w.items), "the thrown brick is in flight")
	run(w, 3.0)
	assert_true(not LullClock.throw_in_flight(w.items), "landed")


func test_a_thrown_brick_is_a_hit() -> void:
	var w := world(level([], [brawler(0, -4)]))
	var e := standing(w)
	hold(w, "brick")
	throw(w, Vector3(-0.5, 2.0, -7.0), 0.1, 1.0)
	var ev := run(w, 1.5)
	assert_true(e.dead and "kill" in kinds(ev), "thrown brick: %s" % [kinds(ev)])


func test_an_empty_gun_reloads_in_real_time_even_in_frozen_time() -> void:
	for scale in [0.0, 1.0]:
		var w := world(level([], [gunner(0, -9, {"walk": 0.01})]))
		w.reload_s = 1.0
		hold(w, "pistol")
		var shots := 0
		for i in 6:
			shots += int(w.fire("right"))
			run(w, w.fire_cooldown_s + DT, scale)
		assert_true(shots == 6 and not w.fire("right"), "scale %s: six rounds, then reloading" % scale)
		run(w, 1.0, scale)
		assert_true(w.fire("right"), "scale %s: reloaded after a real second" % scale)


# Points the held pistol's barrel (its rear at `from`) at `to`.
func aim(w: LullWorld, from: Vector3, to: Vector3) -> void:
	var bore := Transform3D(Basis.looking_at(to - from, Vector3.UP), from)
	for i in 2:
		w.set_player(Transform3D(Basis.IDENTITY, HEAD), far_hand(), bore * PistolPose.frame(w.pistol_grip_deg).affine_inverse())
		w.step(0.0, DT)


func miss_with(w: LullWorld, weapon: String) -> void:
	hold(w, weapon)
	if weapon == "brick":
		throw(w, Vector3(4.0, 1.0, 0.0), 0.1, 1.0)
		return
	aim(w, Vector3(0.3, 1.2, -0.4), Vector3(3.0, 0.0, -2.0))
	w.fire("right")


# A miss lowers the score, never below 0, and never ends the level.
func test_a_miss_costs_score_down_to_zero_and_never_ends_the_level() -> void:
	for weapon in ["pistol", "brick"]:
		var w := world(level([], [gunner(0, -9, {"walk": 0.01, "aim_s": 1e9})]))
		w.score = LullWorld.MISS_POINTS + 10
		miss_with(w, weapon)
		run(w, 2.0)
		assert_true(w.score == 10 and w.misses == 1 and w.over == "", "%s: score %d, misses %d, over '%s'" % [weapon, w.score, w.misses, w.over])
		w.miss(weapon)
		assert_true(w.score == 0 and w.misses == 2 and w.over == "",
				"%s: score %d, misses %d, over '%s'" % [weapon, w.score, w.misses, w.over])


func kill_score(cls: String, part: String, speed: float, who: Dictionary) -> int:
	var w := world(level([], [brawler(0, -4, "club", {"health": 0.1})]))
	var e := standing(w)
	var i: int = e.body.parts.map(func(p: Dictionary) -> String: return p.name).find(part)
	w.hit(e, i, cls, Vector3(0, 0, -speed), 1.0, 1.0, {"at": Vector3.ZERO, "normal": Vector3.UP}, who)
	assert_true(e.dead, "%s %s at %s kills" % [cls, part, speed])
	return w.score


func test_a_kill_scores_more_for_a_harder_hit_and_more_style() -> void:
	var shot_chest := kill_score("bullet", "chest", 4.0, {"by": "player"})
	# better, worse
	for c in [
		[shot_chest, 0],
		[kill_score("bullet", "chest", 6.0, {"by": "player"}), shot_chest],
		[kill_score("bullet", "head", 4.0, {"by": "player"}), shot_chest],
		[kill_score("blunt", "chest", 4.0, {"by": "player", "weapon": "club"}), shot_chest],
		[kill_score("blunt", "chest", 4.0, {"by": "player", "weapon": "brick", "thrown": true}), kill_score("blunt", "chest", 4.0, {"by": "player", "weapon": "club"})],
	]:
		assert_true(c[0] > c[1], "%d > %d" % c)


func chest_of(e: Dictionary) -> Vector3:
	var p: Dictionary = e.body.parts[1]
	return (e.body.pos[p.a] + e.body.pos[p.b]) * 0.5


func test_aim_assist_takes_a_shot_a_little_wide_of_a_body() -> void:
	# assist deg, barrel this many deg wide of the chest centre, hits. The chest is ~1.2 deg either side at 9 m.
	for c in [[2.5, 3.0, true], [0.0, 3.0, false], [2.5, 6.0, false]]:
		var w := world(level([], [gunner(0, -9, {"health": 0.1})]))
		w.aim_assist_deg = c[0]
		var e := standing(w)
		hold(w, "pistol")
		var from := Vector3(0.3, 1.4, -0.4)
		aim(w, from, from + (chest_of(e) - from).rotated(Vector3.UP, deg_to_rad(c[1])))
		w.fire("right")
		var ev := run(w, 1.0)
		assert_true(("hit" in kinds(ev)) == c[2], "assist %s, %s deg wide: %s" % [c[0], c[1], kinds(ev)])


func test_aim_assist_leads_a_moving_body() -> void:
	var w := world(level([], [gunner(0, -9)]))
	var e := standing(w)
	hold(w, "pistol")
	var from := Vector3(0.3, 1.4, -0.4)
	aim(w, from, chest_of(e))
	for i in e.body.vel.size():
		e.body.vel[i] = Vector3(1.0, 0, 0)
	w.fire("right")
	var p: Dictionary = w.projectiles.back()
	var lead: Vector3 = chest_of(e) + Vector3(1.0, 0, 0) * p.pos.distance_to(chest_of(e)) / p.vel.length()
	var ray: Vector3 = p.vel.normalized()
	var off: Vector3 = (lead - p.pos) - ray * (lead - p.pos).dot(ray)
	assert_true(off.length() < 0.25, "aimed at the body where it will be (0.5 m along): passes %.2f m from its chest" % off.length())


# Pistols sit in the hand as PistolPose puts them (the wand's handle is the grip, the barrel at the grip angle to it),
# and the shot leaves down that barrel from the muzzle.
func test_every_gun_fires_down_its_barrel_along_the_pistol_ray() -> void:
	for deg in [90.0, PistolPose.DEFAULT_DEG, 125.0]:
		for name in LullCatalog.shared().weapons:
			var def: Dictionary = LullCatalog.shared().weapons[name]
			if not def.has("gun"):
				continue
			var muzzle := LullGeom.vec3(def.gun.muzzle)
			var bores: Array = def.volumes.filter(func(v: Dictionary) -> bool:
				return Vector2(v.a[0], v.a[1]).is_zero_approx() and Vector2(v.b[0], v.b[1]).is_zero_approx())
			assert_true(Vector2(muzzle.x, muzzle.y).is_zero_approx() and not bores.is_empty(), "%s: muzzle %s, bores %d" % [name, muzzle, bores.size()])
			var w := world(level([], [gunner(0, -9, {"walk": 0.01})]))
			w.pistol_grip_deg = deg
			hold(w, name)
			var hand := Transform3D(Basis.from_euler(Vector3(0.3, -0.7, 0.2)), Vector3(0.3, 1.0, -0.4))
			for i in 2:
				w.set_player(Transform3D(Basis.IDENTITY, HEAD), far_hand(), hand)
				w.step(0.0, DT)
			w.fire("right")
			var p: Dictionary = w.projectiles.back()
			var bore := hand * PistolPose.frame(deg)
			var ray := -bore.basis.z
			assert_near(p.vel.normalized().angle_to(ray), 0.0, 1e-4, "%s at %s deg fires down the barrel" % [name, deg])
			var off: Vector3 = (p.pos - bore.origin) - ray * (p.pos - bore.origin).dot(ray)
			assert_near(off.length(), 0.0, 1e-4, "%s at %s deg: muzzle on the barrel's ray" % [name, deg])


func test_a_held_blade_knocks_a_shot_aside() -> void:
	var w := world(level([], [], [], [{"id": "a", "trigger": {"on": "time", "t": 99.0}, "spawns": [gunner(0, -9)]}]))
	hold(w, "blade")
	var p := shot(w, Vector3(0.3, 1.0, -6.0), Vector3(0, 0, 10))
	var ev: Array = []
	for i in 80:
		w.step(DT, DT)
		ev.append_array(w.events)
		w.events.clear()
	assert_true("deflect" in kinds(ev) and w.over == "", "deflected: %s, over %s, shot at %s" % [kinds(ev), w.over, p.pos])


func test_a_brawler_swing_kills_and_a_dead_enemy_drops_its_weapon() -> void:
	var w := world(level([], [brawler(0, -4)]))
	var ev := run(w, 8.0)
	assert_true("swing" in kinds(ev) and w.over == "dead", "brawler: %s %s" % [kinds(ev), w.over])
	w = world(level([], [gunner(0, -9)]))
	run(w, DT)
	var before := w.items.size()
	w.kill_enemy(w.enemies[0], 0, Vector3.ZERO)
	run(w, 2.0)
	assert_true(w.items.size() == before and w.items.back().state == "rest" and w.items.back().xf.origin.y < 0.2, "dropped %s" % [w.items.map(func(i: Dictionary) -> String: return i.state)])


func test_a_level_is_clear_when_every_wave_is_down() -> void:
	var w := world(level([], [gunner(0, -9), gunner(3, -9)]))
	run(w, DT)
	for e in w.enemies.duplicate():
		w.kill_enemy(e, 0, Vector3.ZERO)
	run(w, DT)
	assert_true(w.over == "clear", w.over)


# A club swung flat through a standing enemy's chest at `speed`; the hit events.
func club_hit(w: LullWorld, e: Dictionary, speed: float) -> Array:
	var ev := swing_through(w, "right", e.body.at("chest") + Vector3(0, 0, 0.75), Vector3.RIGHT, speed)
	w.hands.right.item.hit_until.clear()
	return ev.filter(func(x: Dictionary) -> bool: return x.kind == "hit")


func test_a_hit_carries_its_energy_and_the_shield_stops_weak_ones() -> void:
	var w := world(level([], [brawler(0, -1.4)]))
	var e := standing(w)
	var club := hold(w, "club")
	var mass: float = club.def.mass
	var weak := club_hit(w, e, 1.0)
	assert_true(weak.size() == 1 and weak[0].blocked and weak[0].damage == 0.0 and e.health == e.max_health, "weak: %s" % [weak])
	var hits := club_hit(w, e, 4.0)
	assert_true(hits.size() == 1, "one hit: %s" % [hits])
	var h: Dictionary = hits[0]
	assert_near(h.energy, 0.5 * mass * 16.0, 0.1 * 0.5 * mass * 16.0, "energy is half m v squared")
	assert_true(not h.blocked and h.damage > 0.0 and not h.killed and not e.dead, "hurt, alive: %s" % [h])
	assert_near(e.health, e.max_health - h.damage, 1e-4, "health")
	assert_near(h.normal.length(), 1.0, 1e-3, "unit normal")
	assert_true(h.class == "blunt" and h.side == "right" and h.by == "player" and h.at is Vector3 and h.part != "", "fields %s" % [h])
	assert_true(h.vel is Vector3 and e.body.parts[h.part_index].name == h.part, "velocity and part index %s" % [h])
	var more := club_hit(w, e, 4.0)
	assert_true(more.size() == 1 and more[0].killed and e.dead, "the second hit kills: %s" % [more])


func test_parts_take_damage_by_their_multiplier() -> void:
	var w := world(level([], [brawler(0, -1.4)]))
	var e := standing(w)
	var dmg := func(part: String) -> float: return w.damage_of(e, e.body.part(part), "blunt", 10.0, 1.0)
	assert_true(LullWorld.ENERGY_FULL > 0.0, "a reference energy for effects")
	assert_true(dmg.call("head") > dmg.call("chest") and dmg.call("chest") > dmg.call("forearm_r"), "head %s chest %s forearm %s" % [dmg.call("head"), dmg.call("chest"), dmg.call("forearm_r")])


func test_a_bullet_hit_is_half_its_round_mass_times_speed_squared() -> void:
	var w := world(level([], [brawler(0, -4)]))
	var e := standing(w)
	var gun: Dictionary = LullCatalog.shared().weapons.pistol.gun
	w.add_projectile(e.body.at("chest") + Vector3(0, 0, 3), Vector3(0, 0, -20), gun.r, "player", gun.round_mass)
	var ev := run(w, 0.3)
	var hits := ev.filter(func(x: Dictionary) -> bool: return x.kind == "hit")
	assert_true(hits.size() == 1 and hits[0].class == "bullet", "%s" % [hits])
	assert_near(hits[0].energy, 0.5 * gun.round_mass * 400.0, 0.05 * 0.5 * gun.round_mass * 400.0, "bullet energy")


# An overhand throw: the hand on a 0.65 m arm turns about the shoulder (and turns with it), speeding up over 0.15 s
# to `peak` m/s at the hand, then slowing to half of that before the grip lets go: release comes late, as it does.
func overhand(w: LullWorld, side: String, peak: float, scale: float) -> void:
	var shoulder := Vector3(0.2, 1.45, 0.1)
	var arm := 0.65
	var omega_peak := peak / arm
	var angle := deg_to_rad(-60.0)
	var omega := 0.0
	var t := 0.0
	while t < 0.21:
		omega = omega_peak * t / 0.15 if t < 0.15 else omega_peak * (1.0 - 0.5 * (t - 0.15) / 0.06)
		angle += omega * DT
		var b := Basis(Vector3.RIGHT, -angle)
		var hand := Transform3D(b, shoulder + b * Vector3(0, arm, 0))
		w.set_player(Transform3D(Basis.IDENTITY, HEAD), hand if side == "left" else far_hand(), hand if side == "right" else far_hand())
		w.step(DT * scale, DT)
		w.events.clear()
		t += DT
	w.release(side)


func test_an_overhand_throw_leaves_at_least_at_the_peak_hand_speed_whatever_the_clock() -> void:
	var speeds := []
	for scale in [1.0, 0.25, 0.0]:
		var w := world(level([], [], [], [{"id": "a", "trigger": {"on": "time", "t": 99.0}, "spawns": [gunner(0, -9)]}]))
		var brick := hold(w, "brick")
		overhand(w, "right", 9.0, scale)
		speeds.append(brick.vel.length())
		assert_true(brick.vel.length() >= 9.0, "scale %s: thrown at %.2f m/s" % [scale, brick.vel.length()])
	assert_near(speeds[1], speeds[0], 0.01 * speeds[0], "same at a quarter clock")
	assert_near(speeds[2], speeds[0], 0.01 * speeds[0], "same in frozen time")


func test_a_wrist_flick_throws_the_centre_of_mass_not_the_hand() -> void:
	var w := world(level([], [], [], [{"id": "a", "trigger": {"on": "time", "t": 99.0}, "spawns": [gunner(0, -9)]}]))
	w.throw_gain = 1.0
	var club := hold(w, "club")
	var at := Vector3(0.3, 1.0, -0.4)
	var omega := 15.0
	for k in 12:
		w.set_player(Transform3D(Basis.IDENTITY, HEAD), far_hand(), Transform3D(Basis(Vector3.RIGHT, -omega * DT * k), at))
		w.step(DT, DT)
	w.release("right")
	var lever: float = (w.hold_of(club) * LullWorld.centre_of_mass(club.def)).distance_to(Vector3.ZERO)
	assert_true(lever > 0.15, "the club's mass sits out along it: %s" % lever)
	assert_near(club.vel.length(), omega * lever, 0.05 * omega * lever, "speed of the centre of mass")


func test_a_spear_is_held_like_a_javelin_and_flies_point_first() -> void:
	var w := world(level([], [], [], [{"id": "a", "trigger": {"on": "time", "t": 99.0}, "spawns": [gunner(0, -9)]}]))
	var spear := hold(w, "spear")
	var hand: Transform3D = w.hands.right.pose
	var com: Vector3 = spear.xf * LullWorld.centre_of_mass(spear.def)
	var grip: Vector3 = spear.xf * LullGeom.vec3(spear.def.grip)
	assert_near(grip.distance_to(hand * LullWorld.PALM), 0.0, 1e-4, "the grip is in the palm")
	assert_near((com - grip).normalized().angle_to(-hand.basis.z), 0.0, 1e-3, "the mass, then the point, lie ahead along the hand")
	throw(w, Vector3(0.3, 0.6, -9.0), 0.12, 1.0)
	var worst := 0.0
	for i in 45:
		w.step(DT, DT)
		w.events.clear()
		if i > 9 and spear.state == "flying":
			worst = maxf(worst, (-spear.xf.basis.z).angle_to(spear.vel))
	assert_true(rad_to_deg(worst) < 5.0, "the nose follows the flight path, worst %.1f deg" % rad_to_deg(worst))


func test_a_thrown_spear_sticks_point_first_in_a_wall_and_in_an_enemy() -> void:
	var w := world(level([box("solid", [0, 0, -3], [3, 2.5, 0.3])], [], [], [{"id": "a", "trigger": {"on": "time", "t": 99.0}, "spawns": [gunner(0, -9)]}]))
	var spear := hold(w, "spear")
	throw(w, Vector3(0, 0.5, -9.0), 0.12, 1.0)
	run(w, 1.0)
	assert_true(spear.state == "stuck" and spear.xf.origin.z > -3.0, "in the wall: %s at %s" % [spear.state, spear.xf.origin])
	w = world(level([], [brawler(0, -3)]))
	var e := standing(w)
	spear = hold(w, "spear")
	throw(w, Vector3(-1.0, 0.5, -9.0), 0.12, 1.0)
	var ev := run(w, 1.0)
	var hits := ev.filter(func(x: Dictionary) -> bool: return x.kind == "hit")
	assert_true(not hits.is_empty() and hits[0].class == "point" and not hits[0].blocked, "stabbed: %s" % [hits])
	assert_true(spear.state == "stuck", "stuck in the body: %s" % spear.state)
	var b: LullBody = e.body
	var part: Dictionary = b.parts[hits[0].part_index]
	var gap: float = (spear.xf * LullGeom.vec3(spear.def.volumes[-1].b)).distance_to(Geometry3D.get_closest_point_to_segment(spear.xf * LullGeom.vec3(spear.def.volumes[-1].b), b.pos[part.a], b.pos[part.b]))
	assert_true(gap < part.r + 0.15, "the point stays in the part as it falls: %.2f m off" % gap)
