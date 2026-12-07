class_name WoodcutSim
extends RefCounted

const TREE_H := 12.0
const FALL_S := 2.0
const MARKER_M := 10.0
const MARKER_SPREAD_DEG := 40.0
const AXE_KG := 1.5
const HATCHET_KG := 0.6
const HANDLE_HATCHET_M := 0.5
const HANDLE_FELLING_M := 0.9
const BIT_M := 0.08
const EDGE_HALF_M := 0.06
const MIN_STRIKE_MPS := 2.0
# A clean 15 m/s swing of the 1.5 kg axe in an existing kerf adds 2.5 cm.
const DEPTH_PER_J := 0.025 / (0.5 * AXE_KG * 15.0 * 15.0)
const FRESH_ALIGN := 0.3
const GLANCE_COS := 0.9063 # cos 25 deg
const KERF_PLANE_M := 0.04
const KERF_REACH_M := 0.45
# A kerf's floor is sampled across the blade plane every LATERAL_M out to LATERAL_HALF_M either side of its anchor,
# past the far side of the thickest trunk wherever the anchor is.
const LATERAL_M := 0.01
const LATERAL_HALF_M := 0.6
const LATERAL_N := 121
const FIT_STEPS := 5
# Trunk radius by tree size; medium fells in about 30-60 swings.
const SIZES := {"small": 0.12, "medium": 0.15, "large": 0.25}
const TRUNK_R := 0.15
# The floor of a lateral sample nothing has cut: far enough out that its wedge holds no wood.
const NO_CUT := -1.0
# How far past where the edge stopped a strike's leftover knocks off what the head and haft meet.
const KNOCK_PROBE_M := 0.01
# Share of its bite a misaligned strike spends on the cut's faces.
const GLANCE_CHIPS := 0.5
# Collision tolerance: the drawn axe's own boundary sits exactly on the wedge it carves.
const FIT_EPS_M := 0.0002
const GRAZE := 0.3
const FLAT_NORMAL_Y := 0.94
const DIAG_NORMAL_Y := [0.5, 0.87]
const NOTCH_BEARING_TOL := 40.0
const ROOF_RISE_M := [0.02, 0.5]
const BACK_BEARING_TOL := 45.0
const BACK_RISE_M := [0.0, 0.10]
const FALL_FRACTION := 0.8
const HINGE_MAX_M := 0.03
const BEND_PER_DEG := 0.5
const BEND_MAX_DEG := 20.0
const BLOCK_CENTRE := Vector3(0.9, 0.0, -0.2)
const BLOCK_H := 0.3
const ROUND_H := 0.3
const ROUND_TOP := BLOCK_H + ROUND_H
const ROUND_COUNT := 10
const SPLIT_J := 60.0
const SPLIT_CENTRE_M := 0.03
const SPLIT_VERTICAL := 0.85
const SLAB_DONE_R := 0.08

var radius := TRUNK_R
var centre := Vector3(0, 0, -1)
var marker_deg := 0.0
var kerfs: Array[Dictionary] = []
var phase := "standing"
var swings := 0
var elapsed_s := 0.0
var fall_deg := 0.0
var error_deg := 0.0
var fall_t := 0.0
var rounds: Array[Dictionary] = []
var rounds_done := 0
var rng := RandomNumberGenerator.new()
static var wedge_slope := WoodcutAxeLook.wedge_slope()
static var bodies := {}
# The body point that last blocked a fit, tried first: blocked fits then cost one test.
static var last_blocker := 0


# --- geometry ---

static func bearing_dir(deg: float) -> Vector3:
	return Vector3(sin(deg_to_rad(deg)), 0.0, -cos(deg_to_rad(deg)))


static func bearing_of(dir: Vector3) -> float:
	return rad_to_deg(atan2(dir.x, -dir.z))


static func diff_deg(a: float, b: float) -> float:
	return wrapf(a - b, -180.0, 180.0)


static func plane_entry(p0: Vector3, p1: Vector3, y: float) -> float:
	if p0.y < y or p1.y >= y:
		return -1.0
	return (p0.y - y) / (p0.y - p1.y)


static func fit_velocity(points: Array, dt: float) -> Vector3:
	var n := points.size()
	if n < 2:
		return Vector3.ZERO
	var mid := (n - 1) / 2.0
	var mean: Vector3 = points.reduce(func(a: Vector3, p: Vector3) -> Vector3: return a + p, Vector3.ZERO) / n
	var num := Vector3.ZERO
	var den := 0.0
	for i in n:
		num += (i - mid) * (points[i] - mean)
		den += (i - mid) * (i - mid)
	return num / (den * dt)


# Axe frame: -Z along the handle toward the head, Y the plane the blade cuts in, bit toward -X.
static func axe_basis(handle: Vector3, roll_ref: Vector3) -> Basis:
	var y := (roll_ref - handle * roll_ref.dot(handle)).normalized()
	var z := -handle
	return Basis(y.cross(z), y, z)


# The wand-to-axe basis that makes this swing's plane normal the wand's +Y.
static func calibrated_grip(wand: Basis, handle: Vector3, vel: Vector3) -> Basis:
	return wand.inverse() * axe_basis(handle, handle.cross(vel))


static func mass_of(mode: String) -> float:
	return AXE_KG if mode == "felling" else HATCHET_KG


static func kind_of(normal: Vector3) -> String:
	var y := absf(normal.y)
	if y >= FLAT_NORMAL_Y:
		return "flat"
	return "diag" if y >= DIAG_NORMAL_Y[0] and y <= DIAG_NORMAL_Y[1] else "other"


# --- life cycle ---

func new_tree(marker := NAN, trunk_r := TRUNK_R) -> void:
	radius = trunk_r
	# Fall left or right: both the notch and the back cut then sit on the flanks, a side-step away in a 2 x 1.5 m space.
	var side := 90.0 if rng.randf() < 0.5 else 270.0
	marker_deg = side + rng.randf_range(-MARKER_SPREAD_DEG, MARKER_SPREAD_DEG) if is_nan(marker) else marker
	kerfs.clear()
	rounds.clear()
	phase = "standing"
	swings = 0
	elapsed_s = 0.0
	fall_t = 0.0
	rounds_done = 0
	error_deg = 0.0


func marker_pos() -> Vector3:
	return centre + bearing_dir(marker_deg) * MARKER_M


func advance(dt: float) -> void:
	if phase == "standing" and swings > 0 or phase == "falling":
		elapsed_s += dt
	if phase != "falling":
		return
	fall_t += dt
	if fall_t < FALL_S:
		return
	phase = "splitting"
	for i in ROUND_COUNT:
		rounds.append({"r": radius, "shift": 0.0, "grain_deg": rng.randf() * 180.0})


# --- felling ---

func strike(a0: Vector3, a1: Vector3, vel: Vector3, edge: Vector3, mass: float, handle_m := HANDLE_FELLING_M) -> Dictionary:
	if phase == "standing":
		return chop(a0, a1, vel, edge, mass, handle_m)
	if phase == "splitting":
		return split(a0, a1, vel, edge, mass)
	return {}


# Contact is wood (the trunk less what every kerf removed) meeting any of the edge's three points. A cut bites by
# energy and alignment, but only as deep as the whole axe fits: the head and haft at the strike's end must lie in
# removed wood or outside the trunk. Each strike removes the head's wedge (WoodcutAxeLook.wedge_slope) across the edge.
func chop(a0: Vector3, a1: Vector3, vel: Vector3, edge: Vector3, mass: float, handle_m := HANDLE_FELLING_M) -> Dictionary:
	var best := wood_entry(a0, a1, [Vector3.ZERO, edge * EDGE_HALF_M, -edge * EDGE_HALF_M])
	if best < 0.0:
		return {}
	var pos := a0.lerp(a1, best)
	var out := Vector3(pos.x - centre.x, 0.0, pos.z - centre.z).normalized()
	var speed := vel.length()
	swings += 1
	var plane := edge.cross(vel).normalized()
	var result := {"kind": "glance", "pos": pos, "normal": out, "energy": 0.5 * mass * speed * speed, "speed": speed, "plane": plane, "alignment": 0.0, "added": 0.0}
	# Only a hit on the bark can graze it; inside a cut the blade meets the cut's own faces.
	var on_bark := Vector2(pos.x - centre.x, pos.z - centre.z).length() > radius - 0.01
	if speed < 1e-6 or on_bark and -vel.dot(out) / speed < GRAZE or plane.length() < 0.5:
		return result
	var k := nearest_kerf(pos, plane)
	var align := FRESH_ALIGN
	var fresh := k < 0
	if fresh:
		kerfs.append(new_kerf(pos, plane if plane.y >= 0.0 else -plane, vel))
		k = kerfs.size() - 1
	else:
		align = absf(plane.dot(kerfs[k].normal))
	var kf: Dictionary = kerfs[k]
	var lateral: float = (pos - kf.point).dot(kf.side)
	var haft := -signf(edge.dot(kf.side)) if absf(edge.dot(kf.side)) > 1e-6 else 1.0
	var front := wood_front(kf, lateral)
	var bite: float = DEPTH_PER_J * result.energy * align / kf.zdot
	var before: float = kf.depth
	if not fresh and align < GLANCE_COS:
		knock_off(kf, lateral, haft, front, bite * GLANCE_CHIPS, handle_m)
		measure(kf)
		result.added = kf.depth - before
		check_fall()
		return result
	var reach := deepest_fit(kf, lateral, haft, front, front + bite, handle_m)
	carve_floor(kf, lateral, reach)
	knock_off(kf, lateral, haft, reach, front + bite - reach, handle_m)
	measure(kf)
	var at: Vector3 = kf.point + kf.side * lateral + kf.in * reach
	result.merge({"kind": "cut" if reach > front + 1e-4 else "jam", "alignment": align, "added": kf.depth - before,
			"depth": kf.depth, "kerf": k, "edge_at": at, "into": kf.in}, true)
	check_fall()
	return result


# A kerf's frame: `in` runs into the wood along the swing in the blade plane, `side` along the edge; its bearing faces
# back along `in`. `floor` is how far in (along `in`, from the anchor) the edge has removed wood at each lateral sample;
# `depth` how far the deepest of those reaches into the trunk along the bearing, from the bark at the bearing.
func new_kerf(pos: Vector3, normal: Vector3, vel: Vector3) -> Dictionary:
	var into := (vel - normal * normal.dot(vel)).normalized()
	var out := -Vector3(into.x, 0.0, into.z).normalized()
	var floor := PackedFloat32Array()
	floor.resize(LATERAL_N)
	floor.fill(NO_CUT)
	var side := normal.cross(into)
	return {"point": pos, "normal": normal, "in": into, "side": side, "zdot": maxf(into.dot(-out), 0.3),
			"local": Transform3D(Basis(side, normal, into), pos).affine_inverse(),
			"floor": floor, "top": NO_CUT, "depth": 0.0, "bearing": bearing_of(out), "kind": kind_of(normal)}


static func floor_at(k: Dictionary, u: float) -> float:
	var f := (u + LATERAL_HALF_M) / LATERAL_M
	if f <= 0.0 or f >= LATERAL_N - 1:
		return NO_CUT
	var i := int(f)
	return lerpf(k.floor[i], k.floor[i + 1], f - i)


func wood(p: Vector3) -> bool:
	return not in_wood(PackedVector3Array([p]), AABB(p, Vector3.ZERO), true).is_empty()


# Indices of the points in wood (the trunk less what every kerf took), only the first if `first`. A kerf took the wood
# up to its floor, as wide as the head's wedge at each depth: in the kerf's frame (k.local: x along the edge, y off
# the blade plane, z into the wood) z <= top and |y| <= wedge_slope * (top - z), top = floor_at(x). Points go to each
# frame in one batch and the loop is inlined: per point GDScript is what a strike's collision costs. `box` bounds the
# points; kerfs that can't reach into it are skipped.
func in_wood(points: PackedVector3Array, box: AABB, first := false) -> PackedInt32Array:
	var r2 := radius * radius
	var locals: Array[PackedVector3Array] = []
	var floors: Array[PackedFloat32Array] = []
	for k: Dictionary in kerfs:
		var lb: AABB = k.local * box
		var off := 0.0 if lb.position.y <= 0.0 and lb.end.y >= 0.0 else minf(absf(lb.position.y), absf(lb.end.y))
		if lb.position.z > k.top + FIT_EPS_M or off > wedge_slope * (k.top - lb.position.z) + FIT_EPS_M:
			continue
		locals.append(k.local * points)
		floors.append(k.floor)
	var n := locals.size()
	var hits := PackedInt32Array()
	for i in points.size():
		var p := points[i]
		if p.y < 0.0 or p.y > TREE_H or (p.x - centre.x) * (p.x - centre.x) + (p.z - centre.z) * (p.z - centre.z) >= r2:
			continue
		var j := 0
		while j < n:
			var l: Vector3 = locals[j][i]
			var f := (l.x + LATERAL_HALF_M) / LATERAL_M
			var top := NO_CUT
			if f > 0.0 and f < LATERAL_N - 1:
				var a := int(f)
				top = lerpf(floors[j][a], floors[j][a + 1], f - a)
			if l.z <= top + FIT_EPS_M and absf(l.y) <= wedge_slope * (top - l.z) + FIT_EPS_M:
				break
			j += 1
		if j < n:
			continue
		hits.append(i)
		if first:
			break
	return hits


# How far along p0..p1 (0..1) the first of the points `offsets` from it meets wood, to within a millimetre; -1 if
# none does or one already starts in wood.
func wood_entry(p0: Vector3, p1: Vector3, offsets: Array) -> float:
	var steps := maxi(2, ceili(p0.distance_to(p1) / 0.005))
	var path := PackedVector3Array()
	var box := AABB(p0, Vector3.ZERO).expand(p1)
	for o: Vector3 in offsets:
		box = box.merge(AABB(p0 + o, Vector3.ZERO).expand(p1 + o))
	for i in steps + 1:
		for o: Vector3 in offsets:
			path.append(p0.lerp(p1, float(i) / steps) + o)
	var hit := in_wood(path, box, true)
	if hit.is_empty() or hit[0] < offsets.size():
		return -1.0
	var o: Vector3 = offsets[hit[0] % offsets.size()]
	var lo := float(hit[0] / offsets.size() - 1) / steps
	var hi := lo + 1.0 / steps
	for j in 3:
		var mid := (lo + hi) / 2.0
		if wood(p0.lerp(p1, mid) + o):
			hi = mid
		else:
			lo = mid
	return hi


# How far in (along `in`) the bark is at lateral offset u; INF where the plane misses the trunk there.
func surface_in(k: Dictionary, u: float) -> float:
	var q: Vector3 = k.point + k.side * u - centre
	var o := Vector2(q.x, q.z)
	var dz := Vector2(k.in.x, k.in.z)
	var a := dz.length_squared()
	var b := o.dot(dz)
	var disc := b * b - a * (o.length_squared() - radius * radius)
	return (-b - sqrt(disc)) / a if a > 1e-9 and disc >= 0.0 else INF


# Where the straight edge, centred at `lateral`, first meets wood: the shallowest of the kerf floor or bark beneath it.
func wood_front(k: Dictionary, lateral: float) -> float:
	var front := INF
	for i in range(-6, 7):
		var u := lateral + EDGE_HALF_M * i / 6.0
		front = minf(front, maxf(floor_at(k, u), surface_in(k, u)))
	return front if front < INF else 0.0


# First and last lateral sample the kerf has cut.
static func cut_span(k: Dictionary) -> Vector2i:
	var cut: Array = range(LATERAL_N).filter(func(i: int) -> bool: return k.floor[i] > NO_CUT)
	return Vector2i(cut.front(), cut.back()) if not cut.is_empty() else Vector2i(-1, -1)


# The axe as it sits at the end of a strike: edge midpoint `reach` in along the kerf at `lateral`, blade in the kerf's
# plane, haft trailing toward `haft` (+-1 along `side`).
func axe_pose(k: Dictionary, lateral: float, haft: float, reach: float, handle_m: float) -> Transform3D:
	var x: Vector3 = -k.in
	var z: Vector3 = k.side * haft
	var edge_mid: Vector3 = k.point + k.side * lateral + k.in * reach
	var b := Basis(x, z.cross(x), z)
	return Transform3D(b, edge_mid - b * WoodcutAxe.bit_local(handle_m))


func fits(k: Dictionary, lateral: float, haft: float, reach: float, handle_m: float) -> bool:
	var saved: PackedFloat32Array = k.floor.duplicate()
	var top: float = k.top
	carve_floor(k, lateral, reach)
	var pose := axe_pose(k, lateral, haft, reach, handle_m)
	var points: PackedVector3Array = pose * body(handle_m)
	var hit := PackedInt32Array([last_blocker]) if wood(points[mini(last_blocker, points.size() - 1)]) else in_wood(points, pose * body_box(handle_m), true)
	last_blocker = hit[0] if not hit.is_empty() else last_blocker
	k.floor = saved
	k.top = top
	return hit.is_empty()


func deepest_fit(k: Dictionary, lateral: float, haft: float, front: float, want: float, handle_m: float) -> float:
	if fits(k, lateral, haft, want, handle_m):
		return want
	var lo := front
	var hi := want
	for i in FIT_STEPS:
		var mid := (lo + hi) / 2.0
		if fits(k, lateral, haft, mid, handle_m):
			lo = mid
		else:
			hi = mid
	return lo


func carve_floor(k: Dictionary, lateral: float, reach: float) -> void:
	var lo := ceili((lateral - EDGE_HALF_M + LATERAL_HALF_M) / LATERAL_M - 1e-6)
	var hi := floori((lateral + EDGE_HALF_M + LATERAL_HALF_M) / LATERAL_M + 1e-6)
	for i in range(maxi(lo, 0), mini(hi, LATERAL_N - 1) + 1):
		raise(k, i, reach)


func raise(k: Dictionary, i: int, to: float) -> void:
	k.floor[i] = maxf(k.floor[i], to)
	k.top = maxf(k.top, to)


# What a strike had left after the edge stopped goes into the wood the head and haft met a little deeper: each blocking
# point's lateral sample gets its floor raised by up to `bite`, toward taking that point out. So every strike makes room.
func knock_off(k: Dictionary, lateral: float, haft: float, reach: float, bite: float, handle_m: float) -> void:
	if bite <= 0.0:
		return
	var pose := axe_pose(k, lateral, haft, reach + KNOCK_PROBE_M, handle_m)
	var points: PackedVector3Array = pose * body(handle_m)
	var need := {}
	for h in in_wood(points, pose * body_box(handle_m)):
		var l: Vector3 = k.local * points[h]
		var f := (l.x + LATERAL_HALF_M) / LATERAL_M
		var top: float = l.z + absf(l.y) / wedge_slope + FIT_EPS_M
		for i in [floori(f), floori(f) + 1]:
			if i >= 0 and i < LATERAL_N:
				need[i] = maxf(need.get(i, NO_CUT), top)
	for i: int in need:
		var from := maxf(k.floor[i], surface_in(k, i * LATERAL_M - LATERAL_HALF_M))
		raise(k, i, minf(need[i], from + bite))


static func body(handle_m: float) -> PackedVector3Array:
	if not bodies.has(handle_m):
		var points := PackedVector3Array(WoodcutAxeLook.body_points(handle_m))
		var box := AABB(points[0], Vector3.ZERO)
		for q in points:
			box = box.expand(q)
		bodies[handle_m] = [points, box]
	return bodies[handle_m][0]


static func body_box(handle_m: float) -> AABB:
	body(handle_m)
	return bodies[handle_m][1]


func carve(k: Dictionary, lateral: float, reach: float) -> void:
	carve_floor(k, lateral, reach)
	measure(k)


func measure(k: Dictionary) -> void:
	var out := bearing_dir(k.bearing)
	var deepest := 0.0
	for i in LATERAL_N:
		if k.floor[i] == NO_CUT:
			continue
		var p: Vector3 = k.point + k.side * (i * LATERAL_M - LATERAL_HALF_M) + k.in * k.floor[i] - centre
		if p.x * p.x + p.z * p.z >= radius * radius:
			continue
		deepest = maxf(deepest, radius - Vector3(p.x, 0.0, p.z).dot(out))
	k.depth = minf(deepest, 2.0 * radius)


# The kerf the impact continues: close to its plane and anchor, the best aligned of those; -1 starts a new one.
func nearest_kerf(pos: Vector3, plane: Vector3) -> int:
	var best := -1
	var best_align := -1.0
	for i in kerfs.size():
		var k: Dictionary = kerfs[i]
		if absf((pos - k.point).dot(k.normal)) > KERF_PLANE_M or pos.distance_to(k.point) > KERF_REACH_M:
			continue
		var align := absf(plane.dot(k.normal))
		if align > best_align:
			best = i
			best_align = align
	return best


func notch() -> Dictionary:
	var best := {}
	for f in kerfs:
		if f.kind != "flat":
			continue
		for r in kerfs:
			var rise: float = r.point.y - f.point.y
			if r.kind != "diag" or absf(diff_deg(r.bearing, f.bearing)) > NOTCH_BEARING_TOL:
				continue
			if r.normal.dot(bearing_dir(r.bearing)) >= 0.0 or rise < ROOF_RISE_M[0] or rise > ROOF_RISE_M[1]:
				continue
			var depth := minf(f.depth, r.depth)
			if best.is_empty() or depth > best.depth:
				best = {"depth": depth, "bearing": f.bearing + diff_deg(r.bearing, f.bearing) / 2.0, "floor_y": f.point.y}
	return best


func back(n := notch()) -> Dictionary:
	var best := {}
	for k in kerfs:
		var rise: float = k.point.y - n.get("floor_y", 0.0)
		if n.is_empty() or k.kind != "flat" or rise < BACK_RISE_M[0] or rise > BACK_RISE_M[1]:
			continue
		if absf(diff_deg(k.bearing, n.bearing + 180.0)) > BACK_BEARING_TOL:
			continue
		if best.is_empty() or k.depth > best.depth:
			best = {"depth": k.depth, "bearing": k.bearing}
	return best


func hinge(n := notch(), b := back()) -> float:
	return 2.0 * radius - n.get("depth", 0.0) - b.get("depth", 0.0)


# The tree pivots on the thinner side of the hinge: a back cut offset to one side leaves that side's wood
# thinner, so it falls toward the other side of the line through the notch.
func check_fall() -> void:
	var n := notch()
	var b := back(n)
	if phase != "standing" or n.is_empty() or b.is_empty():
		return
	var cut_through: float = n.depth + b.depth
	if cut_through < FALL_FRACTION * 2.0 * radius or hinge(n, b) >= HINGE_MAX_M:
		return
	var skew := diff_deg(b.bearing, n.bearing + 180.0)
	fall_deg = n.bearing + clampf(-BEND_PER_DEG * skew, -BEND_MAX_DEG, BEND_MAX_DEG)
	error_deg = absf(diff_deg(fall_deg, marker_deg))
	phase = "falling"


# --- splitting ---

func split(a0: Vector3, a1: Vector3, vel: Vector3, edge: Vector3, mass: float) -> Dictionary:
	if rounds.is_empty():
		return {}
	var r: Dictionary = rounds[0]
	var g := bearing_dir(r.grain_deg)
	var side := Vector3.UP.cross(g)
	var hit := {}
	for off in [0.0, EDGE_HALF_M, -EDGE_HALF_M]:
		var s := plane_entry(a0 + edge * off, a1 + edge * off, ROUND_TOP)
		if s < 0.0:
			continue
		var local: Vector3 = (a0 + edge * off).lerp(a1 + edge * off, s) - BLOCK_CENTRE - side * r.shift
		if Vector2(local.dot(g), local.dot(side)).length() < r.r:
			hit = {"lat": local.dot(side), "pos": BLOCK_CENTRE + local + side * r.shift}
			break
	if hit.is_empty():
		return {}
	var speed := vel.length()
	var flat := Vector3(edge.x, 0.0, edge.z)
	var energy := 0.5 * mass * speed * speed
	var result := {"kind": "bounce", "pos": hit.pos, "energy": energy, "speed": speed}
	if speed < 1e-6 or -vel.y / speed < SPLIT_VERTICAL or energy < SPLIT_J:
		return result
	if flat.length() < 1e-6 or absf(flat.normalized().dot(g)) < GLANCE_COS:
		return result
	var lat: float = hit.lat
	result.lat = lat
	if absf(lat) <= SPLIT_CENTRE_M:
		result.kind = "split"
		finish_round()
		return result
	result.kind = "slab"
	r.shift -= signf(lat) * (r.r - absf(lat)) / 2.0
	r.r = (r.r + absf(lat)) / 2.0
	if r.r < SLAB_DONE_R:
		finish_round()
	return result


func finish_round() -> void:
	rounds.pop_front()
	rounds_done += 1
	if rounds.is_empty():
		phase = "done"


func state() -> Dictionary:
	var n := notch()
	return {"phase": phase, "swings": swings, "elapsed_s": elapsed_s, "radius": radius, "marker_deg": marker_deg,
			"kerfs": kerfs.map(func(k: Dictionary) -> Dictionary: return {"y": k.point.y, "bearing": k.bearing, "kind": k.kind,
					"depth": k.depth, "normal": [k.normal.x, k.normal.y, k.normal.z]}),
			"notch_depth": n.get("depth", 0.0), "back_depth": back().get("depth", 0.0), "hinge": hinge(),
			"fall_deg": fall_deg if phase != "standing" else null, "error_deg": error_deg if phase != "standing" else null,
			"rounds_left": rounds.size(), "rounds_done": rounds_done,
			"round": {} if rounds.is_empty() else rounds[0]}
