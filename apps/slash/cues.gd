class_name SlashCues
# What a steady player does: each hand winds up beside its next block, then turns its blade through the block along
# the arrow, the tip crossing the block's centre on the beat; the head steps out of walls and ducks under ceilings.

# The hand stays this far behind the hit plane, so the blade's middle sweeps the block.
const HAND_BACK_M := 0.45
# The blade starts and ends pointing this far either side of the block's centre: about a 100 degree swing.
const SWING_SIDE_M := 0.55
const SWING_S := 0.2
# Out of a wall or under a ceiling this long before its front reaches the head.
const DODGE_LEAD_S := 0.5
const DODGE_SPARE_M := 0.06
const HANDS := {"l": "left", "r": "right"}


static func run(p: Puppet, w: SlashWorld, now: float) -> void:
	for hand: String in HANDS:
		cut(p, w, now, hand)
	p.move_head(dodge(w, now) - p.home, p.time + 0.15)


static func cut(p: Puppet, w: SlashWorld, now: float, hand: String) -> void:
	var key := "cut_" + hand
	var m: Dictionary = p.memo.get(key, {})
	if m.get("phase", "") == "wind" and now >= m.t - SWING_S / 2.0:
		p.move_hand(HANDS[hand], pose(w, m.note, 1.0), p.time + SWING_S)
		m.phase = "swing"
		return
	if not m.is_empty() and now < m.t + SWING_S / 2.0:
		return
	for n: Dictionary in w.notes:
		if n.hand != hand or n.done or n.t < now + SWING_S / 2.0:
			continue
		p.memo[key] = {"phase": "wind", "t": n.t, "note": n}
		p.move_hand(HANDS[hand], pose(w, n, -1.0), p.time + n.t - SWING_S / 2.0 - now)
		return


# The hand at the start (side -1) or end (+1) of the swing through note `n`, its blade (-Z) on a point beside the block.
static func pose(w: SlashWorld, n: Dictionary, side: float) -> Transform3D:
	var dir: Vector2 = SlashSim.DIRS[n.dir] if n.dir >= 0 else SlashSim.DIRS[1]
	var centre := Vector3(SlashSim.cell_x(n.col), SlashSim.ROW_Y[n.row], w.stand_z + SlashSim.HIT_Z)
	var hand_at := centre + Vector3(0.0, 0.0, HAND_BACK_M)
	var aim := centre + Vector3(dir.x, dir.y, 0.0) * SWING_SIDE_M * side
	return Transform3D(Basis.looking_at(aim - hand_at), hand_at)


# Where the head goes: home, or beside a wall and under a ceiling that is about to reach it.
static func dodge(w: SlashWorld, now: float) -> Vector3:
	var at := Vector3(0.0, 1.5, w.stand_z)
	for o: Dictionary in w.obstacles:
		var front := SlashSim.slab_front_z(o.t, now, w.spd)
		if front < -DODGE_LEAD_S * w.spd or front - w.depth(o) > SlashSim.HEAD_R:
			continue
		if o.kind == "wall":
			var xs := SlashSim.slab_x_range(o)
			var clear := SlashSim.HEAD_R + DODGE_SPARE_M
			at.x = xs.y + clear if absf(xs.y + clear) < absf(xs.x - clear) else xs.x - clear
		else:
			at.y = minf(at.y, SlashSim.CEILING_FROM - SlashSim.HEAD_R - DODGE_SPARE_M)
	return at
