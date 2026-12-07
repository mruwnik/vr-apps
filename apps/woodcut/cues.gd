class_name WoodcutCues

# A competent woodcutter with the felling axe: walk to the cut, wind up out of the wood, swing the head through
# the cut point at 12 m/s. Notch floor and roof alternate until the notch is deep, then the back cut, then rounds.
# Hands only translate during a swing, so the head follows the line the hands do.
const SWING_SPEED := 12.0
const SPAN_M := 1.4
const SPLIT_SPAN_M := 0.9
const HAND_GAP_M := 0.35
const STAND_M := 0.35
const WINDUP_S := 0.5
const TRIGGER_HOLD_S := 2.0
const SETTLED_M := 0.05
const FLOOR_Y := 0.85
const ROOF_Y := 1.0
const NOTCH_TARGET_M := 0.15
const BACK_RISE_M := 0.05
const AIM_TOL_M := 0.06
const LUNGE_ARM_M := 1.8
const ROLL_NOISE_DEG := 2.0
const LIMB_SPEED := 14.0
const LIMB_ACCEL := 400.0
const WALK_MPS := 2.0
const WALK_RADIUS_M := 3.0
# Where along the edge each swing lands, as fractions of the trunk radius: the haft needs room, so cuts are chopped
# across the trunk, from the haft's side over to the head's.
const ACROSS := [-0.8, -0.55, -0.3, 0.0, 0.3, 0.55]


static func run(p: Puppet, app: Node) -> void:
	var m := p.memo
	if not m.has("init"):
		init(p, m)
	match m.state:
		"idle":
			begin(p, app, m)
		"walk":
			if p.head.pos.distance_to(p.head.goal) < SETTLED_M:
				windup(p, m)
		"windup":
			if p.settled("left") and p.settled("right"):
				swing(p, m)
		"swing":
			if p.time >= m.until:
				p.release("left", "trigger_click")
				p.release("right", "trigger_click")
				m.state = "idle"


static func init(p: Puppet, m: Dictionary) -> void:
	m.init = true
	m.state = "idle"
	p.lean_m = WALK_RADIUS_M
	p.arm_m = LUNGE_ARM_M
	p.head.max_speed = WALK_MPS
	for limb: Puppet.Limb in p.hands.values():
		limb.max_speed = LIMB_SPEED
		limb.max_accel = LIMB_ACCEL


# The deepest kerf of this kind near that bearing and height: a woodcutter aims into the cut already there.
static func find(sim: WoodcutSim, kind: String, bearing: float, y: float) -> Dictionary:
	var best := {}
	for k: Dictionary in sim.kerfs:
		if k.kind != kind or absf(WoodcutSim.diff_deg(k.bearing, bearing)) > 10.0 or absf(k.point.y - y) > AIM_TOL_M:
			continue
		if best.is_empty() or k.depth > best.depth:
			best = k
	return best


static func plan_tree(sim: WoodcutSim, m: Dictionary) -> Dictionary:
	var notch := sim.notch()
	var floor_k := find(sim, "flat", sim.marker_deg, FLOOR_Y)
	var roof_k := find(sim, "diag", sim.marker_deg, ROOF_Y)
	var bearing := sim.marker_deg
	var y: float = floor_k.point.y if not floor_k.is_empty() else FLOOR_Y
	var roof: bool = floor_k.get("depth", 0.0) > roof_k.get("depth", 0.0)
	if notch.get("depth", 0.0) >= NOTCH_TARGET_M:
		bearing += 180.0
		roof = false
		y = notch.floor_y + BACK_RISE_M
		var existing := find(sim, "flat", bearing, y)
		y = existing.point.y if not existing.is_empty() else y
	elif roof:
		y = roof_k.point.y if not roof_k.is_empty() else ROOF_Y
	var out := WoodcutSim.bearing_dir(bearing)
	var dir := (-out + Vector3.DOWN).normalized() if roof else -out
	var along := Vector3.UP.cross(out)
	m.across = (m.get("across", -1) + 1) % ACROSS.size()
	var lateral: float = ACROSS[m.across] * sim.radius
	var point := sim.centre + along * lateral + out * sqrt(sim.radius * sim.radius - lateral * lateral) + Vector3(0.0, y, 0.0)
	return {"point": point, "dir": dir, "d": along, "away": out, "span": SPAN_M}


static func plan_round(sim: WoodcutSim) -> Dictionary:
	var r: Dictionary = sim.rounds[0]
	var g := WoodcutSim.bearing_dir(r.grain_deg)
	var side := Vector3.UP.cross(g)
	var point: Vector3 = WoodcutSim.BLOCK_CENTRE + side * r.shift + Vector3(0.0, WoodcutSim.ROUND_TOP, 0.0)
	var toward_player := side * signf(side.dot(-point))
	return {"point": point, "dir": Vector3.DOWN, "d": g, "away": toward_player, "span": SPLIT_SPAN_M}


static func begin(p: Puppet, app: Node, m: Dictionary) -> void:
	var sim: WoodcutSim = app.sim
	if sim.phase not in ["standing", "splitting"]:
		return
	var plan := plan_tree(sim, m) if sim.phase == "standing" else plan_round(sim)
	var dir: Vector3 = p.aim_jitter() * plan.dir
	var roll := Basis(dir, p.rng.randfn() * deg_to_rad(ROLL_NOISE_DEG))
	var d: Vector3 = roll * plan.d
	var frame := WoodcutSim.axe_basis(d, d.cross(dir))
	var half: float = plan.span / 2.0
	m.start = hand_positions(plan.point - dir * half, dir, d)
	m.end = hand_positions(plan.point + dir * half, dir, d)
	m.basis = frame * app.axe.grip.inverse()
	m.lead = app.settings.values.hand
	m.rear = "left" if m.lead == "right" else "right"
	m.t = plan.span / (SWING_SPEED / 1.875)
	var stand: Vector3 = m.start.rear + plan.away * STAND_M
	p.move_head(Vector3(stand.x, 0.0, stand.z) - p.home, p.time + (stand - p.head.pos).length() / WALK_MPS)
	m.state = "walk"


# Hand positions that put the edge midpoint at `edge`: head behind it by the bit, rear hand 0.9 m back along the handle.
static func hand_positions(edge: Vector3, dir: Vector3, d: Vector3) -> Dictionary:
	var head := edge - dir * WoodcutSim.BIT_M
	var rear := head - d * WoodcutSim.HANDLE_FELLING_M
	return {"rear": rear, "lead": rear + d * HAND_GAP_M}


static func put(p: Puppet, m: Dictionary, at: Dictionary, arrive: float) -> void:
	p.move_hand(m.rear, Transform3D(m.basis, at.rear), arrive)
	p.move_hand(m.lead, Transform3D(m.basis, at.lead), arrive)


static func windup(p: Puppet, m: Dictionary) -> void:
	put(p, m, m.start, p.time + WINDUP_S)
	m.state = "windup"


static func swing(p: Puppet, m: Dictionary) -> void:
	p.press("left", "trigger_click", p.time, TRIGGER_HOLD_S)
	p.press("right", "trigger_click", p.time, TRIGGER_HOLD_S)
	put(p, m, m.end, p.time + m.t)
	m.until = p.time + m.t
	m.state = "swing"
