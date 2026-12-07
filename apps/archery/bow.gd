extends Node3D

# Child of the bow hand. Riser along local +Y, shooting direction -Z, string toward +Z.
# Arrow rest = this node's origin; nock rest point = rest + brace along +Z.
signal released(origin: Vector3, dir: Vector3, x: float)
signal calibrated(grip: Basis)

const ArrowScript := preload("res://archery/arrow.gd")
const Grips := preload("res://archery/grips.gd")
const GRAB_RADIUS := 0.15
const MIN_X := 0.03
const LIMB_ROOT := 0.12
const FLEX := 0.3 # visual: how far the tips follow the string per metre of draw
# Smoothing on the string hand: continuous haptics measured at 9 mm RMS of extra tracking noise, and the
# arrow's length turns nock noise into tip waggle. 40 ms of lag is invisible on a held aim.
const SMOOTH_S := 0.04
const CLICK_S := 0.08
const JUMP_M := 0.012 # per frame on the bow hand, about 1 m/s: slower is aiming, faster is a pose jump
const STRING_JUMP_M := 0.025 # the draw itself is fast
const PERSIST_S := 0.3
const GLIDE_S := 0.1
const ROT_S := 0.12 # cant smoothing while drawn
var hand_rot := Quaternion.IDENTITY
# The wand is the grip, held ring-down: the riser (bow +Y) runs up the handle (wand +Z) and the
# trigger side (wand -Y) faces the target (bow -Z).
const GRIP := Basis(Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 0))

var spec: Dictionary
var arrow_spec: Dictionary
var string_hand: XRController3D
var rig: Node3D
# The wands' aim poses sit out at the ring; the palm is this far back along the handle (hand-local). On the bow wand
# it is the arrow rest; on the string wand the string sits there, in the hooked fingers.
const PALM := Vector3(0, -0.02, 0.12)
var drawing := false
var was_pressed := false
var limbs: Array[MeshInstance3D] = []
var string := ImmediateMesh.new()
var nocked: Node3D
var fist: Node3D
var hook: Node3D


func _init() -> void:
	add_part(BoxMesh.new(), Vector3(0.03, 0.26, 0.045), Color(0.2, 0.12, 0.07))
	for i in 2:
		limbs.append(add_part(BoxMesh.new(), Vector3(0.022, 0.022, 0.8), Color(0.12, 0.1, 0.09)))
	var line := MeshInstance3D.new()
	line.mesh = string
	line.material_override = ArrowScript.flat(Color(0.95, 0.95, 0.9))
	line.material_override.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	add_child(line)
	add_to_group("hands")


func add_part(mesh: BoxMesh, size: Vector3, color: Color) -> MeshInstance3D:
	mesh.size = size
	mesh.material = ArrowScript.flat(color)
	var n := MeshInstance3D.new()
	n.mesh = mesh
	add_child(n)
	return n


func _ready() -> void:
	top_level = true


func hand() -> Node3D:
	return get_parent() as Node3D


func configure(bow: Dictionary, arrow: Dictionary) -> void:
	spec = bow
	arrow_spec = arrow
	if nocked:
		nocked.queue_free()
	nocked = ArrowScript.make_visual(arrow)
	add_child(nocked)


func rest() -> Vector3:
	return global_position


func nock_rest() -> Vector3:
	return global_position + global_basis.z * spec.brace_m


# The arrow rests beside the riser (side = +-0.02 m, 0 for a compound's centre-shot window). It is drawn
# there and flies where it points; the bow's plane (for the limbs and string) stays on the centre line.
var side := 0.0
# How the bow sits in the wand; GRIP until /grip calibrates it from the wearer's own hold.
var grip := GRIP
var calibrate_on_release := false
var haptics := true
var clicked := false
var palm := Vector3.ZERO


func string_hand_palm() -> Vector3:
	return palm


# Added to the fingers-to-rest distance to give the draw length; /anchor solves it from a held full draw.
var draw_offset_m := 0.0


# The string point. Not the wand's ring: the headset keeps the ring at the ear, 4-8 cm off the eye line, and
# a nock there sent the wearer's shots 1.5-2 m right at 18 m (test_bow).
static func fingers(wand: Transform3D) -> Vector3:
	return wand * PALM


# A spined arrow flies along the string's plane (the archer's paradox), not along its own axis, which points through
# the rest beside the riser, `side` m to the bow's right; it leaves from there.
static func release(nock: Vector3, rest: Vector3, up: Vector3, side: float) -> Dictionary:
	var frame := Basis.looking_at(rest - nock, up)
	return {"origin": rest + frame.x * side, "dir": -frame.z}


func string_hand_raw() -> Vector3:
	return fingers(string_hand.global_transform)


# At full draw: the offset that makes the measured draw equal draw_m.
func solve_anchor(draw_m: float) -> bool:
	draw_offset_m = draw_m - string_hand_raw().distance_to(rest())
	return true


var string_filter := Filters.Settled.new()
var grip_filter := Filters.Settled.new()


func track(delta: float) -> void:
	var raw := string_hand_raw()
	if not drawing:
		string_filter.started = false
		palm = raw
		return
	palm = string_filter.update(raw, delta, STRING_JUMP_M, PERSIST_S, SMOOTH_S)


func draw_x(hand: Vector3) -> float:
	return maxf(hand.distance_to(rest()) + draw_offset_m - spec.brace_m, 0.0)


func rest_side() -> Vector3:
	return rest() + global_basis.x * side


func _physics_process(delta: float) -> void:
	if spec.is_empty() or string_hand == null:
		return
	track(delta)
	var pressed: bool = rig.pressed(string_hand, "trigger_click")
	var hand := string_hand_palm()
	if not drawing and pressed and not was_pressed and hand.distance_to(nock_rest()) < GRAB_RADIUS:
		drawing = true
		clicked = false
	var x := draw_x(hand)
	if drawing and not pressed:
		drawing = false
		if x > MIN_X:
			var shot := release(hand, rest(), global_basis.y, side)
			if calibrate_on_release:
				calibrate_grip(shot.dir)
			released.emit(shot.origin, shot.dir, x)
	was_pressed = pressed
	click(x)


# A clicker, as on a recurve: one pulse the moment the draw reaches the bow's draw length. A continuous
# buzz shook the wand's own tracking.
func click(x: float) -> void:
	if not drawing or not haptics:
		return
	var full: bool = x >= spec.power_stroke_m
	if full and not clicked:
		rig.pulse(string_hand, 1.0, CLICK_S)
	clicked = full


# Visuals follow the hands every rendered frame; the physics tick is slower and would stutter.
func _process(delta: float) -> void:
	if spec.is_empty() or string_hand == null:
		return
	follow(delta)
	var hand := string_hand_palm()
	orient(hand)
	var nock := hand if drawing else nock_rest()
	draw_string(nock, draw_x(hand) if drawing else 0.0)
	place_arrow(nock)
	place_hook(hand)


# The bow follows the hand's filtered palm point: the bow wand jumped up to 4 cm along the lane at full draw
# (one station losing it behind the arm) and snapped back; undrawn it just tracks.
func follow(delta: float) -> void:
	var raw := hand().to_global(PALM)
	if not drawing:
		grip_filter.started = false
		global_position = raw
		return
	global_position = grip_filter.update(raw, delta, JUMP_M, PERSIST_S, GLIDE_S)


# Record the current hold as "bow upright, shooting along dir": the wand's axes are whatever they are.
func calibrate_grip(dir := Vector3.FORWARD) -> Basis:
	calibrate_on_release = false
	grip = hand().global_basis.inverse() * Basis.looking_at(dir, Vector3.UP)
	calibrated.emit(grip)
	return grip


# A drawn string is a torque: the limb tips are tied to the nock, so the bow's plane follows the string
# hand and only canting about the arrow line stays free. Undrawn, the bow just sits in the grip.
func orient(hand: Vector3) -> void:
	if not drawing:
		global_basis = hand().global_basis * grip
		hand_rot = global_basis.get_rotation_quaternion()
		return
	hand_rot = hand_rot.slerp((hand().global_basis * grip).get_rotation_quaternion(), 1.0 - exp(-get_process_delta_time() / ROT_S))
	var up: Vector3 = Basis(hand_rot).y
	var fwd := rest() - hand
	fwd -= up * fwd.dot(up)
	if fwd.length() < 0.05:
		return
	global_basis = Basis.looking_at(fwd, up)


func draw_string(nock: Vector3, x: float) -> void:
	var tip_z: float = spec.brace_m * 0.5 + x * FLEX
	var reach: float = spec.length_m / 2.0
	var tips := [Vector3(0, reach, tip_z), Vector3(0, -reach, tip_z)]
	for i in 2:
		var root := Vector3(0, (1.0 if i == 0 else -1.0) * LIMB_ROOT, 0)
		limbs[i].transform = Transform3D(Basis.looking_at(tips[i] - root, Vector3.RIGHT), (root + tips[i]) / 2.0)
		limbs[i].mesh.size.z = root.distance_to(tips[i])
	string.clear_surfaces()
	string.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
	string.surface_add_vertex(tips[0])
	string.surface_add_vertex(to_local(nock))
	string.surface_add_vertex(tips[1])
	string.surface_end()


# The fist rides on the bow; the drawing hand sits on the string drawn, on its wand otherwise.
func hold(bow_right: bool) -> void:
	if fist and fist.has_meta("right") and fist.get_meta("right") == bow_right:
		return
	for n in [fist, hook]:
		if n:
			n.free()
	var s := 1.0 if bow_right else -1.0
	fist = Grips.bow_fist(s)
	fist.set_meta("right", bow_right)
	add_child(fist)
	hook = Grips.string_hook(-s)
	hook.top_level = true
	add_child(hook)


func place_hook(hand: Vector3) -> void:
	hook.global_transform = Transform3D(global_basis if drawing else string_hand.global_basis, hand)


func place_arrow(nock: Vector3) -> void:
	var toward := rest_side() - nock
	var dir := toward.normalized() if toward.length() > 0.01 else -global_basis.z
	nocked.transform = global_transform.affine_inverse() * Transform3D(ArrowScript.facing(dir), nock + dir * arrow_spec.length_m)
