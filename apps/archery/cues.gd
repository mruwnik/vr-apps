class_name ArcheryCues

# One shot every PERIOD_S: raise the bow on the line to the target, hook the string, draw to full draw along
# that line, hold, let go. The puppet holds the wands in their named hands, so the bow is the bow_hand wand.
const Lane := preload("res://archery/lane.gd")
const PERIOD_S := 8.0
const FIRST_S := 1.0
const REACH_S := 0.8
const DRAW_S := 1.2
const HOLD_S := 1.0
const FOLLOW_S := 0.6
const LOWER_S := 0.8
const BOW_REACH_M := 0.55
const AIM_ITERATIONS := 4
const AIM_STEP_S := 1.0 / 200.0


static func run(p: Puppet, app: Node) -> void:
	var m := p.memo
	var bow: String = app.settings.values.bow_hand
	var draw := "left" if bow == "right" else "right"
	match m.get("state", "idle"):
		"idle":
			if p.time >= m.get("next", FIRST_S):
				begin(p, app, m)
		"reach":
			if p.settled(draw) and p.settled(bow):
				p.press(draw, "trigger_click", p.time, DRAW_S + HOLD_S + 1.0)
				p.move_hand(draw, m.full_hand, p.time + DRAW_S)
				enter(m, "draw", p.time + DRAW_S)
		"draw":
			if p.time >= m.until:
				enter(m, "hold", p.time + HOLD_S)
		"hold":
			if p.time >= m.until:
				p.release(draw, "trigger_click")
				enter(m, "follow", p.time + FOLLOW_S)
		"follow":
			if p.time >= m.until:
				for hand in ["left", "right"]:
					p.move_hand(hand, Transform3D(Basis.IDENTITY, Puppet.REST[hand]), p.time + LOWER_S)
				p.move_head(Vector3.ZERO, p.time + LOWER_S)
				m.next = m.start + PERIOD_S
				enter(m, "idle", 0.0)


static func enter(m: Dictionary, state: String, until: float) -> void:
	m.state = state
	m.until = until


# The direction that lands on the target centre for a full draw, from the physics the arrow flies with.
static func aim(app: Node, from: Vector3) -> Vector3:
	var target := Vector3(Lane.LANES.get(float(app.settings.values.target_m), 0.0), ArcheryPhysics.TARGET_CENTRE_HEIGHT, -float(app.settings.values.target_m))
	var v0 := ArcheryPhysics.launch_speed(app.bow, app.bow.power_stroke_m, app.arrow.mass_kg)
	var pitch := 0.0
	var yaw := 0.0
	for i in AIM_ITERATIONS:
		var dir: Vector3 = app.aim_dir(pitch, yaw)
		var states := ArcheryPhysics.fly(from, dir * v0, app.arrow, app.wind.mean, func(s: Dictionary) -> bool: return s.pos.z <= target.z, AIM_STEP_S)
		var land: Vector3 = states[-1].pos
		var dist := absf(target.z - from.z)
		pitch += rad_to_deg((target.y - land.y) / dist)
		yaw -= rad_to_deg((target.x - land.x) / dist)
	return app.aim_dir(pitch, yaw)


static func begin(p: Puppet, app: Node, m: Dictionary) -> void:
	var shoulder := p.shoulder()
	var dir := p.aim_jitter() * aim(app, shoulder + Vector3(0.0, 0.0, -BOW_REACH_M))
	var look := Basis.looking_at(dir, Vector3.UP)
	var rest := shoulder + dir * BOW_REACH_M
	var bow_basis: Basis = look * app.bow_node.grip.inverse()
	var bow_wand := Transform3D(bow_basis, rest - bow_basis * app.bow_node.PALM)
	var nock: Vector3 = rest + look.z * app.bow.brace_m
	var full: Vector3 = rest + look.z * (app.bow.power_stroke_m + app.bow.brace_m)
	m.full_hand = string_wand(app, look, full)
	m.start = p.time
	var bow: String = app.settings.values.bow_hand
	p.move_hand(bow, bow_wand, p.time + REACH_S)
	p.move_hand("left" if bow == "right" else "right", string_wand(app, look, nock), p.time + REACH_S)
	enter(m, "reach", 0.0)


# The drawing wand that puts the fingers (bow.fingers) at `palm`.
static func string_wand(app: Node, look: Basis, palm: Vector3) -> Transform3D:
	return Transform3D(look, palm - look * app.bow_node.PALM)
