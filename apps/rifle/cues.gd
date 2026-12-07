class_name RifleCues
# A competent shooter for the puppet: rifle shouldered in both hands, it swings onto the next target with lead and
# holdover from the intercept (fired SWING_S from now), squeezes when the hands settle, and on a bolt action takes
# the front hand to the knob, pulls it back, lets it spring home and returns to the fore-end. Starts by shooting the
# gong. Tracking noise per hand is turned down on start, as a steady shooter's would be.

const SWING_S := 0.45
const TRIES := 2
# From the planned moment to the bullet leaving: the press lands a tick later.
const LAG_S := 0.02
const FORE_Z := -0.36
const STEADY_POS_MM := 0.6
const STEADY_AIM_DEG := 0.2
# Bolt drill after a shot: slide the front hand back off the fore-end, reach the knob, grab, pull, let go, back to
# the fore-end (seconds after the shot).
const SLIDE_AT := 0.06
const REACH_AT := 0.22
const GRAB_AT := 0.48
const PULL_AT := 0.54
const LET_GO_AT := 0.78
const RETURN_AT := 0.84


static func run(p: Puppet, app: Node) -> void:
	if not p.memo.has("init"):
		p.memo.init = true
		p.pos_noise_mm = minf(p.pos_noise_mm, STEADY_POS_MM)
		p.aim_noise_deg = minf(p.aim_noise_deg, STEADY_AIM_DEG)
	var world: RifleWorld = app.world
	var rear: String = app.settings.values.trigger_hand
	var front := "left" if rear == "right" else "right"
	var shot: Dictionary = p.memo.get_or_add("shot", {})
	var since: float = p.time - p.memo.get("fired", -INF)
	if app.action.kind == "bolt" and since < RETURN_AT + 0.3:
		bolt_drill(p, app, front, since)
		if since < RETURN_AT:
			return
	var aim: Dictionary = p.memo.get("aim", {})
	if aim.is_empty() or not still_alive(world, aim.id):
		aim = pick(p, world, shot)
		p.memo.aim = aim
	if aim.is_empty():
		hold(p, app, rear, front, Vector3(0, -0.15, -1).normalized(), p.time + 0.5)
		return
	if not aim.has("arrive"):
		aim.arrive = p.time + SWING_S
		var t: Dictionary = aim.target
		var muzzle := frame_for(app, (world.target_at(t, world.time) - p.home).normalized(), p.home) * RifleFrame.muzzle()
		aim.dir = RifleSim.intercept(muzzle, world.muzzle_ms, func(s: float) -> Vector3: return world.target_at(t, s), world.time + SWING_S + LAG_S)
	hold(p, app, rear, front, aim.dir, aim.arrive)
	if p.time >= aim.arrive and shot.get(aim.id, 0) < TRIES:
		shot[aim.id] = shot.get(aim.id, 0) + 1
		p.press(rear, "trigger_click", p.time, 0.06)
		p.memo.fired = p.time
		p.memo.aim = {}


static func still_alive(world: RifleWorld, id: int) -> bool:
	return world.targets.any(func(t: Dictionary) -> bool: return t.id == id and t.alive)


static func pick(p: Puppet, world: RifleWorld, shot: Dictionary) -> Dictionary:
	for t: Dictionary in world.targets:
		if t.alive and world.time >= t.t0 and shot.get(t.id, 0) < TRIES and p.noticed(t.id):
			return {"id": t.id, "target": t}
	return {}


# Both palms on the rifle's line, the bore along `dir` (the frame turned down by the zero angle).
static func hold(p: Puppet, app: Node, rear: String, front: String, dir: Vector3, arrive: float) -> void:
	var frame := frame_for(app, dir, p.home)
	p.move_head(Vector3.ZERO, arrive)
	p.move_hand(rear, frame * RifleFrame.default_offset(app.settings.values.pistol_grip_deg).affine_inverse(), arrive)
	if p.time - p.memo.get("fired", -INF) >= RETURN_AT:
		p.move_hand(front, wand_at(frame, Vector3(0, 0, FORE_Z)), arrive)


static func frame_for(app: Node, dir: Vector3, head: Vector3) -> Transform3D:
	var right := dir.cross(Vector3.UP).normalized()
	var fwd := dir.rotated(right, -app.theta)
	var side := -1.0 if app.settings.values.trigger_hand == "left" else 1.0
	var basis := Basis.looking_at(fwd, Vector3.UP)
	var yaw := Basis(Vector3.UP, basis.get_euler().y)
	return Transform3D(basis, head + yaw * Vector3(0.12 * side, -0.2, 0.05))


# The wand pose whose palm sits at `local` in the rifle frame.
static func wand_at(frame: Transform3D, local: Vector3) -> Transform3D:
	return Transform3D(frame.basis, frame * local - frame.basis * RifleFrame.PALM)


static func bolt_drill(p: Puppet, app: Node, front: String, since: float) -> void:
	var frame: Transform3D = app.frame
	var knob := RifleFrame.bolt_knob(app.settings.values.trigger_hand == "left")
	var step: String = p.memo.get("drill", "")
	if since >= SLIDE_AT and since < REACH_AT and step == "":
		p.memo.drill = "slide"
		p.move_hand(front, wand_at(frame, RifleFrame.FORE_END[0] + Vector3(0, 0, 0.1)), p.time + REACH_AT - since - 0.02)
	elif since >= REACH_AT and since < PULL_AT and step != "reach":
		p.memo.drill = "reach"
		p.move_hand(front, wand_at(frame, knob), p.time + GRAB_AT - since - 0.05)
		p.press(front, "grab_click", p.time + GRAB_AT - since, LET_GO_AT - GRAB_AT)
	elif since >= PULL_AT and since < RETURN_AT and step == "reach":
		p.memo.drill = "pull"
		p.move_hand(front, wand_at(frame, knob + Vector3(0, 0, RifleFrame.BOLT_TRAVEL * 1.1)), p.time + LET_GO_AT - since - 0.04)
	elif since >= RETURN_AT:
		p.memo.drill = ""
