class_name Hands
extends Node3D

# Low-poly hands on the wands. The trigger (or grab) curls the fingers; crossing trigger_click emits `grab`.

signal grab(side: String, closed: bool)

# Guess, tune in the headset: the aim pose is at the ring, the palm sits back along the handle and a little below.
const PALM_OFFSET := Vector3(0, -0.03, 0.12)
const SKIN := Color(0.87, 0.67, 0.55)
const PALM := Vector3(0.08, 0.03, 0.09)
const SMOOTHING := 20.0
const PULSE := 0.3
# x across the palm (thumb side positive), segment lengths from knuckle outward.
const FINGERS := [
	{"x": 0.030, "len": [0.040, 0.026, 0.020], "w": 0.017},
	{"x": 0.010, "len": [0.044, 0.030, 0.022], "w": 0.018},
	{"x": -0.010, "len": [0.041, 0.028, 0.021], "w": 0.017},
	{"x": -0.030, "len": [0.032, 0.021, 0.017], "w": 0.015},
]
const BEND := [80.0, 90.0, 65.0]
const THUMB := {"len": [0.040, 0.030], "w": 0.019, "spread": 40.0, "bend": [35.0, 55.0]}

var rig: Node3D
# The least curl, for an app whose wands stand for something held (a paddle shaft): the fingers close round it.
var held := 0.0
var last := {}
var state := {}
# True while a side's trigger belongs to something else (the HUD under its pointer): no grab, nor its release.
var gate := func(side: String) -> bool:
	var hud := get_tree().get_first_node_in_group("hud") if is_inside_tree() else null
	return hud != null and hud.captures(side)


func _init(p_rig: Node3D) -> void:
	rig = p_rig
	add_to_group("hands")
	for hand in [rig.left, rig.right]:
		var mesh: Node = hand.get_node_or_null("Mesh")
		if mesh:
			mesh.visible = false
		var side: String = rig.side(hand)
		var joints := []
		state[side] = {"hand": hand, "curl": 0.0, "closed": false, "gated": false, "joints": joints, "model": build(side, joints)}
		hand.add_child(state[side].model)


func _process(delta: float) -> void:
	step(delta)


func curl(side: String) -> float:
	return state[side].curl


func step(delta: float) -> void:
	for side in state:
		var s: Dictionary = state[side]
		var target: float = maxf(maxf(rig.axis(s.hand, "trigger"), rig.axis(s.hand, "grab")), 1.0 if rig.pressed(s.hand, "grab_click") else held)
		s.curl = lerpf(s.curl, target, 1.0 - exp(-SMOOTHING * delta))
		for j in s.joints:
			j.node.rotation.x = -deg_to_rad(j.bend) * s.curl
		var closed: bool = rig.pressed(s.hand, "trigger_click")
		if closed == s.closed:
			continue
		s.closed = closed
		if closed:
			s.gated = gate.call(side)
		if s.gated:
			continue
		last = {"side": side, "closed": closed, "time": Time.get_ticks_msec() / 1000.0, "position": s.model.global_position if s.model.is_inside_tree() else s.model.position}
		rig.pulse(s.hand, PULSE, 0.03)
		grab.emit(side, closed)


# Rebuilds each wand's hand for the hand it is in (body.gd's `swapped`): the thumb goes on that hand's inside.
func hold(swapped: bool) -> void:
	for side in state:
		var s: Dictionary = state[side]
		var joints := []
		s.model.free()
		s.joints = joints
		s.model = build(side if not swapped else ("right" if side == "left" else "left"), joints)
		s.hand.add_child(s.model)


func add_routes(http: Node) -> void:
	http.route("/hands", func(_q: Dictionary) -> Dictionary:
		var out := {}
		for side in state:
			out[side] = {"curl": state[side].curl, "closed": state[side].closed}
		var l := last.duplicate()
		if l.has("position"):
			l.position = [l.position.x, l.position.y, l.position.z]
		out["last"] = l
		return out)


func build(side: String, joints: Array) -> Node3D:
	# Fingers point to -Z like the aim ray, curling toward -Y; the thumb is on the inside (+x on the left hand).
	var thumb_x := 1.0 if side == "left" else -1.0
	var model := Node3D.new()
	model.name = "Hand"
	model.position = PALM_OFFSET
	model.add_child(box(PALM, Vector3.ZERO))
	for f in FINGERS:
		chain(model, Vector3(f.x * thumb_x, 0, -PALM.z / 2), f.len, f.w, BEND, joints, 0.0)
	chain(model, Vector3(thumb_x * PALM.x / 2, -0.004, PALM.z / 4), THUMB.len, THUMB.w, THUMB.bend, joints, thumb_x * THUMB.spread)
	return model


# A chain of joints; each segment is a capsule hanging from its joint toward -Z.
func chain(parent: Node3D, at: Vector3, lens: Array, width: float, bends: Array, joints: Array, spread_deg: float) -> void:
	var node := parent
	for i in lens.size():
		var joint := Node3D.new()
		joint.position = at if i == 0 else Vector3(0, 0, -lens[i - 1])
		if i == 0:
			joint.rotation.y = deg_to_rad(spread_deg)
		node.add_child(joint)
		var seg := MeshInstance3D.new()
		var cap := CapsuleMesh.new()
		cap.radius = width / 2
		cap.height = lens[i] + width * 0.6
		cap.material = material()
		seg.mesh = cap
		seg.rotation.x = PI / 2
		seg.position = Vector3(0, 0, -lens[i] / 2)
		joint.add_child(seg)
		joints.append({"node": joint, "bend": bends[i]})
		node = joint


func box(size: Vector3, at: Vector3) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	b.material = material()
	m.mesh = b
	m.position = at
	return m


func material() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = SKIN
	mat.roughness = 0.8
	return mat
