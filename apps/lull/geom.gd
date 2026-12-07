class_name LullGeom
extends RefCounted

# Boxes are a Transform3D at their centre (rotation, no scale) plus half extents.


static func box_depth(p: Vector3, xf: Transform3D, half: Vector3) -> float:
	var l := xf.affine_inverse() * p
	return minf(minf(half.x - absf(l.x), half.y - absf(l.y)), half.z - absf(l.z))


# A sphere of radius r at p, moved out through the nearest face if it overlaps the box.
static func push_out_of_box(p: Vector3, r: float, xf: Transform3D, half: Vector3) -> Vector3:
	var l := xf.affine_inverse() * p
	var h := half + Vector3.ONE * r
	var depth := h - l.abs()
	if depth.x <= 0.0 or depth.y <= 0.0 or depth.z <= 0.0:
		return p
	var axis := depth.min_axis_index()
	l[axis] = signf(l[axis]) * h[axis] if l[axis] != 0.0 else h[axis]
	return xf * l


# First touch of segment a->b (thickened by r) with the box, as a share of the way along; -1 if none.
static func segment_box(a: Vector3, b: Vector3, xf: Transform3D, half: Vector3, r := 0.0) -> float:
	var inv := xf.affine_inverse()
	var la := inv * a
	var lb := inv * b
	var h := half + Vector3.ONE * r
	var aabb := AABB(-h, 2.0 * h)
	if aabb.has_point(la):
		return 0.0
	var hit: Variant = aabb.intersects_segment(la, lb)
	if hit == null:
		return -1.0
	return la.distance_to(hit) / maxf(la.distance_to(lb), 1e-9)


# Surface gap between two capsules (negative when they overlap) and the closest point on the second one's axis.
static func capsule_gap(a0: Vector3, b0: Vector3, r0: float, a1: Vector3, b1: Vector3, r1: float) -> Dictionary:
	var pts := Geometry3D.get_closest_points_between_segments(a0, b0, a1, b1)
	return {"gap": pts[0].distance_to(pts[1]) - r0 - r1, "on0": pts[0], "on1": pts[1]}


# A capsule moving from (a0, b0) to (a1, b1) against a still capsule (c, d, rc): the first sampled touch, bisected.
# Samples sit a quarter of the combined radius apart so a fast swing cannot pass through. {} if no touch.
static func sweep_capsule(a0: Vector3, b0: Vector3, a1: Vector3, b1: Vector3, r: float, c: Vector3, d: Vector3, rc: float) -> Dictionary:
	var travel := maxf(a0.distance_to(a1), b0.distance_to(b1))
	var n := clampi(ceili(travel / (0.25 * (r + rc))), 1, 64)
	var at := func(t: float) -> Dictionary:
		var g := capsule_gap(a0.lerp(a1, t), b0.lerp(b1, t), r, c, d, rc)
		g.t = t
		return g
	for i in n + 1:
		var s: Dictionary = at.call(float(i) / n)
		if s.gap > 0.0:
			continue
		var lo := float(i - 1) / n
		for k in 6 if i > 0 else 0:
			var mid: Dictionary = at.call((lo + s.t) / 2.0)
			if mid.gap > 0.0:
				lo = mid.t
			else:
				s = mid
		return s
	return {}


static func box_of(o: Dictionary) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, deg_to_rad(o.get("yaw", 0.0))), vec3(o.at) + Vector3(0, o.size[1] / 2.0, 0))


static func half_of(o: Dictionary) -> Vector3:
	return vec3(o.size) / 2.0


static func vec3(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])
