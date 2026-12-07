extends Testing

const Beatshot := preload("res://beatshot/beatshot.gd")
const Pistol := preload("res://beatshot/pistol.gd")
const MAPS := "res://beatshot/maps"
const BPM := 120.0
const BEAT_S := 0.5
const DT := 1.0 / 90.0
const HEAD := Vector3(0, 1.6, 0)
const GUN := Vector3(0.2, 1.3, 0)


func target(t: float, az: float, extra := {}) -> Dictionary:
	return {"t": t, "kind": "drone", "hand": "r", "az": az, "el": 5.0, "dist": 9.0, "tele": 2.0, "move": "in"}.merged(extra, true)


func world_with(events: Array, rail_m_per_beat := 0.0) -> BeatshotWorld:
	var w := BeatshotWorld.new()
	w.bolt_speed = 6.0
	w.rail_m_per_beat = rail_m_per_beat
	var beats := PackedFloat64Array()
	for i in 200:
		beats.append(i * BEAT_S)
	w.beats = beats
	w.new_game(events, BPM)
	return w


func run(w: BeatshotWorld, from: float, to: float, head := HEAD) -> float:
	var t := from
	while t < to:
		t += DT
		w.step(t, DT, head)
	return t


func aim_at(w: BeatshotWorld, id: int, from := GUN) -> Vector3:
	for th in w.targets():
		if th.id == id:
			return (th.pos - from).normalized()
	return Vector3.FORWARD


func test_targets_appear_on_their_move_and_land_on_the_beat() -> void:
	var land := BeatshotSim.polar(30.0, 5.0, 9.0)
	for move in ["in", "rise", "drop", "step-l", "step-r", "strafe-l", "strafe-r", "advance"]:
		var w := world_with([target(10.0, 30.0, {"move": move})])
		w.step(8.999, DT, HEAD)
		assert_true(w.targets().is_empty(), "%s: not shown before t - tele" % move)
		w.step(9.0, DT, HEAD)
		assert_true(w.targets()[0].pos.distance_to(land) > 0.8, "%s: starts away from its spot, at %s" % [move, w.targets()[0].pos])
		w.step(10.0, DT, HEAD)
		assert_true(w.targets()[0].pos.distance_to(land) < 1e-4 and w.targets()[0].landed, "%s: lands on time" % move)
		w.step(10.5, DT, HEAD)
		var moved: float = w.targets()[0].pos.distance_to(land)
		assert_true((moved > 0.4) == (move.begins_with("strafe") or move == "advance"), "%s: moved %.2f m after landing" % [move, moved])
	assert_true(BeatshotSim.polar(90.0, 0.0, 9.0).distance_to(Vector3(9, BeatshotSim.EYE, 0)) < 1e-4, "az 90 is +X")
	assert_true(BeatshotSim.polar(0.0, 45.0, 2.0).distance_to(Vector3(0, BeatshotSim.EYE + 2.0, -2)) < 1e-4, "az 0 is -Z, el up")


func test_a_step_target_waits_behind_its_cover() -> void:
	var w := world_with([target(10.0, 0.0, {"move": "step-r", "kind": "gunner", "el": -2.5, "shots": 1})])
	run(w, 8.9, 9.1)
	var th: Dictionary = w.targets()[0]
	assert_true(th.pos.distance_to(th.cover) < 0.05 and th.cover.x > 1.0, "hides at %s behind cover %s" % [th.pos, th.cover])


# On the rail the player glides forward at a constant speed: the level, so targets that stand still and obstacles,
# comes toward them at that speed, while every target is still where the map puts it, relative to the player, on its beat.
func test_the_rail_carries_the_player_past_the_level() -> void:
	var w := world_with([target(10.0, 0.0), {"t": 12.0, "kind": "bar", "y": 1.3}], 1.5)
	assert_near(w.rail, 3.0, 1e-9, "1.5 m a beat at 120 bpm")
	run(w, 8.9, 10.0)
	assert_true(w.targets()[0].pos.distance_to(BeatshotSim.polar(0.0, 5.0, 9.0)) < 0.05, "lands where the map says")
	var z0: float = w.targets()[0].pos.z
	run(w, 10.0, 10.5)
	assert_near(w.targets()[0].pos.z - z0, 1.5, 0.05, "a still target comes 1.5 m closer in half a second")
	assert_near(w.travel, 3.0 * 10.5, 0.05, "travel")
	var bar: Dictionary = w.things.filter(func(th: Dictionary) -> bool: return th.kind == "bar")[0]
	assert_near(bar.pos.z, -3.0 * 1.5, 0.05, "the bar arrives at the rail's speed")


func test_a_bullet_kills_on_the_pull_and_shows_on_arrival() -> void:
	var w := world_with([target(10.0, 30.0)])
	run(w, 8.9, 10.0)
	var id: int = w.targets()[0].id
	var r := w.shoot("r", GUN, aim_at(w, id), 10.0)
	assert_true(r.kill and r.points == 50, "on-beat kill %s" % [r])
	assert_true(w.targets().is_empty() and w.kills == 1, "gone at once, so a second bullet cannot take it")
	var shot: Dictionary = w.happened.filter(func(e: Dictionary) -> bool: return e.kind == "shot")[0]
	var kill: Dictionary = w.happened.filter(func(e: Dictionary) -> bool: return e.kind == "kill")[0]
	var flight: float = (shot.to - shot.from).length() / BeatshotSim.BULLET_SPEED
	assert_near(kill.at, 10.0 + flight, 1e-6, "kill shows when the bullet arrives")
	assert_true(flight > 0.08 and flight < 0.2, "flight %.3f s" % flight)


func test_either_gun_kills_unless_the_colour_challenge_is_on() -> void:
	for challenge in [false, true]:
		var w := world_with([target(10.0, 30.0)])
		w.hands_matter = challenge
		run(w, 8.9, 10.0)
		var r := w.shoot("l", GUN, aim_at(w, w.targets()[0].id), 10.0)
		assert_true(r.hit != challenge, "challenge %s: %s" % [challenge, r])


# Hand aim wobbles a degree or two; a target 10-20 m out is only 1-2 deg wide, so a shot within ASSIST_DEG of it hits.
func test_shots_a_little_off_still_hit_at_range() -> void:
	for dist in [10.0, 15.0, 20.0]:
		for off_deg in [0.0, 2.0, 6.0]:
			var w := world_with([target(10.0, 20.0, {"dist": dist})])
			run(w, 8.9, 10.0)
			var dir := aim_at(w, w.targets()[0].id).rotated(Vector3.UP, deg_to_rad(off_deg))
			var r := w.shoot("r", GUN, dir, 10.0)
			assert_true(r.hit == (off_deg < 5.0), "%.0f m, %.1f deg off: %s" % [dist, off_deg, r])


# The gun fires along pistol.ray of the hand's pose: aiming the drawn gun at a target hits it.
func test_the_pistols_ray_hits_what_it_points_at() -> void:
	for dist in [10.0, 20.0]:
		var w := world_with([target(10.0, -25.0, {"dist": dist})])
		run(w, 8.9, 10.0)
		var hand := Transform3D(Basis(), GUN).looking_at(w.targets()[0].pos, Vector3.UP)
		var ray: Array = Pistol.ray(hand)
		assert_true(w.shoot("r", ray[0], ray[1], 10.0).hit, "%.0f m" % dist)


func test_a_heavy_takes_two_bullets() -> void:
	var w := world_with([target(10.0, 0.0, {"kind": "heavy"})])
	run(w, 8.9, 10.0)
	var id: int = w.targets()[0].id
	assert_true(not w.shoot("r", GUN, aim_at(w, id), 10.0).kill, "first bullet")
	assert_true(w.shoot("r", GUN, aim_at(w, id), 10.5).kill, "second bullet")


func test_a_gunner_left_alive_fires_a_beat_after_landing() -> void:
	for dodge in [false, true]:
		var w := world_with([target(10.0, 0.0, {"kind": "gunner", "el": -2.5, "shots": 1})])
		var t := run(w, 8.9, 10.4)
		assert_true(w.bolts.is_empty(), "no bolt before its beat")
		t = run(w, t, 10.5)
		assert_true(w.bolts.size() == 1, "fires on the beat after landing")
		run(w, t, 13.0, HEAD + (Vector3(0.45, 0, 0) if dodge else Vector3.ZERO))
		assert_true(w.dodged == int(dodge), "dodge %s: dodged %d" % [dodge, w.dodged])
		assert_true(w.health == BeatshotWorld.START_HEALTH - 1 - int(not dodge), "dodge %s: health %d (it escapes too)" % [dodge, w.health])


func test_an_escape_costs_health_and_the_combo() -> void:
	var w := world_with([target(10.0, 0.0)])
	w.streak = 5
	run(w, 8.9, 10.0 + BeatshotWorld.LINGER_BEATS * BEAT_S + DT)
	assert_true(w.escaped == 1 and w.streak == 0 and w.health == BeatshotWorld.START_HEALTH - 1, "escaped %d streak %d" % [w.escaped, w.streak])


func test_walls_need_a_lean_and_bars_a_duck() -> void:
	for lean in [-0.35, 0.35]:
		var w := world_with([{"t": 10.0, "kind": "wall", "side": "l"}])
		run(w, 9.0, 10.1, HEAD + Vector3(lean, 0, 0))
		assert_true((w.health < BeatshotWorld.START_HEALTH) == (lean < 0.0), "lean %.2f health %d" % [lean, w.health])
	for head_y in [1.6, 1.1]:
		var bar := world_with([{"t": 10.0, "kind": "bar", "y": 1.3}])
		run(bar, 5.0, 10.1, Vector3(0, head_y, 0))
		assert_true((bar.health < BeatshotWorld.START_HEALTH) == (head_y > 1.3), "head at %.1f: health %d" % [head_y, bar.health])


# A shot is judged against the beat its target lands on (a heavy's second bullet: the beat after), not any beat, so
# firing a beat early scores like a miss of the timing.
func test_a_shot_scores_by_its_targets_own_beat() -> void:
	var cases := [[9.5, 10, "early"], [9.93, 25, "early"], [9.96, 50, "on"], [10.05, 50, "on"], [10.1, 25, "late"], [10.3, 10, "late"]]
	for c in cases:
		var w := world_with([target(10.0, 30.0, {"tele": 3.0})])
		run(w, 8.4, c[0])
		var r := w.shoot("r", GUN, aim_at(w, w.targets()[0].id), c[0])
		var kill: Dictionary = w.happened.filter(func(e: Dictionary) -> bool: return e.kind == "kill")[0]
		assert_true(r.points == c[1] and r.timing == c[2] and kill.timing == c[2] and w.last_timing.begins_with(c[2]), "at %.2f: %s" % [c[0], r])
		assert_near(kill.offset, c[0] - 10.0, 1e-9, "signed offset")
	var heavy := world_with([target(10.0, 0.0, {"kind": "heavy"})])
	run(heavy, 8.9, 10.0)
	var id: int = heavy.targets()[0].id
	var first := heavy.shoot("r", GUN, aim_at(heavy, id), 10.0)
	var second := heavy.shoot("r", GUN, aim_at(heavy, id), 10.0 + BEAT_S)
	assert_true(first.timing == "on" and second.points == 50, "heavy: %s then %s" % [first, second])


# A player who fires the right gun at every target as it lands, ducks bars and leans from walls clears every
# committed map without a scratch: telegraphs, landing times, hands and obstacles agree between map and game.
func test_a_perfect_player_clears_every_committed_map() -> void:
	var files := Array(DirAccess.get_files_at(MAPS)).filter(func(f: String) -> bool: return f.ends_with(".json"))
	assert_true(files.size() >= 3, "maps %s" % [files])
	for f: String in files:
		var map: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(MAPS.path_join(f)))
		assert_true(map.format == "beatshot/3", "%s: format %s" % [f, map.get("format")])
		var w := world_with([], 1.5)
		w.new_game(map.events, map.bpm)
		var events: Array = map.events
		var due := events.filter(func(e: Dictionary) -> bool: return e.kind in BeatshotWorld.TARGETS)
		var end: float = events.back().t + 3.0
		var t := 0.0
		var k := 0
		while t < end:
			t += DT
			var head := HEAD
			for th in w.things:
				if th.kind == "bar" and absf(th.t - t) < 0.3:
					head = Vector3(0, 1.0, 0)
				if th.kind == "wall" and absf(th.t - t) < 0.3:
					head = Vector3(0.4 if th.side == "l" else -0.4, 1.6, 0)
			w.step(t, DT, head)
			while k < due.size() and due[k].t <= t:
				var e: Dictionary = due[k]
				for th in w.targets():
					if th.t == e.t and th.hand == e.hand and absf(th.az - e.az) < 1e-3:
						w.shoot(e.hand, Vector3(0, 1.3, 0), (th.pos - Vector3(0, 1.3, 0)).normalized(), t)
						if th.alive:
							w.shoot(e.hand, Vector3(0, 1.3, 0), (th.pos - Vector3(0, 1.3, 0)).normalized(), t)
				k += 1
		assert_true(w.kills == due.size() and w.health == BeatshotWorld.START_HEALTH,
				"%s: %d/%d kills, health %d, escaped %d" % [f, w.kills, due.size(), w.health, w.escaped])


# The results board's numbers: a scripted song shot on, on, early and late, with the last target let go.
func test_a_song_tallies_its_timings_misses_and_best_combo() -> void:
	var w := world_with([target(10.0, -60.0), target(11.0, -30.0), target(12.0, 0.0), target(13.0, 30.0), target(14.0, 60.0)])
	var t := 8.0
	for shot in [[10.0, 10.0], [11.0, 11.0], [11.9, 12.0], [13.1, 13.0]]:
		t = run(w, t, shot[0])
		var th: Dictionary = w.targets().filter(func(x: Dictionary) -> bool: return x.t == shot[1])[0]
		w.shoot("r", GUN, aim_at(w, th.id), shot[0])
	run(w, t, 16.0)
	var r := w.tally()
	assert_true(r.timings == {"on": 2, "early": 1, "late": 1} and r.misses == 1 and r.max_combo == 2 and r.score == w.score, "%s" % [r])


class FakeView extends Node3D:
	var events: Array = []
	var times: Array = []

	func on_event(e: Dictionary) -> void:
		events.append(e)

	func sync(_pulse: float, t: float, _delta: float) -> void:
		times.append(t)


# Shots before play, after it or between songs still reach the view, and the view's clock keeps running so the
# bullet flies and the hit or miss shows.
func test_a_shot_with_no_song_playing_still_shows() -> void:
	var app: Node = Beatshot.new()
	var view := FakeView.new()
	app.view = view
	app.tick(0.1)
	var r: Dictionary = app.fire("r", GUN, Vector3.FORWARD)
	for i in 8:
		app.tick(0.1)
	var shots := view.events.filter(func(e: Dictionary) -> bool: return e.kind == "shot")
	assert_true(not r.hit and shots.size() == 1, "the miss reaches the view: %s" % [view.events])
	assert_true(view.times.back() > shots[0].arrive, "the clock runs past the bullet's arrival: %s, arrives %.2f" % [view.times, shots[0].arrive])
	view.free()
	app.free()


func test_schema_defaults_are_values_the_page_can_set() -> void:
	for e: Dictionary in Beatshot.schema().filter(func(e: Dictionary) -> bool: return e.type != "action"):
		assert_true(Settings.coerce(e, e.default) == e.default, "%s default %s" % [e.key, e.default])
	var song: Dictionary = Beatshot.schema().filter(func(e: Dictionary) -> bool: return e.key == "song")[0]
	assert_true(song.default in song.options, "the default song has a map: %s" % [song.options])
	assert_true(SongMaps.file("groove-120", "hard", DirAccess.get_files_at(MAPS)) == "groove-120.hard.json", "difficulty picks the file")


# By default a song is a workout to the end: letting every target through never ends it early.
func test_by_default_a_song_never_fails() -> void:
	var w := world_with(range(BeatshotWorld.START_HEALTH * 2).map(func(i: int) -> Dictionary: return target(4.0 + i, 0.0)))
	w.practice = Settings.new(Beatshot.schema(), "").values.no_fail
	run(w, 0.0, 6.0 + BeatshotWorld.START_HEALTH * 2)
	assert_true(not w.over() and w.escaped == BeatshotWorld.START_HEALTH * 2, "over %s, escaped %d" % [w.over(), w.escaped])


# At game over the field empties, so no drone or gunner is left standing on the prompt and the results.
func test_game_over_clears_the_field() -> void:
	var w := world_with(range(BeatshotWorld.START_HEALTH + 4).map(func(i: int) -> Dictionary: return target(4.0 + i * 0.5, 0.0)))
	run(w, 0.0, 12.0)
	assert_true(w.over() and w.things.is_empty() and w.bolts.is_empty(), "over %s, %d things" % [w.over(), w.things.size()])
