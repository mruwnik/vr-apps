extends Testing

const MAPS := "res://weave/maps"
const BPM := 120.0
const BEAT_S := 0.5
const DT := 1.0 / 90.0
const STANCE := Vector3(0, 1.7, 0)
const GUN := Vector3(0.2, 1.4, -0.3)


func sentry(t: float, aims: Array, extra := {}) -> Dictionary:
	var shots := []
	for k in aims.size():
		shots.append({"t": t + k * BEAT_S, "at": t + k * BEAT_S + 2.0, "aim": aims[k]})
	return {"t": t, "kind": "sentry", "az": 20.0, "el": 5.0, "dist": 9.0, "tele": 2.0, "shots": shots}.merged(extra, true)


func world_with(events: Array, rail := 0.0) -> WeaveWorld:
	var w := WeaveWorld.new()
	w.rail_m_per_beat = rail
	var beats := PackedFloat64Array()
	for i in 400:
		beats.append(i * BEAT_S)
	w.beats = beats
	w.new_game(events, BPM, STANCE)
	return w


# Steps the world to `to`; `head` maps song time to the head position.
func run(w: WeaveWorld, from: float, to: float, head: Callable = func(_t: float) -> Vector3: return STANCE) -> void:
	var t := from
	while t < to - 1e-9:
		t += DT
		w.step(t, DT, head.call(t))


func events_of(w: WeaveWorld, kind: String) -> Array:
	return w.happened.filter(func(e: Dictionary) -> bool: return e.kind == kind)


func test_an_enemy_flies_in_lands_on_its_beat_and_holds_with_the_player() -> void:
	var w := world_with([sentry(10.0, [[0, 0]])], 1.0)
	run(w, 7.0, 8.99)
	assert_true(w.enemies().is_empty(), "not up before t - tele")
	run(w, 8.99, 9.05)
	var land := STANCE + WeaveSim.polar(20.0, 5.0, 9.0)
	assert_true(w.enemies()[0].pos.distance_to(land) > 3.0, "starts far from its spot: %s" % w.enemies()[0].pos)
	run(w, 9.05, 10.01)
	assert_true(w.enemies()[0].pos.distance_to(land) < 1e-3, "lands on its beat: %s" % w.enemies()[0].pos)
	run(w, 10.0, 11.0)
	assert_true(w.enemies()[0].pos.distance_to(land) < 1e-3, "rides along with the player on the rail")


# A bullet flies straight from its enemy to the aim point in the stance's head plane, getting there on its beat,
# and is fired only while its enemy is up.
func test_a_bullet_crosses_the_head_plane_at_its_aim_on_its_beat() -> void:
	var w := world_with([sentry(10.0, [[0.3, -0.1]])])
	run(w, 7.0, 9.99)
	assert_true(w.bullets.is_empty(), "not before its beat")
	run(w, 9.99, 10.01)
	assert_true(w.bullets.size() == 1 and events_of(w, "fire").size() == 1, "fired on the beat")
	run(w, 10.01, 12.0)
	var b: Dictionary = w.bullets[0]
	assert_true(w.bullet_pos(b, 12.0).distance_to(STANCE + Vector3(0.3, -0.1, 0)) < 1e-4, "at its aim on its beat: %s" % w.bullet_pos(b, 12.0))
	assert_true(b.pos.distance_to(STANCE + Vector3(0.3, -0.1, 0)) < 0.1, "and the world has it there: %s" % b.pos)
	var speed: float = (b.to - b.from).length() / 2.0
	assert_true(speed > 3.0 and speed < 6.0, "readable speed %.1f m/s" % speed)


func test_a_bullet_hits_a_head_that_stays_and_misses_one_that_leans() -> void:
	for lean in [0.0, 0.1, 0.3]:
		var w := world_with([sentry(10.0, [[0, 0]])])
		run(w, 7.0, 13.0, func(t: float) -> Vector3: return STANCE + Vector3(lean if t > 11.0 else 0.0, 0, 0))
		var hurt := events_of(w, "hurt").size()
		assert_true((hurt == 1) == (lean < WeaveSim.HEAD_R + WeaveSim.BULLET_R), "lean %.1f: hurt %d" % [lean, hurt])
		assert_true(events_of(w, "dodge").size() == 1 - hurt, "lean %.1f: a miss is a dodge" % lean)


# The checker in tools/weaveflow.py tests the head in the stance's head plane against the bullet's line; the game
# sweeps the bullet past the moving head. They agree on bullets from the side.
func test_a_slanted_bullet_hits_a_head_beside_its_aim() -> void:
	for c in [[0.0, false], [60.0, true]]:
		var w := world_with([sentry(10.0, [[-0.25, 0.0]], {"az": c[0]})])
		run(w, 7.0, 13.0)
		assert_true((events_of(w, "hurt").size() == 1) == c[1], "az %.0f" % c[0])


func test_bars_and_walls_hit_a_head_that_does_not_duck_or_lean() -> void:
	var cases := [
		[{"t": 10.0, "kind": "bar", "y": -0.2}, Vector3.ZERO, true], [{"t": 10.0, "kind": "bar", "y": -0.2}, Vector3(0, -0.4, 0), false],
		[{"t": 10.0, "kind": "wall", "side": "l", "x": 0.1}, Vector3(0.1, 0, 0), true], [{"t": 10.0, "kind": "wall", "side": "l", "x": 0.1}, Vector3(0.25, 0, 0), false],
		[{"t": 10.0, "kind": "wall", "side": "r", "x": -0.1}, Vector3(-0.25, 0, 0), false],
	]
	for rail in [0.0, 1.5]:
		for c in cases:
			var w := world_with([c[0]], rail)
			run(w, 5.0, 11.0, func(_t: float) -> Vector3: return STANCE + c[1])
			assert_true((events_of(w, "hurt").size() == 1) == c[2], "rail %.1f %s at %s" % [rail, c[0], c[1]])


func test_shooting_an_enemy_scores_on_the_nearest_beat_and_builds_the_combo() -> void:
	var wisp := {"kind": "wisp", "shots": []}
	var w := world_with([sentry(11.5, [], wisp), sentry(11.75, [], wisp.merged({"az": -20.0})), sentry(12.0, [], wisp.merged({"az": 0.0}))])
	run(w, 7.0, 12.0)
	var points := []
	for target in w.enemies():
		var r := w.shoot("r", GUN, (target.pos - GUN).normalized(), 12.0 + 0.01 * points.size())
		points.append([r.points, r.mult])
	assert_true(points == [[50, 1], [50, 2], [50, 2]], "%s" % [points])
	assert_true(w.score == 50 + 100 + 100 and w.kills == 3, "score %d" % w.score)
	var r := w.shoot("r", GUN, Vector3.UP, 12.2)
	assert_true(not r.hit and w.streak == 0, "a miss breaks the streak")
	assert_near(w.accuracy(), 0.75, 1e-6, "accuracy")


# The results board's numbers: a scripted song shot on, on, early and late, with the last enemy let go.
func test_a_song_tallies_its_timings_misses_and_best_combo() -> void:
	var w := world_with([-40.0, -20.0, 0.0, 20.0, 40.0].map(func(az: float) -> Dictionary: return sentry(10.0 + (az + 40.0) / 20.0, [], {"kind": "wisp", "az": az})))
	var t := 7.0
	for shot in [[10.0, 10.0], [11.02, 11.0], [11.9, 12.0], [13.1, 13.0]]:
		run(w, t, shot[0])
		t = shot[0]
		var e: Dictionary = w.enemies().filter(func(x: Dictionary) -> bool: return x.t == shot[1])[0]
		w.shoot("r", GUN, (e.pos - GUN).normalized(), t)
	run(w, t, 17.0)
	var r := w.tally()
	assert_true(r.timings == {"on": 2, "early": 1, "late": 1} and r.misses == 1 and r.max_combo == 2 and r.score == w.score, "%s" % [r])
	assert_true(r.note == "dodged %d · hit %d times · shots on target %d%%" % [w.dodged, w.hurts, roundi(w.accuracy() * 100.0)], r.note)


func test_a_brute_takes_two_bullets() -> void:
	var w := world_with([sentry(10.0, [[0, 0], [0, 0]], {"kind": "brute"})])
	run(w, 7.0, 10.0)
	var at: Vector3 = w.enemies()[0].pos
	assert_true(not w.shoot("r", GUN, (at - GUN).normalized(), 10.0).kill, "first bullet cracks it")
	assert_true(w.shoot("l", GUN, (at - GUN).normalized(), 10.2).kill, "second kills it; its bullet just out of the muzzle is not in the way")


# Killing an enemy stops the bullets it had yet to fire; the ones in the air keep coming, and can be shot down.
func test_a_dead_enemy_stops_firing_and_bullets_can_be_shot_out_of_the_air() -> void:
	var w := world_with([sentry(10.0, [[0, 0], [0.3, 0]])])
	run(w, 7.0, 10.2)
	w.shoot("r", GUN, (w.enemies()[0].pos - GUN).normalized(), 10.2)
	run(w, 10.2, 11.0)
	assert_true(w.bullets.size() == 1, "one bullet in the air, the second never fired: %d" % w.bullets.size())
	var b: Dictionary = w.bullets[0]
	var r := w.shoot("l", GUN, (b.pos - GUN).normalized(), 11.0)
	assert_true(r.hit and r.get("bullet", false) and w.bullets.is_empty(), "shot down: %s" % [r])
	run(w, 11.0, 13.0)
	assert_true(events_of(w, "hurt").is_empty(), "and it hurts no one")


func test_hits_cost_a_shield_chunk_that_regenerates_and_no_fail_keeps_the_run_going() -> void:
	for no_fail in [false, true]:
		var aims := []
		for k in WeaveWorld.SHIELD:
			aims.append([0, 0])
		var w := world_with([sentry(10.0, aims, {"kind": "brute"})])
		w.no_fail = no_fail
		run(w, 7.0, 12.2)
		assert_true(w.shield == WeaveWorld.SHIELD - 1, "one chunk: %d" % w.shield)
		run(w, 12.2, 12.0 + WeaveWorld.SHIELD * BEAT_S + 0.1)
		assert_true(w.over() != no_fail, "no_fail %s: over %s" % [no_fail, w.over()])
		var e := world_with([sentry(10.0, [[0, 0]])])
		run(e, 7.0, 12.5)
		run(e, 12.5, 12.5 + WeaveWorld.REGEN_S + 0.1)
		assert_true(e.shield == WeaveWorld.SHIELD, "regenerates: %d" % e.shield)


# An enemy left alive leaves after its last bullet: that breaks the streak and costs nothing else.
func test_an_enemy_that_gets_away_costs_only_the_streak() -> void:
	var w := world_with([sentry(10.0, [[0.5, 0]])])
	w.streak = 4
	run(w, 7.0, 16.0)
	assert_true(w.enemies().is_empty() and w.escaped == 1 and w.streak == 0 and w.shield == WeaveWorld.SHIELD, "escaped %d" % w.escaped)


# A player who stands where tools/weavemap.py's dance puts them (any head position the checker finds safe would do)
# never gets hit: the game and the checker agree on every committed map. The dance is replayed here from the map's
# threats: at each threat the head goes to the nearest safe spot on a grid, as fast as a human can.
func test_a_perfect_dodger_clears_every_committed_map() -> void:
	var files := Array(DirAccess.get_files_at(MAPS)).filter(func(f: String) -> bool: return f.ends_with(".json"))
	assert_true(files.size() >= 3, "maps %s" % [files])
	for f: String in files:
		var map: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(MAPS.path_join(f)))
		assert_true(map.format == WeaveWorld.FORMAT, "%s: format %s" % [f, map.get("format")])
		var w := world_with(map.events)
		var dodger := WeaveDodger.new(map.events, 60.0 / map.bpm)
		run(w, 0.0, map.events.back().t + 5.0, func(t: float) -> Vector3: return STANCE + dodger.head(t))
		assert_true(events_of(w, "hurt").is_empty() and w.shield == WeaveWorld.SHIELD, "%s: hurt %s" % [f, events_of(w, "hurt").slice(0, 3)])
