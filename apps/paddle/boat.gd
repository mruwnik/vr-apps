class_name PaddleBoat
extends RefCounted

# A boat on flat water, moved by the paddle's blades. The boat frame has its origin at the seat on the waterline, -Z
# forward, +X right; it only translates and yaws (no pitch or roll). The paddle is the line through the hands,
# extended: a double blade centred between them (kayak), or a single blade below the lower hand (canoe). Each blade
# pushes back on the water by its velocity through its face, over the area under the waterline. Wands carry no blade
# angle, so the face is taken as held the way paddlers hold it: square to the shaft and level (facing along the
# stroke), turning toward the bow as the shaft stands upright (a canoe's forward stroke). Plunging and slicing are free.

const WATER := 1000.0
# A cupped blade held square to its motion; flat plates normal to the flow are 1.2-2.0.
const BLADE_CD := 2.2
const SUBSTEP_S := 1.0 / 480.0
const JUMP_M := 0.4
# An elite sprinter's peak blade force: wands meet no water, so a flick would otherwise push without limit.
const MAX_FORCE_N := 400.0
# Hull resistance: skin friction (drag v^2) plus wave-making that climbs past hull speed (wave v^4). For the kayak,
# 17 N at 2 m/s, 30 N at 2.5 and 51 N at 3 (tank figures for 5 m sea kayaks are 15-20, 25-35 and 45-60 N).
const PRESETS := {
	"kayak": {"mass": 110.0, "inertia": 90.0, "length": 5.2, "beam": 0.55, "drag": 3.0, "wave": 0.3,
			"lateral": 90.0, "lateral_lin": 30.0, "yaw_drag": 250.0, "yaw_lin": 40.0,
			"paddle_m": 2.15, "blade_area": 0.08, "blade_len": 0.46, "double": true},
	"canoe": {"mass": 120.0, "inertia": 110.0, "length": 4.9, "beam": 0.85, "drag": 4.0, "wave": 0.45,
			"lateral": 110.0, "lateral_lin": 40.0, "yaw_drag": 280.0, "yaw_lin": 50.0,
			"paddle_m": 1.45, "blade_area": 0.07, "blade_len": 0.55, "double": false},
}

var kind := "kayak"
var p: Dictionary = PRESETS.kayak
var paddle_m := 2.15
var pos := Vector3.ZERO
var yaw := 0.0
var vel := Vector3.ZERO
var omega := 0.0
# How far the boat moves through the world per metre the physics says (comfort); speeds and forces stay physical.
var travel := 1.0
# The water's velocity where the boat is (a river's current varies over tens of metres, not along a boat).
var stream := Vector3.ZERO
# Per blade, from the last tick: {tip, root, submerged, force (world, on the boat), work (J the paddler put in)}.
var blades: Array = []
var last: Array = []


func _init(boat_kind := "kayak") -> void:
	set_kind(boat_kind)


func set_kind(boat_kind: String) -> void:
	kind = boat_kind
	p = PRESETS[kind]
	paddle_m = p.paddle_m


func turn() -> Basis:
	return Basis(Vector3.UP, yaw)


func forward() -> Vector3:
	return turn() * Vector3.FORWARD


func forward_speed() -> float:
	return (vel - stream).dot(forward())


func transform() -> Transform3D:
	return Transform3D(turn(), pos)


# Blades as [tip, root] in the boat frame from the hands there.
func paddle(left: Vector3, right: Vector3) -> Array:
	if p.double:
		var mid := (left + right) / 2.0
		var axis := (right - left).normalized()
		var half: float = paddle_m / 2.0
		return [[mid - axis * half, mid - axis * (half - p.blade_len)], [mid + axis * half, mid + axis * (half - p.blade_len)]]
	var top := left if left.y > right.y else right
	var low := right if left.y > right.y else left
	var down := (low - top).normalized()
	return [[top + down * paddle_m, top + down * (paddle_m - p.blade_len)]]


# Force of the water on a blade from tip to root (y = 0 is the waterline) moving at `rel` through it, in a boat
# heading `ahead`.
static func blade_force(tip: Vector3, root: Vector3, area: float, rel: Vector3, ahead := Vector3.FORWARD) -> Vector3:
	var under := submerged(tip.y, root.y)
	if under <= 0.0:
		return Vector3.ZERO
	var n := face(root - tip, ahead)
	var v := rel.dot(n)
	return (-0.5 * WATER * BLADE_CD * area * under * v * absf(v) * n).limit_length(MAX_FORCE_N)


static func face(shaft: Vector3, ahead: Vector3) -> Vector3:
	var axis := shaft.normalized()
	var level := axis.cross(Vector3.UP)
	if level.dot(ahead) < 0.0:
		level = -level
	var bow := ahead - axis * ahead.dot(axis)
	return (level + bow * (1.0 - level.length())).normalized()


static func submerged(tip_y: float, root_y: float) -> float:
	if tip_y >= 0.0 and root_y >= 0.0:
		return 0.0
	if tip_y <= 0.0 and root_y <= 0.0:
		return 1.0
	return -minf(tip_y, root_y) / absf(tip_y - root_y)


# Where along tip -> root the middle of the part under water is (0 = tip).
static func wet_middle(tip_y: float, root_y: float) -> float:
	var under := submerged(tip_y, root_y)
	return under / 2.0 if tip_y < root_y else 1.0 - under / 2.0


# One tick: the hands moved to `left` and `right` (boat frame) since the last call.
func step(dt: float, left: Vector3, right: Vector3) -> void:
	var now := paddle(left, right)
	var moved: Array = now.map(func(_b: Array) -> Array: return [Vector3.ZERO, Vector3.ZERO])
	if last.size() == now.size() and dt > 0.0 and not jumped(now):
		for i in now.size():
			moved[i] = [(now[i][0] - last[i][0]) / dt, (now[i][1] - last[i][1]) / dt]
	last = now
	blades = now.map(func(b: Array) -> Dictionary:
		return {"tip": b[0], "root": b[1], "submerged": submerged(b[0].y, b[1].y), "force": Vector3.ZERO, "work": 0.0})
	var n := maxi(1, ceili(dt / SUBSTEP_S - 1e-6))
	for i in n:
		substep(dt / n, now, moved)
	for b: Dictionary in blades:
		b.force /= n


# A blade tip that moved further in one tick than a hand can: wands put down or picked up, or a tracking jump.
func jumped(now: Array) -> bool:
	for i in now.size():
		if now[i][0].distance_to(last[i][0]) > JUMP_M:
			return true
	return false


func substep(h: float, now: Array, moved: Array) -> void:
	var r := turn()
	var force := Vector3.ZERO
	var torque := 0.0
	for i in now.size():
		var tip: Vector3 = now[i][0]
		var root: Vector3 = now[i][1]
		var b: Dictionary = blades[i]
		if b.submerged <= 0.0:
			continue
		var f := wet_middle(tip.y, root.y)
		var at := tip.lerp(root, f)
		var u: Vector3 = r * moved[i][0].lerp(moved[i][1], f)
		var arm := r * at
		var water := vel + Vector3(omega * arm.z, 0.0, -omega * arm.x) - stream
		var push := blade_force(r * tip, r * root, p.blade_area, u + water, r * Vector3.FORWARD)
		var flat := Vector3(push.x, 0.0, push.z)
		force += flat
		torque += arm.cross(flat).y
		b.force += flat
		b.work += -push.dot(u) * h
	var rel := vel - stream
	var fwd := r * Vector3.FORWARD
	var side := r * Vector3.RIGHT
	var a := rel.dot(fwd)
	var s := rel.dot(side)
	force += fwd * -signf(a) * (p.drag * a * a + p.wave * a * a * a * a)
	force += side * -(p.lateral * s * absf(s) + p.lateral_lin * s)
	torque += -(p.yaw_drag * omega * absf(omega) + p.yaw_lin * omega)
	vel += force / p.mass * h
	omega += torque / p.inertia * h
	pos += vel * h * travel
	yaw += omega * h


func state() -> Dictionary:
	return {"kind": kind, "pos": pos, "yaw": yaw, "vel": vel, "omega": omega}
