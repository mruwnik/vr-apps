extends Testing

const DT := 1.0 / 90.0
const HEAD := Vector3(0, 1.6, 0)
const REST := {"left": Vector3(-0.25, 1.1, -0.2), "right": Vector3(0.25, 1.1, -0.2)}
const SIDES := ["left", "right"]


# A scripted climber: body-frame head and hands, grips, fed to the sim every tick.
class Climber:
	var sim: IcefallSim
	var dt := DT
	var head := HEAD
	var hands := {"left": Transform3D(Basis.IDENTITY, REST.left), "right": Transform3D(Basis.IDENTITY, REST.right)}
	var hold := {"left": false, "right": false}
	var events: Array = []
	# Per tick: the lift and the hands' world positions after it.
	var trace: Array = []

	func _init(route := 0, p_dt := DT) -> void:
		sim = IcefallSim.new(route)
		dt = p_dt

	func tick(kick := false) -> void:
		events.append_array(sim.tick(dt, head, hands, hold, kick))
		trace.append({"lift": sim.lift, "left": world_hand("left"), "right": world_hand("right")})

	func wait(seconds: float) -> void:
		for i in int(round(seconds / dt)):
			tick()

	# The pick tip travels at `speed` along a path `incidence` degrees off the wall's normal (coming down) and
	# crosses the wall at body-frame `at`; `pick` tilts the pick off straight into the ice.
	func swing(side: String, at: Vector3, speed := 5.0, incidence := 0.0, pick := 0.0, grip := true) -> Array:
		var dir := Vector3.FORWARD.rotated(Vector3.RIGHT, -deg_to_rad(incidence))
		var axe := Basis(Vector3.RIGHT, deg_to_rad(pick)) * IcefallSim.AXE_UP
		var before := events.size()
		hold[side] = grip
		for i in range(-8, 3):
			hands[side] = IcefallSim.hand_for_tip(at + dir * speed * dt * i, axe)
			tick()
		return events.slice(before)

	func anchor(side: String, at: Vector3) -> void:
		swing(side, at)

	# Moves the named hands (and the head, if listed as "head") by `offset` over `seconds`, at constant speed.
	func move(parts: Array, offset: Vector3, seconds: float) -> void:
		var n := int(round(seconds / dt))
		for i in n:
			for part in parts:
				if part == "head":
					head += offset / n
				else:
					hands[part].origin += offset / n
			tick()

	func world_hand(side: String) -> Vector3:
		return hands[side].origin + sim.lift


func wall(x: float, y: float) -> Vector3:
	return Vector3(x, y, IcefallSim.WALL_Z)


func kinds(events: Array) -> Array:
	return events.map(func(e: Dictionary) -> String: return e.kind)


# Hanging off both axes 2 m up, the hands a little below the head, the feet free.
func hanging(route := 0) -> Climber:
	var c := Climber.new(route)
	c.anchor("left", wall(-0.25, 2.3))
	c.anchor("right", wall(0.25, 2.3))
	c.move(SIDES, Vector3(0, -0.3, 0), 0.6)
	c.sim.shift(Vector3(0, 2.0 - c.sim.lift.y, 0))
	return c


func test_fast_square_swings_bite_and_weak_or_glancing_ones_skid() -> void:
	var limit := IcefallSim.new(0).bite_mps
	# speed (m/s at the pick), degrees off the wall's normal, pick tilt, outcome
	for case in [[limit + 0.3, 0.0, 0.0, "bite"], [limit - 0.3, 0.0, 0.0, "weak"],
			[6.0, IcefallSim.MAX_INCIDENCE_DEG - 5.0, 0.0, "bite"], [6.0, IcefallSim.MAX_INCIDENCE_DEG + 5.0, 0.0, "glancing"],
			[6.0, 0.0, IcefallSim.MAX_PICK_DEG - 5.0, "bite"], [6.0, 0.0, IcefallSim.MAX_PICK_DEG + 5.0, "angle"]]:
		var c := Climber.new()
		var hit := c.swing("right", wall(0.2, 2.0), case[0], case[1], case[2])
		var got: Array = hit.filter(func(e: Dictionary) -> bool: return e.kind in ["bite", "skid"]).map(
				func(e: Dictionary) -> String: return e.get("why", e.kind))
		assert_true(got == [case[3]], "%s: %s" % [case, got])
		assert_true(c.sim.axes.right.stuck == (case[3] == "bite"), "%s stuck" % [case])


func test_a_bite_comes_loose_unless_gripped() -> void:
	var c := Climber.new()
	c.swing("right", wall(0.2, 2.0), 5.0, 0.0, 0.0, false)
	c.wait(IcefallSim.GRAB_GRACE_S + 0.1)
	assert_true(not c.sim.axes.right.stuck, "loose")
	c.swing("right", wall(0.2, 2.0))
	c.wait(1.0)
	c.hold.right = false
	c.tick()
	assert_true(not c.sim.axes.right.stuck, "letting go pulls it out")


func test_pulling_on_anchored_axes_moves_the_player_opposite_to_the_hands() -> void:
	var c := hanging()
	var lift := c.sim.lift
	var anchored := c.world_hand("left")
	c.move(SIDES, Vector3(0.1, -0.4, 0), 1.0)
	assert_near(c.sim.lift.y - lift.y, 0.4, 0.01, "hands down 0.4 m: up 0.4 m")
	assert_near(c.sim.lift.x - lift.x, -0.1, 0.01, "hands right 0.1 m: left 0.1 m")
	assert_near(c.world_hand("left").distance_to(anchored), 0.0, 0.01, "the hand stays on its axe in the world")


func test_one_anchored_axe_pulls_and_the_free_hand_does_nothing() -> void:
	var c := Climber.new()
	c.anchor("left", wall(-0.25, 2.3))
	c.move(["left"], Vector3(0, -0.3, 0), 0.6)
	assert_near(c.sim.lift.y, 0.3, 0.01, "one axe pulls")
	var lift := c.sim.lift
	c.move(["right"], Vector3(0, -0.5, 0), 0.6)
	assert_true(c.sim.lift.is_equal_approx(lift), "a free hand moved, the player didn't: %s" % c.sim.lift)


func test_free_or_ungripped_hands_cannot_climb() -> void:
	var free := Climber.new()
	free.move(SIDES, Vector3(0, -0.5, 0), 1.0)
	assert_near(free.sim.lift.length(), 0.0, 1e-6, "no axes in")
	var ungripped := Climber.new()
	ungripped.swing("left", wall(-0.25, 2.3), 5.0, 0.0, 0.0, false)
	ungripped.swing("right", wall(0.25, 2.3), 5.0, 0.0, 0.0, false)
	ungripped.move(SIDES, Vector3(0, -0.5, 0), 0.3)
	assert_near(ungripped.sim.lift.length(), 0.0, 1e-6, "stuck axes, grips not held")


func test_the_speed_limit_caps_how_fast_a_pull_moves_you() -> void:
	var c := hanging()
	c.sim.max_mps = 0.5
	var y := c.sim.lift.y
	c.move(SIDES, Vector3(0, -0.5, 0), 0.25)
	assert_near(c.sim.lift.y - y, 0.125, 0.01, "2 m/s of pull at a 0.5 m/s limit")


# Regression (review, 2026-12-07): with both axes stuck and the crampons set, a squat and stand with the wands held
# still lifted the climber 0.63 m and left the fists off their axes: the stand counted as a pull and a push. The world
# moves no further than the fists move, and fists that move with the climb stay on their axes.
func test_the_world_moves_no_further_than_the_fists_and_they_stay_on_their_axes() -> void:
	var c := hanging()
	c.move(["head"], Vector3(0, 0, -0.15), 0.1)
	c.move(["head"], Vector3(0, 0, 0.15), 0.3)
	var y := c.sim.lift.y
	var from := c.trace.size()
	c.move(["head"], Vector3(0, -0.35, 0), 1.0)
	c.move(["head"], Vector3(0, 0.35, 0), 1.0)
	assert_near(c.sim.lift.y, y, 0.005, "a squat and stand with the wands held still moves the world nowhere")
	c.move(SIDES, Vector3(0.1, -0.3, 0), 1.0)
	c.move(["head", "left", "right"], Vector3(0, -0.3, 0), 1.0)
	var trace := c.trace.slice(from - 1)
	var excess := 0.0
	var drift := 0.0
	for i in range(1, trace.size()):
		var a: Dictionary = trace[i - 1]
		var b: Dictionary = trace[i]
		var fists: float = ((b.left - b.lift) - (a.left - a.lift) + (b.right - b.lift) - (a.right - a.lift)).length() / 2.0
		excess = maxf(excess, (b.lift - a.lift).length() - fists)
		drift = maxf(drift, maxf(b.left.distance_to(trace[0].left), b.right.distance_to(trace[0].right)))
	assert_true(excess < 1e-4, "the world moved %.4f m further than the fists in one tick" % excess)
	assert_true(drift < 0.01, "a fist left its axe by %.3f m" % drift)


func test_kicked_crampons_let_standing_up_push_you_up() -> void:
	var c := hanging()
	# A squat with straight arms (the fists going down with the body) pulls you up; standing up again lets you down,
	# unless the crampons hold you.
	var squat_and_stand := func() -> float:
		var y := c.sim.lift.y
		c.move(["head", "left", "right"], Vector3(0, -0.35, 0), 0.7)
		c.move(["head", "left", "right"], Vector3(0, 0.35, 0), 0.7)
		return c.sim.lift.y - y
	assert_near(squat_and_stand.call(), 0.0, 0.01, "no feet set: a squat and stand gets you nowhere")
	c.move(["head"], Vector3(0, 0, -0.15), 0.1)
	c.move(["head"], Vector3(0, 0, 0.15), 0.3)
	assert_true(c.sim.feet, "a quick lunge at the wall kicks the crampons in")
	assert_near(squat_and_stand.call(), 0.35, 0.01, "the crampons hold what the squat gained")
	c.move(SIDES, Vector3(0, -0.4, 0), 0.8)
	assert_true(not c.sim.feet, "climbing past the crampons' reach leaves them behind")
	c.move(["head"], Vector3(0, 0, -0.15), 1.0)
	assert_true(not c.sim.feet, "a slow lean is no kick")
	c.tick(true)
	assert_true(c.sim.feet, "the pad's forward step kicks too")


func test_the_pump_meter() -> void:
	var rate := func(c: Climber, seconds := 5.0) -> float:
		var p := c.sim.pump
		c.wait(seconds)
		return (c.sim.pump - p) / seconds
	var straight := hanging()
	straight.move(SIDES, Vector3(0, 0.5, 0), 1.0)
	var bent := hanging()
	bent.move(SIDES, Vector3(0, -0.4, 0), 0.8)
	var one := hanging()
	one.move(SIDES, Vector3(0, 0.5, 0), 1.0)
	one.hold.left = false
	var straight_rate: float = rate.call(straight)
	assert_true(straight_rate > 0.0, "hanging costs: %s/s" % straight_rate)
	assert_true(rate.call(bent) > 2.0 * straight_rate, "bent arms cost more")
	var one_rate: float = rate.call(one, 2.0)
	assert_true(one_rate > 1.5 * straight_rate, "one axe costs more: %s vs %s" % [one_rate, straight_rate])
	var rest := hanging()
	rest.wait(10.0)
	rest.move(["head"], Vector3(0, 0, -0.15), 0.1)
	rest.move(["head"], Vector3(0, 0, 0.15), 0.3)
	assert_true(rest.sim.feet, "feet set")
	assert_true(rate.call(rest) < 0.0, "both axes and the feet: it recovers")
	rest.sim.route = rest.sim.route.duplicate()
	rest.sim.route.steep = [Rect2(-2, 0, 4, 10)]
	assert_true(rate.call(rest) > 0.0, "but not on steep ice")


func test_pumping_out_rips_the_axes_and_drops_you_onto_the_rope() -> void:
	var c := hanging()
	c.sim.shift(Vector3(0, 4.0 - c.sim.lift.y, 0))
	c.sim.pump = 0.99
	c.wait(1.5)
	assert_true(c.events.any(func(e: Dictionary) -> bool: return e.kind == "pumped"), "pumped out")
	assert_true(not c.sim.axes.left.stuck and not c.sim.axes.right.stuck, "axes out")
	assert_true(c.sim.state == "rope" and c.sim.falls == 1, "caught: %s, %d falls" % [c.sim.state, c.sim.falls])
	var again := c.swing("left", wall(-0.2, 2.2))
	assert_true(kinds(again).has("skid"), "still pumped, the axe won't hold")
	c.wait(1.0)
	assert_true(kinds(c.swing("left", wall(-0.2, 2.2))).has("bite"), "a short rest on the rope and it holds again")


func test_a_fall_is_caught_a_rope_length_down_or_by_the_ground() -> void:
	# lift when letting go -> lift where it ends, state
	for case in [[5.0, 5.0 - IcefallSim.ROPE_M, "rope"], [IcefallSim.ROPE_M - 0.3, 0.0, "climbing"]]:
		var c := hanging()
		c.sim.shift(Vector3(0, case[0] - c.sim.lift.y, 0))
		c.hold.left = false
		c.hold.right = false
		c.wait(3.0)
		assert_near(c.sim.lift.y, case[1], 0.01, "%s: let go and caught" % [case])
		assert_true(c.sim.state == case[2], "%s: %s" % [case, c.sim.state])
		assert_true(c.sim.falls == 1, "%s: a fall counts" % [case])


func test_a_ledge_catches_a_fall_above_it() -> void:
	var c := hanging(1)
	var ledge: float = IcefallSim.ROUTES[1].ledges[0]
	c.sim.shift(Vector3(0, ledge + 0.5 - c.sim.lift.y, 0))
	c.hold.left = false
	c.hold.right = false
	c.wait(3.0)
	assert_near(c.sim.lift.y, ledge, 0.01, "stands on the ledge")


func test_brittle_ice_cracks_out_under_load() -> void:
	var zone: Rect2 = IcefallSim.ROUTES[1].brittle[0]
	var c := Climber.new(1)
	c.sim.shift(Vector3(0, zone.position.y + zone.size.y / 2.0 - 2.0, 0))
	c.anchor("left", wall(zone.get_center().x, 2.0))
	c.wait(IcefallSim.CRACK_S + 0.2)
	assert_true(kinds(c.events).has("crack") and not c.sim.axes.left.stuck, "cracked out: %s" % [kinds(c.events)])


# The puppet climbs `route` until it tops out or `seconds` pass; returns [sim, the puppet's last head height].
func puppet_climb(route: int, seconds: float) -> Array:
	var s := IcefallSim.new(route)
	var p := Puppet.new()
	p.rng.seed = 7
	p.start_puppet()
	for i in int(seconds / DT):
		IcefallCues.run(p, s)
		p.step(DT)
		s.tick(DT, p.out.head.origin, {"left": p.out.left, "right": p.out.right},
				{"left": p.pressed("left", "grab_click"), "right": p.pressed("right", "grab_click")})
		if s.state == "top":
			break
	var head: float = p.out.head.origin.y
	p.free()
	return [s, head]


# Pars are a target: the ideal puppet beats each, but not by much more than a fit human could match.
func test_the_puppet_tops_every_route_a_little_under_par() -> void:
	for route in IcefallSim.ROUTES.size():
		var s: IcefallSim = puppet_climb(route, 400.0)[0]
		assert_true(s.state == "top", "%s: at %.1f m of %.0f after %.0f s, %d falls, pump %.2f" % [s.route.name, s.lift.y,
				s.route.height, s.time_s, s.falls, s.pump])
		assert_true(s.time_s < s.route.par_s and s.time_s > s.route.par_s / 1.6, "%s: %.0f s, par %.0f" % [s.route.name,
				s.time_s, s.route.par_s])


# One scripted session (two placements, a pull, a kick, a squat-stand, a long hang, a release) at several tick rates.
func session(hz: float) -> IcefallSim:
	var c := Climber.new(0, 1.0 / hz)
	var tip := func(t: float, at: Vector3, t_hit: float) -> Transform3D:
		return IcefallSim.hand_for_tip(at + Vector3.BACK * 5.0 * maxf(t_hit - t, -0.02))
	var t := 0.0
	while t < 12.0:
		var pull := -0.45 * smoothstep(1.5, 2.5, t)
		var squat := -0.35 * (smoothstep(3.5, 4.2, t) - smoothstep(4.2, 4.9, t))
		var body := Vector3(0, pull + squat, 0)
		var l: Transform3D = tip.call(t, wall(-0.25, 2.3), 0.5)
		var r: Transform3D = tip.call(t, wall(0.25, 2.3), 1.0)
		c.hands = {"left": l.translated(body), "right": r.translated(body)}
		c.head = HEAD + Vector3(0, squat, -0.2 * (smoothstep(2.8, 3.0, t) - smoothstep(3.0, 3.3, t)))
		c.hold = {"left": t > 0.45 and t < 10.0, "right": t > 0.95 and t < 10.0}
		c.tick()
		t += c.dt
	return c.sim


func test_tick_rate_does_not_change_the_climb() -> void:
	var ref := session(90.0)
	assert_near(ref.lift.y, 0.0, 0.01, "the session ends back on the ground")
	assert_true(ref.falls == 1, "after one fall")
	for hz in [60.0, 72.0, 120.0, 144.0]:
		var s := session(hz)
		assert_near(s.peak_m, ref.peak_m, 0.01, "%d Hz peak height" % hz)
		assert_near(s.pump, ref.pump, 0.005, "%d Hz pump" % hz)
		assert_near(s.time_s, ref.time_s, 0.02, "%d Hz time" % hz)
	assert_near(ref.peak_m, 0.8, 0.02, "pull 0.45 + stand 0.35")


# Topping out steps you back onto the plateau over a second instead of in one frame, and a route is chosen with a
# swing at a sign once you've stood there a moment; still holding the grips does nothing.
func test_top_out_steps_onto_the_plateau_and_a_swing_at_a_sign_moves_on() -> void:
	var c := hanging()
	c.sim.shift(Vector3(0, c.sim.route.height - 0.2 - c.sim.lift.y, 0))
	c.move(SIDES, Vector3(0, -0.3, 0), 0.5)
	assert_true(c.sim.state == "top", "topped out: %s" % c.sim.state)
	c.wait(0.3)
	assert_true(c.sim.lift.z < -0.05 and c.sim.lift.z > -IcefallSim.TOP_STEP_M + 0.05, "stepping back: %.2f" % c.sim.lift.z)
	var early := c.swing("right", c.sim.sign_at("next") - c.sim.lift)
	assert_true(not kinds(early).has("choose"), "too soon after the top for a choice")
	c.wait(IcefallSim.TOP_REST_S)
	assert_near(c.sim.lift.z, -IcefallSim.TOP_STEP_M, 1e-4, "on the plateau")
	assert_true(not kinds(c.events).has("choose"), "the held grips chose nothing")
	var hit := c.swing("right", c.sim.sign_at("next") - c.sim.lift)
	var chosen := hit.filter(func(e: Dictionary) -> bool: return e.kind == "choose")
	assert_true(chosen.size() == 1 and chosen[0].what == "next", "chose %s" % [chosen])


# Seconds ahead of an even climb that would top out on par (behind is negative).
func test_pace_against_par() -> void:
	var sim := IcefallSim.new(0)
	sim.time_s = sim.route.par_s / 2.0
	sim.lift.y = sim.route.height / 2.0
	assert_near(sim.pace_s(), 0.0, 1e-3, "halfway at half par")
	sim.lift.y = sim.route.height * 0.75
	assert_near(sim.pace_s(), sim.route.par_s / 4.0, 1e-3, "a quarter of par ahead")


# Through the ice there's only the back of the world: the view fades to black over the first few centimetres.
func test_the_head_in_the_ice_blacks_out_the_view() -> void:
	var camera := Node3D.new()
	var c := IcefallComfort.new(camera)
	var black := func() -> float: return smoothstep(c.mat.get_shader_parameter("inner"),
			c.mat.get_shader_parameter("inner") + c.mat.get_shader_parameter("feather"), 0.0)
	c.feel(0.0, DT, -0.05)
	assert_true(not c.vignette.visible, "out of the ice, still: clear")
	c.feel(0.0, DT, IcefallComfort.DARK_M)
	assert_true(c.vignette.visible and black.call() == 1.0, "in the ice: black straight ahead too")
	c.free()
	camera.free()


# The effort the wall asks beyond what the head and wands show: nothing off it, a little holding still, more the
# faster you gain height, par pace about 5.5 MET, capped.
func test_the_met_estimate_from_the_climb() -> void:
	var par := IcefallSim.PAR_MPS
	# state, height, anchored, gain (m/s) -> MET
	for case in [["ready", 0.0, false, 0.0, 0.0], ["climbing", 0.0, false, 0.0, 0.0], ["top", 6.0, false, 0.0, 0.0],
			["falling", 3.0, false, -3.0, 0.0], ["climbing", 2.0, true, 0.0, IcefallSim.STILL_MET],
			["rope", 2.0, false, 0.0, IcefallSim.STILL_MET], ["climbing", 0.0, true, par * 0.5, 4.5],
			["climbing", 2.0, true, par, 5.5], ["climbing", 2.0, true, par * 3.0, IcefallSim.MAX_MET]]:
		var c := hanging()
		c.sim.state = case[0]
		c.sim.shift(Vector3(0, case[1] - c.sim.lift.y, 0))
		c.sim.axes.left.held = case[2]
		c.sim.axes.right.held = case[2]
		assert_near(c.sim.met(case[3]), case[4], 0.01, "%s" % [case])


# Every route topped in turn ends the session, with its time and falls summed; the next session starts afresh.
func test_topping_every_route_ends_the_session_with_its_totals() -> void:
	var sim := IcefallSim.new(0)
	var times := 0.0
	for route in IcefallSim.ROUTES.size():
		assert_true(not sim.session_done(), "not done before %s" % IcefallSim.ROUTES[route].name)
		sim.restart(route)
		sim.falls = 1
		sim.time_s = 10.0 * (route + 1)
		times += sim.time_s
		sim.top_out()
	assert_true(sim.session_done(), "done after the last")
	assert_true(sim.session.falls == IcefallSim.ROUTES.size(), "falls %d" % sim.session.falls)
	assert_near(sim.session.time_s, times, 0.1, "time")
	sim.new_session()
	assert_true(not sim.session_done() and sim.session.falls == 0, "afresh")


# A workout circuit's break or end card quiets the game: swings neither bite (which would start a climb) nor choose
# at the top, and once it's over a swing is measured from where the axe is then.
func test_quiet_holds_the_climb_and_its_choices() -> void:
	var c := Climber.new()
	c.hands.right = IcefallSim.hand_for_tip(wall(0.25, 2.3) + Vector3.BACK * 0.3)
	c.tick()
	c.sim.quiet(true)
	assert_true(kinds(c.swing("right", wall(0.25, 2.3))).is_empty(), "no bite while quiet")
	assert_true(c.sim.state == "ready", "nothing started")
	c.sim.quiet(false)
	c.tick()
	assert_true(kinds(c.events).is_empty(), "the axe went into the ice while quiet: no phantom bite after")
	var top := hanging()
	top.sim.shift(Vector3(0, top.sim.route.height - 0.2 - top.sim.lift.y, 0))
	top.move(SIDES, Vector3(0, -0.3, 0), 0.5)
	top.wait(IcefallSim.TOP_REST_S + 0.1)
	top.sim.quiet(true)
	assert_true(not kinds(top.swing("right", top.sim.sign_at("next") - top.sim.lift)).has("choose"), "no choice while quiet")
	top.sim.quiet(false)
	assert_true(kinds(top.swing("right", top.sim.sign_at("next") - top.sim.lift)).has("choose"), "chooses after")


# The how-to shows one step at a time and moves on only when that step is done.
func test_the_how_to_goes_one_step_at_a_time() -> void:
	var c := Climber.new()
	var memo := {"step": 0, "since": 0.0, "feet_off_s": 0.0}
	var step := func() -> String:
		IcefallCoach.advice(c.sim, memo, true, c.dt)
		return IcefallCoach.STEPS[mini(memo.step, IcefallCoach.STEPS.size() - 1)].id
	assert_true(step.call() == "swing", "first: swing")
	c.move(SIDES, Vector3(0, -0.4, 0), 0.5)
	assert_true(step.call() == "swing", "moving the hands without an axe in teaches nothing")
	c.anchor("left", wall(-0.25, 2.3))
	assert_true(step.call() == "hold", "then hold and place the other")
	c.anchor("right", wall(0.25, 2.3))
	assert_true(step.call() == "pull", "then pull")
	c.move(SIDES, Vector3(0, -0.4, 0), 0.8)
	assert_true(step.call() == "kick", "then kick")
	c.move(["head"], Vector3(0, 0, -0.15), 0.1)
	c.move(["head"], Vector3(0, 0, 0.15), 0.3)
	assert_true(step.call() == "squat", "then squat and stand")
	c.move(["head", "left", "right"], Vector3(0, -0.3, 0), 0.6)
	c.move(["head"], Vector3(0, 0.3, 0), 0.6)
	assert_true(step.call() == "repeat", "then do it again")
