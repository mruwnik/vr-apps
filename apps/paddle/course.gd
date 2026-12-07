class_name PaddleCourse
extends RefCounted

# Where you paddle. The lake: a loop of turning buoys (visit them in order, then back through the start). The river:
# a winding channel flowing toward -Z with rapids (faster, narrower, rocky) and a finish line; its banks and rocks stop
# the boat. Positions are world metres on the water plane (y = 0).

const LAKE_BUOYS := [Vector3(0, 0, -250), Vector3(-70, 0, -250), Vector3(-70, 0, 0), Vector3(0, 0, 0)]
const LAKE_START := Vector3(0, 0, 25)
const ROUND_M := 12.0
const LAKE_R := 900.0
const RIVER_M := 1000.0
const RIVER_STEP := 10.0
const RIVER_HALF := 17.0
const RAPIDS := [[230.0, 320.0], [520.0, 600.0], [800.0, 870.0]]
const RAPID_HALF := 11.0
const RAPID_FLOW := 2.2
const CHURN := 1.5
const RAMP_M := 25.0
const START_S := 15.0
const FINISH_S := RIVER_M - 30.0
const HULL_R := 0.35
const BOUNCE := 0.2

var kind := "lake"
var current_ms := 0.8
var centre: Array[Vector3] = []
# Rocks: {at: Vector3, r: float}.
var rocks: Array[Dictionary] = []
var next := 0
var laps := 0
var finished := false
var progress_m := 0.0
var bumps := 0
var hint := 0


func _init(course := "lake", current := 0.8) -> void:
	kind = course
	current_ms = current
	if kind == "river":
		build_river()


func build_river() -> void:
	for i in int(RIVER_M / RIVER_STEP) + 1:
		var s := i * RIVER_STEP
		centre.append(Vector3(35.0 * sin(s / 120.0) + 12.0 * sin(s / 47.0), 0.0, -s))
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for r: Array in RAPIDS:
		var s: float = r[0] + 15.0
		var side := 1.0
		while s < r[1] - 10.0:
			add_rock(s, side * rng.randf_range(0.2, 0.6), rng.randf_range(0.6, 1.3))
			s += rng.randf_range(14.0, 22.0)
			side = -side
	for s in [120.0, 420.0, 700.0, 930.0]:
		add_rock(s, rng.randf_range(-0.5, 0.5), rng.randf_range(1.0, 1.8))


# A rock `across` (share of the half-width, + to the right looking downstream) at s metres downstream.
func add_rock(s: float, across: float, r: float) -> void:
	var c := along(s)
	rocks.append({"at": c.at + c.right * across * half_width(s), "r": r})


func along(s: float) -> Dictionary:
	var i := clampi(int(s / RIVER_STEP), 0, centre.size() - 2)
	var f := clampf(s / RIVER_STEP - i, 0.0, 1.0)
	var tangent := (centre[i + 1] - centre[i]).normalized()
	return {"at": centre[i].lerp(centre[i + 1], f), "tangent": tangent, "right": tangent.cross(Vector3.UP)}


# 0 in flat water, 1 in a rapid, ramped over RAMP_M.
func rapid(s: float) -> float:
	var x := 0.0
	for r: Array in RAPIDS:
		x = maxf(x, smoothstep(r[0] - RAMP_M, r[0], s) * (1.0 - smoothstep(r[1], r[1] + RAMP_M, s)))
	return x


func half_width(s: float) -> float:
	return lerpf(RIVER_HALF, RAPID_HALF, rapid(s))


# The nearest point of the centreline: s (m downstream), offset (m, + right), tangent, half-width.
func locate(at: Vector3) -> Dictionary:
	var best := nearest(at, maxi(0, hint - 6), mini(centre.size() - 1, hint + 6))
	if best.i in [hint - 6, hint + 5]:
		best = nearest(at, 0, centre.size() - 1)
	hint = best.i
	var s: float = (best.i + best.f) * RIVER_STEP
	var c := along(s)
	return {"s": s, "offset": (at - c.at).dot(c.right), "tangent": c.tangent, "right": c.right, "half": half_width(s)}


# The closest centreline segment among [from, to): {i, f (along it)}.
func nearest(at: Vector3, from: int, to: int) -> Dictionary:
	var best := {"d2": INF, "i": from, "f": 0.0}
	for i in range(from, to):
		var a := centre[i]
		var seg := centre[i + 1] - a
		var f := clampf((at - a).dot(seg) / seg.length_squared(), 0.0, 1.0)
		var d2 := at.distance_squared_to(a + seg * f)
		if d2 < best.d2:
			best = {"d2": d2, "i": i, "f": f}
	return best


func flow(at: Vector3) -> Vector3:
	if kind != "river":
		return Vector3.ZERO
	var l := locate(at)
	var across: float = clampf(absf(l.offset) / l.half, 0.0, 1.0)
	return l.tangent * current_ms * lerpf(1.0, RAPID_FLOW, rapid(l.s)) * maxf(0.2, 1.0 - across * across)


# A rapid's water shoves the bow about (rad/s^2), smoothly varying in time.
func churn(at: Vector3, t: float) -> float:
	if kind != "river":
		return 0.0
	return rapid(locate(at).s) * CHURN * sin(t * 1.7) * sin(t * 0.63 + 1.0)


func start_pose() -> Dictionary:
	if kind != "river":
		return {"pos": LAKE_START, "yaw": 0.0}
	var c := along(START_S)
	return {"pos": c.at, "yaw": atan2(-c.tangent.x, -c.tangent.z)}


func reset() -> void:
	next = 0
	laps = 0
	finished = false
	progress_m = 0.0
	bumps = 0
	hint = 0


# Where to head: the next buoy, or the river's line a little downstream.
func aim(at: Vector3) -> Vector3:
	if kind != "river":
		return LAKE_BUOYS[next]
	return along(minf(locate(at).s + 30.0, RIVER_M)).at


# Moves progress on; returns what happened this tick ("buoy", "lap", "finish") or "".
func advance(boat: PaddleBoat) -> String:
	if kind != "river":
		if boat.pos.distance_to(LAKE_BUOYS[next]) > ROUND_M:
			return ""
		next = (next + 1) % LAKE_BUOYS.size()
		if next > 0:
			return "buoy"
		laps += 1
		return "lap"
	progress_m = locate(boat.pos).s
	if finished or progress_m < FINISH_S:
		return ""
	finished = true
	return "finish"


# Keeps the boat off the banks and rocks; true on a bump.
func collide(boat: PaddleBoat) -> bool:
	if kind != "river":
		var out := Vector2(boat.pos.x, boat.pos.z).length() - LAKE_R
		return out > 0.0 and stop(boat, -Vector3(boat.pos.x, 0, boat.pos.z).normalized(), out)
	var hit := false
	var half: float = boat.p.length / 2.0
	for end in [-half, 0.0, half]:
		var at: Vector3 = boat.pos + boat.forward() * end
		var l := locate(at)
		var over: float = absf(l.offset) - (l.half - HULL_R)
		if over > 0.0:
			hit = stop(boat, l.right * -signf(l.offset), over) or hit
		for r in rocks:
			var gap: Vector3 = at - r.at
			gap.y = 0.0
			var inside: float = r.r + HULL_R - gap.length()
			if inside > 0.0:
				hit = stop(boat, gap.normalized(), inside) or hit
	if hit:
		bumps += 1
	return hit


# Pushes the boat `depth` along `normal` and takes away its speed into the obstacle (bouncing a little).
static func stop(boat: PaddleBoat, normal: Vector3, depth: float) -> bool:
	boat.pos += normal * depth
	var into := boat.vel.dot(normal)
	if into < 0.0:
		boat.vel -= normal * into * (1.0 + BOUNCE)
	boat.omega *= 0.5
	return into < -0.05
