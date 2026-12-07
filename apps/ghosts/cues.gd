class_name GhostCues

# What a competent player does, in order of priority: parry a raised arm (the club rides along the strike path
# through the swing), strike an exposed core, whack a wisp (a flat sweep through its predicted crossing point),
# and lean out of the way of a wisp whose moment collides with a higher priority.
const REACH_M := 0.35
const WHACK_PLANE_M := 0.5
const WHACK_HALF_M := 0.25
const WHACK_WINDOW_S := 0.1
const PARRY_LEAD_S := 0.08
const PARRY_S := 0.3
const PARRY_PAD_M := 0.15
const CORE_DELAY_S := 0.3
const CORE_S := 0.3
const CORE_HALF_M := 0.45
const GAP_S := 0.1
const SPARE_S := 0.05
const LEAN_LEAD_S := 0.15
const READY_ARRIVE_S := 0.5
const PRIORITY := {"parry": 0, "core": 1, "whack": 2}


static func run(p: Puppet, app: Node) -> void:
	var world: GhostWorld = app.world
	var hand: String = app.settings.values.hand
	var plans := candidates(p, world, hand)
	plans.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return PRIORITY[a.kind] < PRIORITY[b.kind] or (a.kind == b.kind and a.start < b.start))
	var kept: Array[Dictionary] = []
	var dodges: Array[Dictionary] = []
	for pl in plans:
		if kept.all(func(k: Dictionary) -> bool: return pl.end + GAP_S < k.start or pl.start > k.end + GAP_S):
			kept.append(pl)
		elif pl.kind == "whack":
			dodges.append(pl)
	dodge(p, dodges)
	kept.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.start < b.start)
	if kept.is_empty():
		ready(p, hand)
		return
	p.memo.idle = false
	var next := kept[0]
	var early: bool = p.time < next.start
	p.move_hand(hand, next.from if early else next.to, next.start if early else next.end)


static func candidates(p: Puppet, world: GhostWorld, hand: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var side := 1.0 if hand == "right" else -1.0
	for g: Dictionary in world.ghosts:
		if g.phase == "telegraph" and p.noticed("t%d_%d" % [g.id, g.strikes]):
			out.append(parry(p, world, g))
		if g.phase == "reel" and p.noticed("r%d_%d" % [g.id, g.strikes]):
			out.append(core(p, g, "r%d_%d" % [g.id, g.strikes]))
	for m: Dictionary in world.missiles:
		if m.reflected or not p.noticed("m%d" % m.id):
			continue
		var pl := whack(p, world, m, side)
		if not pl.is_empty():
			out.append(pl)
	return out.filter(func(pl: Dictionary) -> bool: return p.time <= pl.end + SPARE_S)


static func parry(p: Puppet, world: GhostWorld, g: Dictionary) -> Dictionary:
	var swing_at: float = p.time + GhostSim.telegraph_s(world.telegraph_base, world.wave) - g.t
	var mid: Vector3 = (g.strike[0] + g.strike[1]) / 2.0
	var dir: Vector3 = (g.strike[1] - g.strike[0]).normalized()
	var start := swing_at - PARRY_LEAD_S
	return {"kind": "parry", "start": start, "end": start + PARRY_S,
			"from": wand(mid - dir * (GhostSim.ARC_M / 2.0 + PARRY_PAD_M), Vector3.FORWARD),
			"to": wand(mid + dir * (GhostSim.ARC_M / 2.0 + PARRY_PAD_M), Vector3.FORWARD)}


static func core(p: Puppet, g: Dictionary, key: String) -> Dictionary:
	var at: Vector3 = g.pos + Vector3(0.0, GhostSim.CORE_Y, 0.0)
	var start: float = p.first_seen[key] + p.reaction_s + CORE_DELAY_S
	return {"kind": "core", "start": start, "end": start + CORE_S,
			"from": wand(at + Vector3.LEFT * CORE_HALF_M, Vector3.FORWARD), "to": wand(at + Vector3.RIGHT * CORE_HALF_M, Vector3.FORWARD)}


# The club lies across (along x, reaching toward the body) and sweeps forward through the wisp's crossing point.
static func whack(p: Puppet, world: GhostWorld, m: Dictionary, side: float) -> Dictionary:
	var plane_z: float = world.player.z - WHACK_PLANE_M
	if m.vel.z <= 0.0 or m.pos.z >= plane_z:
		return {}
	var t: float = (plane_z - m.pos.z) / m.vel.z
	var at: Vector3 = m.pos + m.vel * t
	if at.distance_to(p.shoulder()) > p.arm_m + REACH_M:
		return {}
	var cross: float = p.time + t
	var axis := Vector3.LEFT * side
	return {"kind": "whack", "id": m.id, "start": cross - WHACK_WINDOW_S, "end": cross + WHACK_WINDOW_S, "at": at,
			"from": wand(at + Vector3.BACK * WHACK_HALF_M, axis), "to": wand(at + Vector3.FORWARD * WHACK_HALF_M, axis)}


static func dodge(p: Puppet, dodges: Array[Dictionary]) -> void:
	if dodges.is_empty():
		p.move_head(Vector3.ZERO, p.time + READY_ARRIVE_S)
		return
	dodges.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.start < b.start)
	var d := dodges[0]
	var away := -1.0 if d.at.x >= p.home.x else 1.0
	p.move_head(Vector3(away * p.lean_m, 0.0, 0.0), d.start - LEAN_LEAD_S)


static func ready(p: Puppet, hand: String) -> void:
	if p.memo.get("idle", false):
		return
	p.memo.idle = true
	var side := 1.0 if hand == "right" else -1.0
	p.move_hand(hand, wand(p.home + Vector3(side * 0.25, -0.25, -0.35), Vector3.FORWARD), p.time + READY_ARRIVE_S)


# The wand that puts the club head's centre at `head` with the club pointing along `axis`.
static func wand(head: Vector3, axis: Vector3) -> Transform3D:
	var z := -axis
	var x := Vector3.UP.cross(z).normalized()
	return Transform3D(Basis(x, z.cross(x), z), head - axis * GhostSim.RING_Z)
