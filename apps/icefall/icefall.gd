extends App

const ROUTE_NAMES := ["ribbon", "curtain", "pillar", "cascade"]
const SCHEMA := [
	{"key": "route", "type": "choice", "default": "ribbon", "options": ROUTE_NAMES, "label": "route"},
	HowToCard.SETTING,
	{"key": "bite_mps", "type": "float", "default": 3.0, "min": 1.5, "max": 6.0, "step": 0.25,
			"label": "swing speed to bite (m/s at the pick)"},
	{"key": "haptics", "type": "bool", "default": true, "label": "haptics"},
	{"key": "comfort", "type": "bool", "default": false, "label": "comfort mode (slow, strong vignette, horizon always)",
			"group": "comfort"},
	{"key": "vignette", "type": "float", "default": 0.6, "min": 0.0, "max": 1.0, "step": 0.05,
			"label": "vignette while moving", "group": "comfort"},
	{"key": "max_mps", "type": "float", "default": 2.0, "min": 0.3, "max": 3.0, "step": 0.1,
			"label": "speed limit, falls too (m/s)", "group": "comfort"},
	{"key": "horizon", "type": "bool", "default": true, "label": "horizon ring while moving", "group": "comfort"},
]
const COMFORT_MPS := 0.6
const COMFORT_VIGNETTE := 0.9
const BOARD_AT := Vector3(-0.22, 1.3, -0.5)
const BEST := "user://icefall_best.json"
const SWING_IN := "swing an axe into the ice to"
const SWING_SIGN := "swing an axe at NEXT or AGAIN to"
const CLIMB_RATE_S := 1.0
const PUMP_WARN := 0.75
const PUMP_BUZZ_S := 0.4

@onready var world: IcefallWorld = $World

var sim := IcefallSim.new()
var comfort: IcefallComfort
var board := Label3D.new()
var base := Transform3D.IDENTITY
var kick := false
# side -> body-frame hand poses still to play, from /swing.
var scripted := {"left": [], "right": []}
var speed := 0.0
var last := ""
var climb_rate := 0.0
var buzz_s := 0.0
var fx := IcefallFx.new()
var coach := IcefallCoach.new()
var game: GameFlow
var session_kcal_from := 0.0


func _ready() -> void:
	super()
	base = rig.origin.global_transform
	comfort = IcefallComfort.new(rig.camera)
	rig.origin.add_child(comfort)
	rig.spectator.cull_mask &= ~IcefallComfort.LAYER
	rig.step.connect(func(_hand: XRController3D, dir: Vector2) -> void: kick = kick or dir.y > 0.0)
	add_child(fx)
	add_child(coach)
	board.pixel_size = 0.0011
	board.font_size = 40
	board.outline_size = 0
	board.no_depth_test = true
	HowToCard.back(board)
	board.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(24.0)), BOARD_AT)
	rig.origin.add_child(board)
	http.route("/swing", swing)
	declare([GameFlow.action(["next route", "show the how-to again"])] + SCHEMA)
	# The triggers and grips are the axe holds, so both held is just climbing: a swing into the ice starts the climb,
	# a swing at a sign on the plateau picks the next.
	game = GameFlow.adopt(self, "climb")
	game.by_triggers = false
	game.how = SWING_IN
	game.stopped.connect(restart)
	game.quiet_changed.connect(func(on: bool) -> void: sim.quiet(on))
	game.show_prompt()


func _physics_process(delta: float) -> void:
	follow_recenter()
	var hands := {"left": rig.left.global_transform, "right": rig.right.global_transform}
	var body := {}
	var hold := {}
	for side in hands:
		body[side] = Transform3D(hands[side].basis, hands[side].origin - sim.lift)
		var hand: XRController3D = rig.left if side == "left" else rig.right
		hold[side] = rig.pressed(hand, "grab_click") or rig.pressed(hand, "trigger_click")
		if not scripted[side].is_empty():
			body[side] = scripted[side].pop_front()
			hold[side] = true
	var before := sim.lift
	var head: Vector3 = rig.camera.global_position - sim.lift
	var events := sim.tick(delta, head, body, hold, kick)
	kick = false
	place()
	speed = (sim.lift - before).length() / delta
	comfort.feel(speed, delta, IcefallSim.WALL_Z - head.z if sim.state != "top" else 0.0)
	world.update(sim, {"left": rig.left.global_transform, "right": rig.right.global_transform}, rig.camera.global_position)
	for e: Dictionary in events:
		feel(e)
		fx.event(e)
		if e.kind in ["bite", "top"]:
			workout.count({"bite": "placements", "top": "routes"}[e.kind])
		if e.kind == "bite" and game.state != "playing":
			game.start()
		if e.kind == "choose":
			if e.what == "next":
				next_route()
			game.stop()
			return
		if e.kind == "top":
			top_out()
	climb_rate = lerpf(climb_rate, (sim.lift.y - before.y) / delta, 1.0 - exp(-delta / CLIMB_RATE_S))
	var met := sim.met(climb_rate)
	if met > 0.0:
		workout.met_hint(maxf(met, workout.motion_met()))
	warn_pump(delta)
	var advice := IcefallCoach.advice(sim, coach.memo, settings.values.howto, delta)
	coach.show_advice(advice if game.state == "playing" and sim.state != "top" else {"text": ""},
			IcefallCoach.AT + Vector3(sim.lift.x, sim.lift.y, 0))
	refresh_board()


# The page's recenter and home (and the menu's long press) move the origin without the lift; take theirs as the new base.
func follow_recenter() -> void:
	if not rig.origin.global_transform.is_equal_approx(base.translated(sim.lift)):
		base = rig.origin.global_transform


func place() -> void:
	rig.origin.global_transform = base.translated(sim.lift)


func feel(e: Dictionary) -> void:
	last = e.kind if e.kind != "skid" else "skid: " + e.why
	if not settings.values.get("haptics", true):
		return
	var strength := {"bite": [0.9, 0.06], "skid": [0.3, 0.03], "crack": [1.0, 0.25], "released": [0.2, 0.02],
			"loose": [0.4, 0.05], "pumped": [1.0, 0.4], "feet": [0.5, 0.05], "fall": [1.0, 0.3], "top": [1.0, 0.5]}
	if not strength.has(e.kind):
		return
	var sides: Array = [e.side] if e.has("side") else ["left", "right"]
	for side in sides:
		rig.pulse(rig.left if side == "left" else rig.right, strength[e.kind][0], strength[e.kind][1])


# Past PUMP_WARN both wands buzz, harder as the pump nears rip-out.
func warn_pump(delta: float) -> void:
	buzz_s -= delta
	if sim.pump < PUMP_WARN or sim.pumped or buzz_s > 0.0 or not settings.values.haptics:
		return
	buzz_s = PUMP_BUZZ_S
	var strength := remap(sim.pump, PUMP_WARN, 1.0, 0.2, 0.8)
	for hand: XRController3D in [rig.left, rig.right]:
		rig.pulse(hand, strength, 0.08)


# /swing?side=right&mps=5&incidence=0&pick=0: that hand swings its pick into the ice in front of the head at that
# speed, `incidence` degrees off square (coming down), the pick tilted `pick` degrees, then holds on.
func swing(q: Dictionary) -> Dictionary:
	var side: String = q.get("side", "right")
	var mps := float(q.get("mps", 5.0))
	var dir := Vector3.FORWARD.rotated(Vector3.RIGHT, -deg_to_rad(float(q.get("incidence", 0.0))))
	var axe := Basis(Vector3.RIGHT, deg_to_rad(float(q.get("pick", 0.0)))) * IcefallSim.AXE_UP
	var head: Vector3 = rig.camera.global_position - sim.lift
	var at := Vector3(head.x + (-0.25 if side == "left" else 0.25), head.y + 0.7, IcefallSim.WALL_Z)
	var dt := 1.0 / Engine.physics_ticks_per_second
	scripted[side] = range(-8, 30).map(func(i: int) -> Transform3D:
		return IcefallSim.hand_for_tip(at + dir * mps * dt * mini(i, 2), axe))
	return {"side": side, "at": [at.x, at.y, at.z]}


func puppet_cues(p: Puppet) -> void:
	p.room_frame = true
	IcefallCues.run(p, sim, base)


# --- settings ---

func apply_settings() -> void:
	var v := settings.values
	var index := ROUTE_NAMES.find(v.route)
	if index != sim.route_index or world.built == null:
		sim.restart(index)
		world.build(sim.route)
		fx.clear()
		rig.puppet.memo.clear()
		place()
	sim.bite_mps = v.bite_mps
	sim.max_mps = minf(v.max_mps, COMFORT_MPS) if v.comfort else v.max_mps
	sim.fall_mps = minf(sim.max_mps, IcefallSim.FALL_MPS)
	if comfort:
		comfort.strength = maxf(v.vignette, COMFORT_VIGNETTE) if v.comfort else v.vignette
		comfort.horizon = v.horizon or v.comfort
		comfort.always = v.comfort


# The summary heads GameFlow's prompt; the best score per route is kept.
func top_out() -> void:
	var verdict := Best.verdict(BEST, sim.route.name, sim.score)
	game.how = SWING_SIGN
	var text := "TOPPED OUT  %s (par %s)  falls %d\nscore %d  %s" % [IcefallCoach.clock(sim.time_s),
			IcefallCoach.clock(sim.route.par_s), sim.falls, sim.score, verdict]
	if sim.session_done():
		text = "ALL ROUTES DONE  %s climbing, %.0f m\nfalls %d   %.0f kcal\n%s" % [IcefallCoach.clock(sim.session.time_s),
				sim.session.climbed_m, sim.session.falls, workout.effort.kcal - session_kcal_from, text]
	game.finish(text)
	if settings.values.howto:
		settings.change({"howto": false})


func act(key: String, value: String) -> void:
	if game.act(key, value) or key != "game":
		return
	if value == "show the how-to again":
		coach.restart()
		settings.change({"howto": true})
		return
	next_route()
	game.stop()


# After the last route of a finished session, a new session from the first.
func next_route() -> void:
	if sim.session_done():
		sim.new_session()
		session_kcal_from = workout.effort.kcal
	settings.change({"route": ROUTE_NAMES[(sim.route_index + 1) % ROUTE_NAMES.size()]})


func restart() -> void:
	game.how = SWING_IN
	game.show_prompt()
	sim.restart()
	fx.clear()
	rig.puppet.memo.clear()
	place()


func status() -> Dictionary:
	return sim.status().merged({"speed_mps": snappedf(speed, 0.01), "last": last}).merged(game.status() if game else {})


func pace() -> String:
	var ahead := roundi(sim.pace_s())
	return "" if sim.state == "ready" else ("%d s ahead" % ahead if ahead >= 0 else "%d s behind" % -ahead)


# Height, time against par and falls while climbing; at the top GameFlow's prompt has the summary.
func refresh_board() -> void:
	var lines := ["%s   %.1f / %.0f m" % [sim.route.name.to_upper(), sim.lift.y, sim.route.height],
			"time %s   par %s   %s" % [IcefallCoach.clock(sim.time_s), IcefallCoach.clock(sim.route.par_s), pace()],
			"falls %d" % sim.falls]
	board.text = "\n".join(lines) if sim.state != "top" else ""
