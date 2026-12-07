class_name WeaveCues
# What a quick, steady player does: the head follows a WeaveDodger through the threats it has seen (within the
# puppet's lean and duck), and the guns take turns shooting the next enemy that is up, on the next beat far enough
# ahead to aim.

const AIM_LEAD_S := 0.3
const PRESS_S := 0.08
const HAND_FROM_HEAD := Vector3(0.2, -0.35, -0.35)


static func run(p: Puppet, app: Node) -> void:
	var w: WeaveWorld = app.world
	var t: float = app.clock
	if not p.memo.has("dodger"):
		p.memo.dodger = WeaveDodger.new(app.map.events, w.beat_s, p.lean_m, p.duck_m)
		p.memo.assigned = {}
		p.memo.busy_until = -INF
		p.memo.hand = "right"
	var off: Vector3 = p.memo.dodger.head(t)
	p.move_head(w.stance + off - p.home, p.time + 0.05)
	if t >= p.memo.busy_until:
		shoot_next(p, w, t)


static func shoot_next(p: Puppet, w: WeaveWorld, t: float) -> void:
	var beat := w.nearest_beat(t + AIM_LEAD_S + w.beat_s / 2.0)
	if beat < t + AIM_LEAD_S:
		beat += w.beat_s
	var best := {}
	for th in w.enemies():
		var needed: int = WeaveSim.HP[th.kind] - int(p.memo.assigned.get(th.id, 0))
		if needed <= 0 or th.t > beat + 0.01 or th.leave_t <= beat or not p.noticed(th.id):
			continue
		if best.is_empty() or th.t < best.t:
			best = th
	if best.is_empty():
		return
	var hand: String = "left" if p.memo.hand == "right" else "right"
	p.memo.hand = hand
	p.memo.assigned[best.id] = int(p.memo.assigned.get(best.id, 0)) + 1
	p.memo.busy_until = beat - w.beat_s * 0.5 + 0.01
	var target := w.stance + WeaveSim.enemy_pos(best, beat, w.beat_s)
	var side := -1.0 if hand == "left" else 1.0
	var at: Vector3 = p.head.goal + Vector3(side * HAND_FROM_HEAD.x, HAND_FROM_HEAD.y, HAND_FROM_HEAD.z)
	p.move_hand(hand, aim_hand(at, target), p.time + (beat - t) - 0.06)
	p.press(hand, "trigger_click", p.time + (beat - t), PRESS_S)


# The hand pose that holds the pistol (PistolPose.frame at the default grip) at `at` with its barrel on `target`.
static func aim_hand(at: Vector3, target: Vector3) -> Transform3D:
	var frame := PistolPose.frame()
	var gun := Basis.looking_at((target - at).normalized())
	var hand_basis := gun * frame.basis.inverse()
	return Transform3D(hand_basis, at - hand_basis * frame.origin)
