extends Testing

const DT := 1.0 / 90.0
const ACROSS := Basis(Vector3.UP, PI / 2.0)
const APP := preload("res://ghosts/ghosts.gd")
const SAVED := "user://test_ghosts.json"


func blank() -> GhostWorld:
	var w := GhostWorld.new()
	w.auto = false
	w.ghosts = []
	return w


func run(w: GhostWorld, seconds: float, club := {}) -> void:
	for i in int(round(seconds / DT)):
		w.step(DT, club)


# A club whose head centre moves from `a` to `b` in one frame, its axis along x when `across`.
func club(a: Vector3, b: Vector3, across := false) -> Dictionary:
	var basis := ACROSS if across else Basis.IDENTITY
	return {"from": Transform3D(basis, a), "to": Transform3D(basis, b), "vel": (b - a) / DT}


func melee_ghost(w: GhostWorld, phase: String) -> Dictionary:
	var g := w.add_ghost(Vector3(0.0, 0.0, -GhostWorld.STOP_M), phase)
	g.fire_in = INF
	g.kind = "head"
	g.strike = GhostSim.strike_path(w.player, "head", g.pos)
	return g


func head_hook(w: GhostWorld, speed: float, y_off := 0.0) -> Dictionary:
	var at := w.player + Vector3(-0.1, y_off, -0.5)
	return club(at, at + Vector3(speed * DT, 0.0, 0.0))


func test_parry_window_is_20_cm_around_the_path_and_needs_2_ms() -> void:
	var path := GhostSim.strike_path(Vector3(0.0, 1.5, 0.0), "head", Vector3(0.0, 0.0, -1.2))
	assert_near(path[0].z, -GhostSim.STANDOFF_M, 1e-5, "path in front of the target")
	assert_near(path[0].distance_to(path[1]), GhostSim.ARC_M, 1e-5, "arc length")
	for case in [[0.0, 3.0, true], [0.15, 3.0, true], [0.25, 3.0, false], [0.0, 1.5, false]]:
		var along := Vector3(case[1] * DT, 0.0, 0.0)
		var head := (path[0] + path[1]) / 2.0 + Vector3(-0.1, case[0], 0.0)
		var swing := club(head, head + along)
		assert_true(GhostSim.parries(swing, path[0], path[1]) == case[2], "offset %s speed %s" % [case[0], case[1]])


func test_parry_during_the_swing_exposes_the_core_and_costs_nothing() -> void:
	var w := blank()
	var g := melee_ghost(w, "swing")
	w.step(DT, head_hook(w, 3.0))
	assert_true(g.phase == "reel", "phase %s" % g.phase)
	assert_true(w.health == GhostWorld.START_HEALTH, "health %d" % w.health)
	run(w, GhostWorld.REEL_S + 0.05)
	assert_true(g.phase == "idle", "never recovered: %s" % g.phase)


func test_club_on_the_path_before_the_swing_is_no_parry() -> void:
	var w := blank()
	var g := melee_ghost(w, "telegraph")
	w.step(DT, head_hook(w, 3.0))
	assert_true(g.phase == "telegraph", "phase %s" % g.phase)


func test_unparried_strike_costs_one_health() -> void:
	var w := blank()
	melee_ghost(w, "swing")
	run(w, GhostWorld.SWING_S - 0.02)
	assert_true(w.health == GhostWorld.START_HEALTH, "hit early")
	run(w, 0.04)
	assert_true(w.health == GhostWorld.START_HEALTH - 1, "health %d" % w.health)


func test_practice_never_loses_and_zero_health_ends_a_real_game() -> void:
	var practice := blank()
	practice.set_max_health(0)
	melee_ghost(practice, "swing")
	run(practice, GhostWorld.SWING_S + 0.05)
	assert_true(practice.health == 0 and not practice.over(), "practice lost health or ended")
	var w := blank()
	w.health = 1
	melee_ghost(w, "swing")
	run(w, GhostWorld.SWING_S + 0.05)
	assert_true(w.over(), "dead player not over")
	assert_true(w.ghosts.is_empty(), "the ghosts go at the end, clear of the prompt: %d" % w.ghosts.size())
	var score := w.score
	w.add_missile(Vector3(0.0, 1.5, -0.1), Vector3(0.0, 0.0, 8.0))
	run(w, 0.5)
	assert_true(w.health == 0 and w.score == score, "world kept running after the end")
	w.new_game()
	assert_true(w.health == GhostWorld.START_HEALTH and not w.over(), "new game did not restore health")


# A timed round never ends early: running out of health costs KNOCKDOWN_POINTS and fills it again; time ends it.
func test_a_timed_round_trades_a_knockdown_for_points_and_ends_on_time() -> void:
	var w := blank()
	w.round_s = 60.0
	w.score = 500
	w.health = 1
	melee_ghost(w, "swing")
	run(w, GhostWorld.SWING_S + 0.05)
	assert_true(not w.over() and w.health == w.max_health, "knocked down, not out: health %d" % w.health)
	assert_true(w.score == 500 - GhostWorld.KNOCKDOWN_POINTS and w.tally.get("knockdown", 0) == 1, "it costs points: %d" % w.score)
	w.health = 1
	w.score = 10
	w.hurt()
	assert_true(w.score == 0, "never below zero: %d" % w.score)
	run(w, 60.0 - w.elapsed - 0.1)
	assert_true(not w.over(), "still on at %.1f s" % w.elapsed)
	run(w, 0.2)
	assert_true(w.over() and w.ghosts.is_empty(), "over on time, ghosts gone: %d" % w.ghosts.size())


func test_core_is_only_vulnerable_while_exposed_and_fast() -> void:
	var core := Vector3(0.0, GhostSim.CORE_Y, -GhostWorld.STOP_M)
	for case in [["idle", 5.0, false], ["telegraph", 5.0, false], ["reel", 5.0, true], ["reel", 3.0, false]]:
		var w := blank()
		var g := melee_ghost(w, case[0])
		var step := Vector3(case[1] * DT, 0.0, 0.0)
		w.step(DT, club(core - step / 2.0, core + step / 2.0))
		assert_true(g.gone == case[2], "phase %s at %s m/s: banished %s" % [case[0], case[1], g.gone])
		assert_true((w.score == GhostWorld.CORE_POINTS) == case[2], "score %d" % w.score)
		assert_true(w.events.any(func(e: Dictionary) -> bool: return e.kind == "pass") != case[2], "haptic events %s" % [w.events])


func test_reflection_sends_the_missile_back_faster() -> void:
	var out := GhostSim.reflect(Vector3(0.0, 0.0, 8.0), Vector3(0.0, 0.0, -5.0), Vector3.FORWARD)
	assert_near(out.z, -5.0 - GhostSim.RESTITUTION * 13.0, 1e-5, "returned speed")
	var sliding := GhostSim.reflect(Vector3.ZERO, Vector3.UP * 5.0, Vector3.FORWARD)
	assert_near(sliding.length(), 0.0, 1e-5, "sliding contact gave an impulse")


func test_a_25_ms_club_cannot_tunnel_through_a_missile() -> void:
	var w := blank()
	var m := w.add_missile(Vector3(0.0, 1.2, -0.46), Vector3(0.0, 0.0, 8.0))
	var swing := club(Vector3(0.0, 1.2, -0.30), Vector3(0.0, 1.2, -0.30 - 25.0 * DT), true)
	var end := GhostSim.head_ends(swing.to)
	var overlap: float = Vector3(0.0, 1.2, -0.46 + 8.0 * DT).distance_to(end[0])
	assert_true(overlap > GhostSim.CLUB_R + GhostSim.MISSILE_R, "frame end overlaps, test proves nothing")
	w.step(DT, swing)
	assert_true(m.reflected and m.vel.z < 0.0, "missile %s" % [m])


func test_whacked_missile_banishes_an_unexposed_ghost_for_50() -> void:
	var w := blank()
	var g := w.add_ghost(Vector3(0.0, 0.0, -5.0))
	g.fire_in = INF
	var m := w.add_missile(Vector3(0.0, 1.2, -0.55), Vector3(0.0, 0.0, 8.0))
	w.step(DT, club(Vector3(0.0, 1.2, -0.4), Vector3(0.0, 1.2, -0.4 - 5.0 * DT), true))
	assert_true(m.reflected, "missile not whacked")
	run(w, 0.5)
	assert_true(w.ghosts.is_empty() and w.score == GhostWorld.WHACK_POINTS, "ghosts %d score %d" % [w.ghosts.size(), w.score])


func test_slow_club_does_not_whack_and_missile_hurts() -> void:
	var w := blank()
	var m := w.add_missile(Vector3(0.0, 1.5, -0.8), Vector3(0.0, 0.0, 8.0))
	run(w, 0.3, club(Vector3(0.0, 1.5, -0.4), Vector3(0.0, 1.5, -0.4 - 2.0 * DT), true))
	assert_true(not m.reflected and m.gone and w.health == GhostWorld.START_HEALTH - 1, "health %d" % w.health)


func test_dodged_missile_scores_five_when_it_passes() -> void:
	var w := blank()
	w.add_missile(Vector3(1.0, 1.5, -2.0), Vector3(0.0, 0.0, 8.0))
	run(w, 0.8)
	assert_true(w.health == GhostWorld.START_HEALTH and w.score == GhostWorld.DODGE_POINTS and w.missiles.is_empty(), "health %d score %d" % [w.health, w.score])


func test_waves_grow_and_speed_up() -> void:
	assert_true([1, 2, 3, 4, 5, 6, 7].map(GhostSim.ghost_count) == [1, 2, 3, 4, 5, 6, 6], "counts")
	assert_near(GhostSim.missile_speed(8.0, 4), 11.0, 1e-6, "+1 m/s per wave")
	assert_true(GhostSim.telegraph_s(0.6, 5) < GhostSim.telegraph_s(0.6, 1), "strikes not faster")
	assert_true(GhostSim.telegraph_s(0.3, 30) >= GhostSim.MIN_TELEGRAPH_S, "unreactable telegraph")


# A new game eases in: over its first RAMP_S, strikes telegraph up to twice as long, wisps fly up to 40% slower and
# come up to twice as far apart.
func test_a_game_eases_in_over_its_first_seconds() -> void:
	for c in [[0.0, 1.0], [GhostWorld.RAMP_S / 2.0, 0.5], [GhostWorld.RAMP_S, 0.0], [GhostWorld.RAMP_S * 3.0, 0.0]]:
		var w := blank()
		w.elapsed = c[0]
		var k: float = c[1]
		assert_near(w.telegraph(), GhostSim.telegraph_s(w.telegraph_base, 1) * (1.0 + k), 1e-6, "telegraph at %.0f s" % c[0])
		assert_near(w.wisp_speed(), GhostSim.missile_speed(w.missile_base, 1) * (1.0 - 0.4 * k), 1e-6, "wisp speed at %.0f s" % c[0])
		assert_near(w.fire_gap(0.5), lerpf(GhostWorld.FIRE_S[0], GhostWorld.FIRE_S[1], 0.5) * (1.0 + k), 1e-6, "wisp spacing at %.0f s" % c[0])


# Health comes back one point every REGEN_S without a hit, up to the most; a hit restarts the wait.
func test_health_comes_back_slowly_between_hits() -> void:
	var w := blank()
	w.health = 5
	run(w, GhostWorld.REGEN_S - 0.1)
	assert_true(w.health == 5, "too soon: %d" % w.health)
	run(w, 0.2)
	assert_true(w.health == 6, "one back: %d" % w.health)
	w.hurt()
	run(w, GhostWorld.REGEN_S - 0.1)
	assert_true(w.health == 5, "a hit restarts the wait: %d" % w.health)
	w.health = GhostWorld.START_HEALTH
	run(w, GhostWorld.REGEN_S * 2.0)
	assert_true(w.health == GhostWorld.START_HEALTH, "never past the most: %d" % w.health)


func test_clearing_a_wave_spawns_the_next_one_after_a_gap() -> void:
	var w := GhostWorld.new()
	assert_true(w.ghosts.size() == 1 and w.wave == 1, "first wave")
	w.ghosts = []
	run(w, GhostWorld.WAVE_GAP_S - 0.1)
	assert_true(w.wave == 1 and w.ghosts.is_empty(), "no gap")
	run(w, 0.2)
	assert_true(w.wave == 2 and w.ghosts.size() == 2, "wave %d ghosts %d" % [w.wave, w.ghosts.size()])


func test_a_saved_game_setup_loads_into_the_schema() -> void:
	var saved := {"hand": "left", "haptics": false, "health": 3, "missile_speed": 12.0, "telegraph": 0.4, "round": "endless"}
	FileAccess.open(SAVED, FileAccess.WRITE).store_string(JSON.stringify(saved))
	var values := Settings.new(APP.SCHEMA, SAVED).values
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVED))
	assert_true(values == saved, "loaded %s" % values)


# The arm hangs, rises to a wind-up beside the start of the strike during the telegraph, then the hand sweeps the
# strike path itself, so where the arm is drawn is where the parry has to meet it.
func test_arm_winds_up_through_the_telegraph_and_sweeps_the_strike_path() -> void:
	var w := blank()
	var g := melee_ghost(w, "telegraph")
	var tele := 0.6
	var hung := GhostView.arm_pose(g, tele)
	g.t = tele
	var up := GhostView.arm_pose(g, tele)
	assert_true(hung.hand.y < hung.shoulder.y - 0.3, "arm hangs at the start of the telegraph")
	assert_true(up.hand.y > hung.hand.y + 0.4, "arm raised by the end of the telegraph")
	assert_true(up.hand.distance_to(g.strike[0]) < up.hand.distance_to(g.strike[1]), "wound up on the strike's starting side")
	assert_true(up.heat > hung.heat, "hand heats up through the telegraph")
	g.phase = "swing"
	g.t = GhostWorld.SWING_S / 2.0
	var mid := GhostView.arm_pose(g, tele)
	assert_near(mid.heat, 1.0, 1e-6, "parry window: hand at full heat")
	assert_true(mid.hand.distance_to((g.strike[0] + g.strike[1]) / 2.0) < GhostSim.PARRY_M, "mid-swing the hand is on the path")
	g.t = GhostWorld.SWING_S
	assert_true(GhostView.arm_pose(g, tele).hand.distance_to(g.strike[1]) < 0.01, "swing ends at the strike's end")


func test_strike_outcome_from_the_phase_change() -> void:
	for case in [["swing", "reel", "parry"], ["swing", "idle", "hit"], ["telegraph", "swing", ""], ["idle", "telegraph", ""]]:
		assert_true(GhostView.strike_outcome(case[0], case[1]) == case[2], "%s -> %s" % [case[0], case[1]])
