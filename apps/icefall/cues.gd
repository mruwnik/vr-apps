class_name IcefallCues

# A steady climber for the puppet, posed in the body frame (IcefallSim's): place the left axe high, then the right,
# pull both down, kick the crampons in, squat with straight arms (pulling up), stand up with the fists on the axes,
# repeat. Placements go where both picks find good ice (not brittle), shifting sideways as far as SHIFT_M, and the pull
# brings the fists back under the body, which traverses. A placement that skids is swung again. At the top it swings
# at the NEXT sign.
# `base` maps the puppet's own frame (the rig origin's, without the lift) to the body frame.

const STAND := Vector3(0, 1.6, 0)
const REACH_M := 0.75
const SPREAD_M := 0.25
const BACKSWING_M := 0.35
const THROUGH_M := 0.08
const WINDUP_S := 0.45
const SWING_S := 0.1
const SETTLE_S := 0.12
const PULL_M := 0.5
const PULL_S := 1.0
const SQUAT_M := 0.35
const SQUAT_S := 0.7
const LUNGE_M := 0.18
const LUNGE_S := 0.12
const TRIES := 4
const CYCLE := ["left", "right", "pull", "kick", "squat", "stand"]
const LIMB_SPEED := 14.0
const LIMB_ACCEL := 400.0
const HEAD_SPEED := 2.0
const HEAD_ACCEL := 20.0
const HOLD_S := 1e9
const SHIFT_M := 0.6
const SHIFT_STEP_M := 0.1


static func run(p: Puppet, sim: IcefallSim, base := Transform3D.IDENTITY) -> void:
	var m := p.memo
	if not m.has("step"):
		init(p, m, base)
	if p.time < m.until:
		return
	if sim.state == "top":
		if sim.top_s > IcefallSim.TOP_REST_S:
			place(p, sim, m, "right", sim.sign_at("next") - sim.lift)
		return
	var what: String = CYCLE[m.step]
	if what == "left" and m.phase == "windup":
		m.dx = good_ice(sim)
	if what in ["left", "right"]:
		place(p, sim, m, what, tip_target(what, 0.0, m.dx))
	elif what == "pull":
		shift(p, m, ["left", "right"], Vector3(-m.dx, -PULL_M, 0), PULL_S)
		m.dx = 0.0
		advance(m)
	elif what == "kick":
		kick(p, sim, m)
	elif what == "squat":
		shift(p, m, ["head", "left", "right"], Vector3(0, -SQUAT_M, 0), SQUAT_S)
		advance(m)
	else:
		# Up to standing height, wherever a fall left the head, the fists staying on their axes.
		shift(p, m, ["head"], Vector3(0, STAND.y - m.goal.head.y, 0), SQUAT_S)
		advance(m)


static func init(p: Puppet, m: Dictionary, base: Transform3D) -> void:
	m.step = 0
	m.phase = "windup"
	m.tries = 0
	m.until = 0.0
	m.dx = 0.0
	m.to_puppet = base.affine_inverse()
	m.goal = {"head": STAND}
	for side in ["left", "right"]:
		m.goal[side] = IcefallSim.hand_for_tip(tip_target(side, -BACKSWING_M))
	for limb: Puppet.Limb in p.hands.values():
		limb.max_speed = LIMB_SPEED
		limb.max_accel = LIMB_ACCEL
	p.head.max_speed = HEAD_SPEED
	p.head.max_accel = HEAD_ACCEL
	p.arm_m = 1.5
	pose(p, m, "head", 0.5)


static func tip_target(side: String, into_m: float, dx := 0.0) -> Vector3:
	return Vector3(dx + SPREAD_M * (-1.0 if side == "left" else 1.0), STAND.y + REACH_M, IcefallSim.WALL_Z - into_m)


# The sideways shift (body frame) for the next placements: both picks in good ice now, and looking a pull ahead,
# then the smallest shift.
static func good_ice(sim: IcefallSim) -> float:
	var best := 0.0
	var best_cost := INF
	var steps := int(SHIFT_M / SHIFT_STEP_M)
	for i in range(-steps, steps + 1):
		var dx := i * SHIFT_STEP_M
		var cost := absf(dx)
		for side in ["left", "right"]:
			var tip := tip_target(side, 0.0, dx) + sim.lift
			cost += 100.0 if absf(tip.x) > IcefallSim.WALL_HALF_W - 0.2 else 0.0
			cost += 10.0 if sim.brittle_at(tip) else 0.0
			cost += 5.0 if sim.brittle_at(tip + Vector3(0, PULL_M + SQUAT_M, 0)) else 0.0
		if cost < best_cost:
			best_cost = cost
			best = dx
	return best


static func advance(m: Dictionary) -> void:
	m.step = (m.step + 1) % CYCLE.size()
	m.phase = "windup"
	m.tries = 0


static func pose(p: Puppet, m: Dictionary, part: String, seconds: float) -> void:
	m.until = p.time + seconds
	if part == "head":
		p.head.goal = m.to_puppet * m.goal.head
		p.head.arrive = p.time + seconds
		return
	p.move_hand(part, m.to_puppet * m.goal[part], p.time + seconds)


static func shift(p: Puppet, m: Dictionary, parts: Array, by: Vector3, seconds: float) -> void:
	for part in parts:
		m.goal[part] = m.goal[part] + by if part == "head" else m.goal[part].translated(by)
		pose(p, m, part, seconds)
	m.until = p.time + seconds + SETTLE_S


# Swings the pick of `side` through body-frame `at`, from BACKSWING_M out to THROUGH_M in.
static func place(p: Puppet, sim: IcefallSim, m: Dictionary, side: String, at: Vector3) -> void:
	match m.phase:
		"windup":
			p.release(side, "grab_click")
			m.goal[side] = IcefallSim.hand_for_tip(at + Vector3.BACK * BACKSWING_M)
			pose(p, m, side, WINDUP_S)
			m.phase = "swing"
		"swing":
			p.press(side, "grab_click", p.time, HOLD_S)
			m.goal[side] = IcefallSim.hand_for_tip(at + Vector3.FORWARD * THROUGH_M)
			pose(p, m, side, SWING_S)
			m.until += SETTLE_S
			m.phase = "check"
		"check":
			m.tries += 1
			if sim.axes[side].stuck or m.tries >= TRIES:
				advance(m)
				return
			m.phase = "windup"


static func kick(p: Puppet, sim: IcefallSim, m: Dictionary) -> void:
	if sim.feet and m.phase == "windup":
		advance(m)
		return
	if m.phase == "windup":
		m.goal.head = m.goal.head + Vector3(0, 0, -LUNGE_M)
		pose(p, m, "head", LUNGE_S)
		m.phase = "back"
		return
	m.goal.head = m.goal.head + Vector3(0, 0, LUNGE_M)
	pose(p, m, "head", 0.3)
	m.until += SETTLE_S
	advance(m)
