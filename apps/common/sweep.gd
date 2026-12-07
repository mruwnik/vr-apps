class_name Sweep

# Hands move up to 0.3 m a frame, more than the things they hit are thick, so every test here takes both ends of
# the frame. A hit is {} or {"t": 0..1 along the frame, "centre": the other body's centre at contact,
# "point": nearest point on the swept shape, "normal": unit vector from that point toward the centre}.
const MIN_STEP_M := 0.005
const MAX_STEPS := 256


# Frame divisions so that no point moves more than half the contact radius between tests.
static func steps(travel: float, radius: float) -> int:
	return clampi(ceili(travel / maxf(0.5 * radius, MIN_STEP_M)), 1, MAX_STEPS)


static func contact(t: float, centre: Vector3, point: Vector3) -> Dictionary:
	var out := centre - point
	return {"t": t, "centre": centre, "point": point, "normal": out.normalized() if not out.is_zero_approx() else Vector3.UP}


# Two moving spheres: relative motion is a straight line, so the first touch is a quadratic, no substeps.
static func sphere_sphere(a0: Vector3, a1: Vector3, ra: float, b0: Vector3, b1: Vector3, rb: float) -> Dictionary:
	var p := b0 - a0
	var v := (b1 - b0) - (a1 - a0)
	var r := ra + rb
	var t := 0.0
	if p.length_squared() > r * r:
		var vv := v.length_squared()
		var pv := p.dot(v)
		var disc := pv * pv - vv * (p.length_squared() - r * r)
		if vv < 1e-12 or disc < 0.0:
			return {}
		t = (-pv - sqrt(disc)) / vv
		if t < 0.0 or t > 1.0:
			return {}
	var a := a0.lerp(a1, t)
	var b := b0.lerp(b1, t)
	return contact(t, b, a + (b - a).normalized() * ra if not b.is_equal_approx(a) else a)


# A segment whose ends move from (a0, b0) to (a1, b1) against a sphere of radius r (add the segment's own radius).
static func segment_sphere(a0: Vector3, b0: Vector3, a1: Vector3, b1: Vector3, c0: Vector3, c1: Vector3, r: float) -> Dictionary:
	var n := steps(maxf(a0.distance_to(a1), b0.distance_to(b1)) + c0.distance_to(c1), r)
	for i in n + 1:
		var t := float(i) / n
		var c := c0.lerp(c1, t)
		var closest := Geometry3D.get_closest_point_to_segment(c, a0.lerp(a1, t), b0.lerp(b1, t))
		if closest.distance_to(c) <= r:
			return contact(t, c, closest)
	return {}


# A flat disc (face normal along the transform's Y) against a sphere.
static func disc_sphere(t0: Transform3D, t1: Transform3D, disc_r: float, s0: Vector3, s1: Vector3, r: float) -> Dictionary:
	var n := steps(t0.origin.distance_to(t1.origin) + s0.distance_to(s1), r)
	for i in n + 1:
		var t := float(i) / n
		var disc := t0.interpolate_with(t1, t)
		var s := s0.lerp(s1, t)
		var local := disc.affine_inverse() * s
		var flat := Vector2(local.x, local.z)
		var rim := flat.limit_length(disc_r)
		var closest := disc * Vector3(rim.x, 0.0, rim.y)
		if closest.distance_to(s) <= r:
			return contact(t, s, closest)
	return {}


static func sphere_box(c0: Vector3, c1: Vector3, r: float, lo: Vector3, hi: Vector3) -> Dictionary:
	var n := steps(c0.distance_to(c1), r)
	for i in n + 1:
		var t := float(i) / n
		var c := c0.lerp(c1, t)
		var closest := c.clamp(lo, hi)
		if closest.distance_to(c) <= r:
			return contact(t, c, closest)
	return {}


static func segment_hits_box(a: Vector3, b: Vector3, lo: Vector3, hi: Vector3) -> bool:
	var d := b - a
	var t0 := 0.0
	var t1 := 1.0
	for i in 3:
		if absf(d[i]) < 1e-9:
			if a[i] < lo[i] or a[i] > hi[i]:
				return false
			continue
		var u := (lo[i] - a[i]) / d[i]
		var v := (hi[i] - a[i]) / d[i]
		t0 = maxf(t0, minf(u, v))
		t1 = minf(t1, maxf(u, v))
		if t0 > t1:
			return false
	return true


# The hit's centre is the box centre and its point the spot on the segment nearest it.
static func segment_box(a0: Vector3, b0: Vector3, a1: Vector3, b1: Vector3, lo: Vector3, hi: Vector3) -> Dictionary:
	var centre := (lo + hi) / 2.0
	var n := steps(maxf(a0.distance_to(a1), b0.distance_to(b1)), 0.5 * minf(minf(hi.x - lo.x, hi.y - lo.y), hi.z - lo.z))
	for i in n + 1:
		var t := float(i) / n
		var a := a0.lerp(a1, t)
		var b := b0.lerp(b1, t)
		if segment_hits_box(a, b, lo, hi):
			return contact(t, centre, Geometry3D.get_closest_point_to_segment(centre, a, b))
	return {}


# A moving segment against a fixed one, within r of each other; the centre is the fixed segment's nearest point.
static func segment_segment(a0: Vector3, b0: Vector3, a1: Vector3, b1: Vector3, p: Vector3, q: Vector3, r: float) -> Dictionary:
	var n := steps(maxf(a0.distance_to(a1), b0.distance_to(b1)), r)
	for i in n + 1:
		var t := float(i) / n
		var near := Geometry3D.get_closest_points_between_segments(a0.lerp(a1, t), b0.lerp(b1, t), p, q)
		if near[0].distance_to(near[1]) <= r:
			return contact(t, near[1], near[0])
	return {}
