class_name SiegeSim

const BOMB_R := 0.08
const BOMB_MASS_KG := 1.0
const BOMB_CD := 0.5
const RESTITUTION := 0.6
const LOB_ITERATIONS := 6
const FLY_STEPS := 180.0
# Sample spacing as a share of the contact radius: a pass that dips less than ~1 mm into it can slip between samples.
const SAMPLE_SHARE := 0.25
const BISECTIONS := 8


static func bomb_spec() -> Dictionary:
	return {"mass_kg": BOMB_MASS_KG, "diameter_m": 2.0 * BOMB_R, "cd": BOMB_CD}


static func position_at(from: Vector3, vel: Vector3, t: float) -> Vector3:
	var dt := t / FLY_STEPS
	var states := ArcheryPhysics.fly(from, vel, bomb_spec(), Vector3.ZERO, func(s: Dictionary) -> bool: return s.t > t - dt * 0.5, dt)
	return states[-1].pos


# The drag-free arc gives the first guess; each iteration feeds the miss at time T back into the velocity.
static func solve_lob(from: Vector3, aim: Vector3, flight_s: float) -> Vector3:
	var v := (aim - from) / flight_s + Vector3(0.0, 0.5 * ArcheryPhysics.GRAVITY * flight_s, 0.0)
	for i in LOB_ITERATIONS:
		v += (aim - position_at(from, v, flight_s)) / flight_s
	return v


static func disc_point(rng: RandomNumberGenerator, radius: float) -> Vector2:
	return Vector2.from_angle(rng.randf() * TAU) * radius * sqrt(rng.randf())


# The bat is a capsule on the wand's -Z from the aim pose's origin (the wand's ring) out to `length`.
static func bat_ends(wand: Transform3D, bat: Dictionary) -> Array[Vector3]:
	return [wand.origin, wand * Vector3(0.0, 0.0, -bat.length)]


# One frame of bat and bomb motion, sampled finely enough that a fast swing cannot tunnel, then bisected to the touch.
# Ends lerp, so the bat turning about the hand is a chord, which is what the point velocity below assumes too.
# Contact: {"t", "bomb", "point", "normal", "u" (0 ring .. 1 tip)}; no contact: {"gap", "bomb", "point"} at the
# closest surface distance.
static func sweep(bat: Dictionary, b0: Vector3, b1: Vector3) -> Dictionary:
	var e0 := bat_ends(bat.from, bat)
	var e1 := bat_ends(bat.to, bat)
	var reach: float = bat.radius + BOMB_R
	var at := func(t: float) -> Dictionary:
		var a := e0[0].lerp(e1[0], t)
		var b := e0[1].lerp(e1[1], t)
		var bomb := b0.lerp(b1, t)
		var point := Geometry3D.get_closest_point_to_segment(bomb, a, b)
		return {"t": t, "bomb": bomb, "point": point, "gap": bomb.distance_to(point) - reach,
				"u": a.distance_to(point) / maxf(a.distance_to(b), 1e-6)}
	var travel := maxf(e0[0].distance_to(e1[0]), e0[1].distance_to(e1[1])) + b0.distance_to(b1)
	var n := clampi(ceili(travel / (SAMPLE_SHARE * reach)), 1, Sweep.MAX_STEPS)
	var closest := {"gap": INF}
	for i in n + 1:
		var s: Dictionary = at.call(float(i) / n)
		if s.gap > 0.0:
			if s.gap < closest.gap:
				closest = s
			continue
		var lo := float(i - 1) / n
		for k in BISECTIONS if i > 0 else 0:
			var mid: Dictionary = at.call((lo + s.t) / 2.0)
			if mid.gap > 0.0:
				lo = mid.t
			else:
				s = mid
		var out: Vector3 = s.bomb - s.point
		s.normal = out.normalized() if out.length() > 1e-6 else (b0 - b1).normalized()
		return s
	return {"gap": closest.gap, "bomb": closest.get("bomb"), "point": closest.get("point")}


# Velocity of the bat's surface at the contact over this frame: hand motion plus the turn times the lever arm.
static func point_velocity(bat: Dictionary, u: float) -> Vector3:
	var e0 := bat_ends(bat.from, bat)
	var e1 := bat_ends(bat.to, bat)
	return (e1[0].lerp(e1[1], u) - e0[0].lerp(e0[1], u)) / bat.dt


static func reflect(v_bomb: Vector3, v_bat: Vector3, normal: Vector3, e := RESTITUTION) -> Vector3:
	var v_rel := v_bomb - v_bat
	return v_bat + v_rel - (1.0 + e) * v_rel.dot(normal) * normal


static func box_distance(p: Vector3, lo: Vector3, hi: Vector3) -> float:
	return (p - p.clamp(lo, hi)).length()
