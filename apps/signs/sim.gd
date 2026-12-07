class_name SignsSim

# Stroke recognition: the $1 unistroke recogniser (Wobbrock, Wilson, Li 2007) on strokes projected onto
# the plane facing the head. Pure functions, no nodes.
const N := 64
const SIZE := 1.0
const ANGLE := deg_to_rad(45.0)
const PRECISION := deg_to_rad(2.0)
const PHI := 0.5 * (-1.0 + sqrt(5.0))
const HALF_DIAGONAL := 0.5 * sqrt(2.0) * SIZE
const MIN_POINTS := 8
const CIRCLE_POINTS := 48
const CLOSED_STARTS := 8
const CLOSED := ["shield", "frost"]
const MIRRORED := ["bolt"]
# Signs are drawn upright on a vertical plane, so a template only competes for strokes tilted less than this from it.
# Unbounded, a V drawn right to left is a turned 7 and the two can't both be drawn either way.
const MAX_TILT := deg_to_rad(60.0)

static var defs: Dictionary = make_defs()


static func make_defs() -> Dictionary:
	var circle := PackedVector2Array()
	for i in CIRCLE_POINTS + 1:
		var a := PI / 2.0 - TAU * i / CIRCLE_POINTS
		circle.append(Vector2(cos(a), sin(a)) * 0.5)
	return {
		"bolt": PackedVector2Array([Vector2(-0.4, 1.0), Vector2(0.4, 0.66), Vector2(-0.4, 0.33), Vector2(0.4, 0.0)]),
		"shield": circle,
		"fire": PackedVector2Array([Vector2(-0.5, 1.0), Vector2(0.5, 1.0), Vector2(-0.3, 0.0)]),
		"frost": PackedVector2Array([Vector2(0.0, 1.0), Vector2(-0.87, -0.5), Vector2(0.87, -0.5), Vector2(0.0, 1.0)]),
		"quake": PackedVector2Array([Vector2(-0.5, 1.0), Vector2(0.0, 0.0), Vector2(0.5, 1.0)]),
		"firebolt": PackedVector2Array([Vector2(-0.5, 1.0), Vector2(-0.25, 0.0), Vector2(0.0, 0.7), Vector2(0.25, 0.0), Vector2(0.5, 1.0)]),
	}


static func path_length(pts: PackedVector2Array) -> float:
	var d := 0.0
	for i in range(1, pts.size()):
		d += pts[i].distance_to(pts[i - 1])
	return d


static func resample(pts: PackedVector2Array, n: int) -> PackedVector2Array:
	var step := path_length(pts) / (n - 1)
	if step <= 0.0:
		var same := PackedVector2Array()
		same.resize(n)
		same.fill(pts[0])
		return same
	var out := PackedVector2Array([pts[0]])
	var src := pts.duplicate()
	var carried := 0.0
	var i := 1
	while i < src.size():
		var d := src[i - 1].distance_to(src[i])
		if carried + d < step:
			carried += d
			i += 1
			continue
		var q := src[i - 1].lerp(src[i], (step - carried) / d)
		out.append(q)
		src.insert(i, q)
		carried = 0.0
		i += 1
	while out.size() < n:
		out.append(src[-1])
	return out


static func centroid(pts: PackedVector2Array) -> Vector2:
	var c := Vector2.ZERO
	for p in pts:
		c += p
	return c / pts.size()


static func rotate_about_centroid(pts: PackedVector2Array, angle: float) -> PackedVector2Array:
	var c := centroid(pts)
	var out := PackedVector2Array()
	for p in pts:
		out.append(c + (p - c).rotated(angle))
	return out


static func extent(pts: PackedVector2Array) -> Vector2:
	var lo := pts[0]
	var hi := pts[0]
	for p in pts:
		lo = lo.min(p)
		hi = hi.max(p)
	return hi - lo


static func scale_to_square(pts: PackedVector2Array) -> PackedVector2Array:
	var box := extent(pts)
	var out := PackedVector2Array()
	for p in pts:
		out.append(Vector2(p.x * SIZE / maxf(box.x, 1e-9), p.y * SIZE / maxf(box.y, 1e-9)))
	return out


static func translate_to_origin(pts: PackedVector2Array) -> PackedVector2Array:
	var c := centroid(pts)
	var out := PackedVector2Array()
	for p in pts:
		out.append(p - c)
	return out


static func indicative_angle(pts: PackedVector2Array) -> float:
	var r := resample(pts, N)
	var c := centroid(r)
	return atan2(c.y - r[0].y, c.x - r[0].x)


static func normalize(pts: PackedVector2Array) -> PackedVector2Array:
	return translate_to_origin(scale_to_square(rotate_about_centroid(resample(pts, N), -indicative_angle(pts))))


static func shape(sign: String, pts: PackedVector2Array) -> Dictionary:
	return {"sign": sign, "points": normalize(pts), "angle": indicative_angle(pts)}


static func path_distance(a: PackedVector2Array, b: PackedVector2Array) -> float:
	var d := 0.0
	for i in a.size():
		d += a[i].distance_to(b[i])
	return d / a.size()


static func distance_at_angle(pts: PackedVector2Array, tpl: PackedVector2Array, angle: float) -> float:
	var rotated := PackedVector2Array()
	for p in pts:
		rotated.append(p.rotated(angle))
	return path_distance(rotated, tpl)


# Golden-section search over the rotation that best aligns the stroke with the template.
static func distance_at_best_angle(pts: PackedVector2Array, tpl: PackedVector2Array) -> float:
	var a := -ANGLE
	var b := ANGLE
	var x1 := PHI * a + (1.0 - PHI) * b
	var f1 := distance_at_angle(pts, tpl, x1)
	var x2 := (1.0 - PHI) * a + PHI * b
	var f2 := distance_at_angle(pts, tpl, x2)
	while absf(b - a) > PRECISION:
		if f1 < f2:
			b = x2
			x2 = x1
			f2 = f1
			x1 = PHI * a + (1.0 - PHI) * b
			f1 = distance_at_angle(pts, tpl, x1)
		else:
			a = x1
			x1 = x2
			f1 = f2
			x2 = (1.0 - PHI) * a + PHI * b
			f2 = distance_at_angle(pts, tpl, x2)
	return minf(f1, f2)


# --- templates ---

static func mirrored(pts: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in pts:
		out.append(Vector2(-p.x, p.y))
	return out


static func reversed(pts: PackedVector2Array) -> PackedVector2Array:
	var out := pts.duplicate()
	out.reverse()
	return out


# A closed shape can be started anywhere and drawn either way round.
static func closed_variants(pts: PackedVector2Array) -> Array[PackedVector2Array]:
	var ring := resample(pts, N + 1).slice(0, N)
	var out: Array[PackedVector2Array] = []
	for k in CLOSED_STARTS:
		for flip in [false, true]:
			var seq := PackedVector2Array()
			for i in N + 1:
				seq.append(ring[(k * N / CLOSED_STARTS + (-i if flip else i) + N) % N])
			out.append(seq)
	return out


# An open sign can be drawn from either end.
static func open_variants(sign: String) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = [defs[sign], reversed(defs[sign])]
	if sign in MIRRORED:
		out.append_array([mirrored(defs[sign]), reversed(mirrored(defs[sign]))])
	return out


# `extra` maps a sign to trained, already normalised strokes; their tilt is unknown, so they compete at any.
static func template_set(extra := {}) -> Array:
	var out := []
	for sign: String in defs:
		for pts in closed_variants(defs[sign]) if sign in CLOSED else open_variants(sign):
			out.append(shape(sign, pts))
	for sign: String in extra:
		for s: PackedVector2Array in extra[sign]:
			out.append({"sign": sign, "points": s})
	return out


# --- recognition ---

# Best score per sign, highest first.
static func recognize(stroke: PackedVector2Array, templates: Array) -> Array:
	var cand := normalize(stroke)
	var tilt := indicative_angle(stroke)
	var best := {}
	for t: Dictionary in templates:
		if t.has("angle") and absf(angle_difference(tilt, t.angle)) > MAX_TILT:
			continue
		var score := 1.0 - distance_at_best_angle(cand, t.points) / HALF_DIAGONAL
		best[t.sign] = maxf(best.get(t.sign, -1.0), score)
	var ranked := best.keys().map(func(s: String) -> Dictionary: return {"sign": s, "score": best[s]})
	ranked.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.score > b.score)
	return ranked


# The wearer's right and up: the plane is vertical and faces where the head points, so depth wobble drops out.
static func project(pts: PackedVector3Array, forward: Vector3) -> PackedVector2Array:
	var flat := Vector3(forward.x, 0.0, forward.z)
	var normal := (flat if flat.length() > 0.1 else forward).normalized()
	var right := normal.cross(Vector3.UP)
	right = right.normalized() if right.length() > 0.01 else Vector3.RIGHT
	var up := right.cross(normal)
	var out := PackedVector2Array()
	for p in pts:
		out.append(Vector2(p.dot(right), p.dot(up)))
	return out


static func judge(points: PackedVector3Array, forward: Vector3, templates: Array, min_size: float, accept: float) -> Dictionary:
	var out := {"ok": false, "sign": "", "score": 0.0, "size": 0.0, "reason": "short", "ranked": []}
	if points.size() < MIN_POINTS:
		return out
	var flat := project(points, forward)
	var box := extent(flat)
	out.size = maxf(box.x, box.y)
	if out.size < min_size:
		out.reason = "bigger"
		return out
	out.ranked = recognize(flat, templates)
	out.score = out.ranked[0].score
	out.ok = out.score >= accept
	out.reason = "ok" if out.ok else "unclear"
	out.sign = out.ranked[0].sign if out.ok else ""
	return out


# What a stroke that cast nothing tells the wearer.
static func feedback(r: Dictionary) -> String:
	match r.reason:
		"unclear": return "almost: %s?" % r.ranked[0].sign
		"bigger": return "bigger"
	return ""
