extends App

const ROUTE_NAMES := ["ribbon", "curtain", "pillar"]
const SCHEMA := [
	{"key": "route", "type": "choice", "default": "ribbon", "options": ROUTE_NAMES, "label": "route"},
	{"key": "climb", "type": "action", "options": ["restart", "next route", "show the how-to again"], "label": "climb"},
	{"key": "howto", "type": "bool", "default": true, "label": "step-by-step how-to on the next climb"},
	{"key": "bite_mps", "type": "float", "default": 3.0, "min": 1.5, "max": 6.0, "step": 0.25,
			"label": "swing speed to bite (m/s at the pick)"},
	{"key": "haptics", "type": "bool", "default": true, "label": "haptics"},
	{"key": "comfort", "type": "bool", "default": false, "label": "comfort mode (slow, strong vignette, horizon always)",
			"group": "comfort"},
	{"key": "vignette", "type": "float", "default": 0.6, "min": 0.0, "max": 1.0, "step": 0.05,
			"label": "vignette while moving", "group": "comfort"},
	{"key": "max_mps", "type": "float", "default": 1.5, "min": 0.3, "max": 3.0, "step": 0.1,
			"label": "speed limit (m/s)", "group": "comfort"},
	{"key": "horizon", "type": "bool", "default": true, "label": "horizon ring while moving", "group": "comfort"},
]
const COMFORT_MPS := 0.6
const COMFORT_VIGNETTE := 0.9
const COMFORT_FALL_MPS := 1.5
const BOARD_AT := Vector3(-0.75, 1.45, -0.55)
# Hanging still on the axes is work that head and wand motion can't see: Compendium 15535 (rock climbing,
# rappelling) 5.0 MET, or the motion estimate if fidgets read higher. Moving, that estimate counts the pulls and squats.
const HANG_MET := 5.0
const STILL_MPS := 0.05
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


func _ready() -> void:
	super()
	base = rig.origin.global_transform
	comfort = IcefallComfort.new(rig.camera)
	rig.origin.add_child(comfort)
	rig.spectator.cull_mask &= ~IcefallComfort.LAYER
	rig.step.connect(func(_hand: XRController3D, dir: Vector2) -> void: kick = kick or dir.y > 0.0)
	add_child(fx)
	add_child(coach)
	board.pixel_size = 0.001
	board.font_size = 40
	board.outline_size = 14
	board.no_depth_test = true
	board.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(35.0)), BOARD_AT)
	rig.origin.add_child(board)
	http.route("/swing", swing)
	declare(SCHEMA)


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
	var events := sim.tick(delta, rig.camera.global_position - sim.lift, body, hold, kick)
	kick = false
	place()
	speed = (sim.lift - before).length() / delta
	comfort.feel(speed, delta)
	world.update(sim, {"left": rig.left.global_transform, "right": rig.right.global_transform}, rig.camera.global_position)
	for e: Dictionary in events:
		feel(e)
		fx.event(e)
		if e.kind in ["bite", "top"]:
			workout.count({"bite": "placements", "top": "routes"}[e.kind])
		if e.kind == "choose":
			act("climb", {"next": "next route", "again": "restart"}[e.what])
			return
		if e.kind == "top" and settings.values.howto:
			settings.change({"howto": false})
	climb_rate = lerpf(climb_rate, (sim.lift.y - before.y) / delta, 1.0 - exp(-delta / CLIMB_RATE_S))
	if sim.state == "climbing" and not sim.anchored().is_empty() and not sim.on_floor() and climb_rate < STILL_MPS:
		workout.met_hint(maxf(HANG_MET, workout.motion_met()))
	warn_pump(delta)
	var advice := IcefallCoach.advice(sim, coach.memo, settings.values.howto, delta)
	var at := sim.sign_at("next").lerp(sim.sign_at("again"), 0.5) + Vector3(0, 0.45, 0) if sim.state == "top" \
			else IcefallCoach.AT + Vector3(sim.lift.x, sim.lift.y, 0)
	coach.show_advice(advice, at)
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
	sim.fall_mps = COMFORT_FALL_MPS if v.comfort else IcefallSim.FALL_MPS
	if comfort:
		comfort.strength = maxf(v.vignette, COMFORT_VIGNETTE) if v.comfort else v.vignette
		comfort.horizon = v.horizon or v.comfort
		comfort.always = v.comfort


func act(key: String, value: String) -> void:
	if key != "climb":
		return
	if value == "show the how-to again":
		coach.restart()
		settings.change({"howto": true})
		return
	if value == "next route":
		settings.change({"route": ROUTE_NAMES[(sim.route_index + 1) % ROUTE_NAMES.size()]})
		return
	restart()


func restart() -> void:
	sim.restart()
	fx.clear()
	rig.puppet.memo.clear()
	place()


func status() -> Dictionary:
	return sim.status().merged({"speed_mps": snappedf(speed, 0.01), "last": last})


# Time against par and falls while climbing; the score only once it's earned, at the top.
func refresh_board() -> void:
	var lines := ["%s   %.1f / %.0f m" % [sim.route.name.to_upper(), sim.lift.y, sim.route.height],
			"time %s   par %s" % [IcefallCoach.clock(sim.time_s), IcefallCoach.clock(sim.route.par_s)],
			"falls %d" % sim.falls]
	if sim.state == "top":
		lines.append("score %d" % sim.score)
	board.text = "\n".join(lines)
