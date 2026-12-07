class_name SiegeCues

# What a competent player does: for the next unhit bomb, predict where it crosses the plane in front of the
# player, wind the bat up behind that point, and swing through it toward the bomb's catapult, meeting it on the
# side of the bat whose normal the reflection law turns into a lob onto that catapult.
const SWING_HALF_M := 0.5
const SWING_MARGIN := 1.03
const SWING_SPEED := 8.0
const PREDICT_DT := 1.0 / 60.0
const MAX_PREDICT_S := 4.0
const MIN_JERK_PEAK := 1.875
const MIN_JERK_ACCEL := 5.7735
const RETURN_FLIGHT_S := [0.8, 4.7]
const RETURN_SCAN := 40
const REFINE_SPAN_S := 0.6
const REFINE_STEPS := 5
const LEAN_START_M := 0.5
const READY_ARRIVE_S := 0.6
const SPARE_S := 0.05
const CONTACT_U := 0.6


static func run(p: Puppet, app: Node) -> void:
	var world: SiegeWorld = app.world
	var hand: String = app.settings.values.hand
	var bat := {"radius": app.bat.radius, "length": app.bat.length}
	var plans: Dictionary = p.memo.get_or_add("plans", {})
	var live := {}
	for b: Dictionary in world.bombs:
		if b.armed or b.landed or not p.noticed(b.id):
			continue
		live[b.id] = true
		if not plans.has(b.id):
			plans[b.id] = plan(p, world, hand, bat, b)
	for id in plans.keys():
		if not live.has(id):
			plans.erase(id)
	var next := {}
	for pl: Dictionary in plans.values():
		if pl.is_empty() or p.time > pl.end + SPARE_S:
			continue
		if next.is_empty() or pl.cross < next.cross:
			next = pl
	if next.is_empty():
		ready(p, hand, bat)
		return
	p.memo.idle = false
	p.move_head(Vector3(next.lean, 0.0, 0.0), next.start)
	p.move_hand(hand, next.from if p.time < next.start else next.to, next.start if p.time < next.start else next.end)


static func ready(p: Puppet, hand: String, bat: Dictionary) -> void:
	if p.memo.get("idle", false):
		return
	p.memo.idle = true
	var side := 1.0 if hand == "right" else -1.0
	var face := Vector3(0.0, 0.15, -1.0).normalized()
	p.move_head(Vector3.ZERO, p.time + READY_ARRIVE_S)
	p.move_hand(hand, wand(p.home + Vector3(side * 0.3, -0.1, -0.5), face, bat), p.time + READY_ARRIVE_S)


# The wand that holds the bat upright beside `bomb` so that it touches it with the contact normal `normal`.
static func wand(bomb: Vector3, normal: Vector3, bat: Dictionary) -> Transform3D:
	var up := (Vector3.UP - normal * normal.dot(Vector3.UP)).normalized()
	var basis := Basis(up.cross(normal), normal, -up)
	var contact: Vector3 = bomb - normal * (bat.radius + SiegeSim.BOMB_R)
	return Transform3D(basis, contact - up * CONTACT_U * bat.length)


static func crossing(world: SiegeWorld, b: Dictionary) -> Dictionary:
	var plane_z := world.player.z - SiegeWorld.AIM_AHEAD_M
	var s := {"pos": b.pos, "vel": b.vel, "t": 0.0}
	while s.pos.z < plane_z and s.t < MAX_PREDICT_S and s.pos.y > world.ground(s.pos) + SiegeSim.BOMB_R:
		s = ArcheryPhysics.step(s, PREDICT_DT, SiegeSim.bomb_spec(), Vector3.ZERO)
	return s if s.pos.z >= plane_z else {}


# Restitution residual of a return that lands on `target` after flight t: zero when a face normal exists that
# reflects the bomb onto that lob. Its sign changes across the right flight time.
static func residual(at: Vector3, v_rel: Vector3, v_head: Vector3, target: Vector3, t: float, drag: bool) -> float:
	var v_out := SiegeSim.solve_lob(at, target, t) if drag else (target - at) / t + Vector3(0.0, 0.5 * ArcheryPhysics.GRAVITY * t, 0.0)
	var m := v_rel - (v_out - v_head)
	return (m.length_squared() - (1.0 + SiegeSim.RESTITUTION) * v_rel.dot(m)) / maxf(m.length_squared(), 1e-6)


# The face normal that, for a head moving at v_head, reflects the bomb onto a lob that lands on `target`.
# A drag-free scan finds the flight time, bisection with the drag-corrected lob refines it.
static func return_normal(at: Vector3, v_bomb: Vector3, v_head: Vector3, target: Vector3) -> Vector3:
	var v_rel := v_bomb - v_head
	var best := INF
	var t0: float = RETURN_FLIGHT_S[0]
	for k in RETURN_SCAN:
		var t: float = lerpf(RETURN_FLIGHT_S[0], RETURN_FLIGHT_S[1], float(k) / (RETURN_SCAN - 1))
		var err := absf(residual(at, v_rel, v_head, target, t, false))
		if err < best:
			best = err
			t0 = t
	var lo := t0 - REFINE_SPAN_S
	var hi := t0 + REFINE_SPAN_S
	var r_lo := residual(at, v_rel, v_head, target, lo, true)
	var r_hi := residual(at, v_rel, v_head, target, hi, true)
	var t := t0
	if r_lo * r_hi < 0.0:
		for i in REFINE_STEPS:
			t = (lo + hi) / 2.0
			var r := residual(at, v_rel, v_head, target, t, true)
			if r * r_lo > 0.0:
				lo = t
			else:
				hi = t
	var v_out := SiegeSim.solve_lob(at, target, t)
	return -(v_rel - (v_out - v_head)).normalized()


static func plan(p: Puppet, world: SiegeWorld, hand: String, bat: Dictionary, b: Dictionary) -> Dictionary:
	var hit := crossing(world, b)
	if hit.is_empty():
		return {}
	var limb: Puppet.Limb = p.hands[hand]
	var foe := world.catapult(b.get("cat", -1))
	var standing := world.alive()
	if foe.get("hp", 0) <= 0 and not standing.is_empty():
		foe = standing[0]
	if foe.is_empty():
		return {}
	var target: Vector3 = foe.pos + Vector3(0.0, 0.6, 0.0)
	var span := 2.0 * SWING_HALF_M
	var swing_s := SWING_MARGIN * maxf(MIN_JERK_PEAK * span / minf(SWING_SPEED, limb.max_speed), sqrt(MIN_JERK_ACCEL * span / limb.max_accel))
	var along := Vector3(target.x - hit.pos.x, 0.0, target.z - hit.pos.z).normalized()
	var v_head := along * MIN_JERK_PEAK * span / swing_s
	var normal := return_normal(hit.pos, hit.vel, v_head, target)
	var cross: float = p.time + hit.t
	var offset: float = hit.pos.x - p.home.x
	return {"cross": cross, "start": cross - swing_s / 2.0, "end": cross + swing_s / 2.0,
			"from": wand(hit.pos - along * SWING_HALF_M, normal, bat), "to": wand(hit.pos + along * SWING_HALF_M, normal, bat),
			"lean": clampf(offset - signf(offset) * LEAN_START_M, -p.lean_m, p.lean_m) if absf(offset) > LEAN_START_M else 0.0}
