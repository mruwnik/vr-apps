class_name PaddleCues

# A paddler for the puppet: sits, then strokes (PaddleStroke) toward the course's aim point, sweeping on the outside
# of a turn and shortening (or skipping) the inside stroke; on the river it also steers around rocks ahead. The rate
# follows the interval's target, else a steady touring rate.

const LEAD_S := 0.08
const RATE := 65.0
const TURN_FULL := 0.6
const SKIP_BEYOND := 1.0
const LOOK_M := 25.0
const DODGE_M := 4.0


static func run(p: Puppet, app: Variant) -> void:
	var s: PaddleSession = app.session
	if not p.memo.has("sat"):
		p.memo.sat = true
		s.sit(Transform3D(Basis.IDENTITY, p.home))
	# In the app, an outing starts with both triggers held (GameFlow) whenever none is on.
	var flow: Variant = app.get("flow")
	if flow and flow.state != "playing" and p.time > p.memo.get("start_at", 0.0):
		p.memo.start_at = p.time + 3.0
		for side in ["left", "right"]:
			p.press(side, "trigger_click", p.time + 1.0, 1.0)
	var params := stroke(s)
	var h := PaddleStroke.hands(p.time + LEAD_S, params)
	var to_stage := s.seat.affine_inverse()
	for side in ["left", "right"]:
		p.move_hand(side, Transform3D(Basis.IDENTITY, to_stage * h[side]), p.time + LEAD_S)


static func stroke(s: PaddleSession) -> Dictionary:
	var to := dodge(s, s.course.aim(s.boat.pos)) - s.boat.pos
	var off := wrapf(atan2(-to.x, -to.z) - s.boat.yaw, -PI, PI)
	var k := clampf(off / TURN_FULL, -1.0, 1.0)
	var outside := "right" if k > 0.0 else "left"
	var inside := "left" if k > 0.0 else "right"
	var params := {"rate": s.target().get("rate", RATE), "sweep_" + outside: absf(k), "reach_" + inside: 1.0 - 0.6 * absf(k)}
	if absf(off) > SKIP_BEYOND:
		params.skip = inside
	return params


# The aim point moved aside of the nearest rock that sits close to the line ahead.
static func dodge(s: PaddleSession, aim: Vector3) -> Vector3:
	var from := s.boat.pos
	var dir := (aim - from).normalized()
	for r in s.course.rocks:
		var rel: Vector3 = r.at - from
		var ahead := rel.dot(dir)
		var aside := rel - dir * ahead
		if ahead < 0.0 or ahead > LOOK_M or aside.length() > r.r + DODGE_M:
			continue
		var away := -aside.normalized() if aside.length() > 0.01 else dir.cross(Vector3.UP)
		return r.at + away * (r.r + DODGE_M + 1.0)
	return aim
