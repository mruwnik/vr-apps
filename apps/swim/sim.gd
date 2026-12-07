class_name SwimSim
extends RefCounted

# The room rides with the swimmer: its anchor (the shoulders when the swimmer faced the water, `face`) is held at
# body.pos, so the water surface (world y = 0) is the room's plane at shoulder height when floating. Each hand is a
# paddle: the water pushes on it against its velocity through the water (the hand's motion in the room plus the
# body's), mostly along the palm's normal (a flat plate) and a little whatever way it faces (fist and forearm). A hand
# above the surface feels nothing. The sum drives the body (water.gd). Under water, or diving, the forward push turns
# up or down with the head's pitch: look where you want to go.

const RHO := 1000.0
# Drag coefficient times area: hand and forearm as a plate (Cd ~1.1 on ~0.065 m2), and what pushes whatever its angle.
const PLATE_CDA := 0.07
const ROUND_CDA := 0.006
# Standing, a pull runs down where a lying swimmer's runs back: only this share of the hands' vertical push counts,
# and none at the surface, where it would bob the view at every stroke.
const VERTICAL_SHARE := 0.3
const FACE_S := 0.5
const MAX_PITCH := deg_to_rad(60.0)
const STEER_DEPTH := 0.5
# Where the eyes are when floating: the anchor is this far below them.
const SHOULDER_DROP := 0.25

var body := SwimBody.new()
var strokes := SwimStrokes.new()
var anchor := Vector3(0.0, 1.35, 0.0)
var room_yaw := 0.0
var face_yaw := 0.0
# "palm": the wand's side (the palm's normal in a fist around it); "flat": its top face.
var paddle := "palm"
var area := 1.0
var shoulder_drop := SHOULDER_DROP
var floor_y := -INF
var time := 0.0
var last := {}
var hands := {"left": {"force": Vector3.ZERO, "wet": false}, "right": {"force": Vector3.ZERO, "wet": false}}
var thrust := Vector3.ZERO
var eye := Vector3.ZERO
# Set by turn_around (for the comfort vignette), cleared by the app.
var turned := 0.0
var completed: Array[Dictionary] = []


static func yaw_of(b: Basis) -> float:
	var f := -b.z
	return atan2(-f.x, -f.z)


static func paddle_force(u: Vector3, normal: Vector3) -> Vector3:
	var n := normal.normalized()
	var un := u.dot(n)
	return -0.5 * RHO * (PLATE_CDA * un * absf(un) * n + ROUND_CDA * u.length() * u)


func normal_of(b: Basis) -> Vector3:
	return b.y if paddle == "flat" else b.x


# Takes the head's pose (room frame) as the floating pose: its shoulders become the anchor.
func face(head: Transform3D) -> void:
	anchor = head.origin + Vector3.DOWN * shoulder_drop
	face_yaw = yaw_of(head.basis)
	last.clear()


func place() -> Transform3D:
	var r := Basis(Vector3.UP, room_yaw)
	return Transform3D(r, body.pos - r * anchor)


# At a wall: the room turns half round about the anchor and the swimmer pushes off at least `push` m/s.
func turn_around(push: float) -> void:
	room_yaw = wrapf(room_yaw + PI, -PI, PI)
	turned += PI
	var flat := Basis(Vector3.UP, PI) * Vector3(body.vel.x, 0.0, body.vel.z)
	var ahead := Basis(Vector3.UP, room_yaw + face_yaw) * Vector3.FORWARD
	body.vel = (flat if flat.length() > 0.1 else ahead).normalized() * maxf(flat.length(), push)
	body.heading = room_yaw + face_yaw
	last.clear()


# Poses in the room's frame (tracking space under the rig's origin).
func step(dt: float, head: Transform3D, left: Transform3D, right: Transform3D, dive: bool) -> void:
	time += dt
	var to_world := place()
	face_yaw = lerp_angle(face_yaw, yaw_of(head.basis), 1.0 - exp(-dt / FACE_S))
	body.heading = room_yaw + face_yaw
	var r := to_world.basis
	var body_frame := Basis(Vector3.UP, face_yaw).inverse()
	var ahead := body.forward()
	thrust = Vector3.ZERO
	for side in ["left", "right"]:
		var hand: Transform3D = left if side == "left" else right
		var at := hand * Hands.PALM_OFFSET
		var v: Vector3 = (at - last[side]) / dt if last.has(side) else Vector3.ZERO
		last[side] = at
		var u := r * v + body.vel
		var n := r * normal_of(hand.basis)
		var world := to_world * at
		var wet := world.y < 0.0
		var f := paddle_force(u, n) * area if wet else Vector3.ZERO
		var align := absf(u.normalized().dot(n.normalized())) if u.length() > 0.05 else 0.0
		var power := maxf(-f.dot(u), 0.0)
		hands[side] = {"force": f, "wet": wet, "align": align, "power": power, "at": world, "speed": u.length()}
		thrust += f
		var s := strokes.feed(time, side, f.dot(ahead), wet, align, power, body_frame * (at - anchor), dt)
		if not s.is_empty():
			completed.append(s)
	var under := dive or body.pos.y < -STEER_DEPTH
	thrust.y *= VERTICAL_SHARE if under else 0.0
	eye = to_world * head.origin
	if under:
		thrust = steer(thrust, ahead, head.basis)
	body.step(dt, thrust, dive, eye.y)
	if body.pos.y < floor_y:
		body.pos.y = floor_y
		body.vel.y = maxf(body.vel.y, 0.0)


# The forward part of the push points along the head's pitch.
func steer(f: Vector3, ahead: Vector3, head: Basis) -> Vector3:
	var push := f.dot(ahead)
	if push <= 0.0:
		return f
	var pitch := clampf(asin(clampf(-head.z.y, -1.0, 1.0)), -MAX_PITCH, MAX_PITCH)
	return f - ahead * push + (ahead * cos(pitch) + Vector3.UP * sin(pitch)) * push


func depth() -> float:
	return -body.pos.y


func speed() -> float:
	return Vector2(body.vel.x, body.vel.z).length()
