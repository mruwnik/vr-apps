extends Node3D

# Child of the club hand. The head capsule's centre is the node origin; the wand's -Z runs along the club.
const HEAD_FROM_WAND := Vector3(0.0, 0.0, -GhostSim.RING_Z)
const JUMP_M := 0.5
const PERSIST_S := 0.3
const GLIDE_S := 0.1
const EURO_BETA := 10.0
const PULSE_S := 0.08
const WOOD := Color(0.5, 0.34, 0.18)
const IRON := Color(0.55, 0.55, 0.6)

var haptics := true
var rig: Node3D
var filter := Filters.Settled.new()
var history: Array[Vector3] = []
var pose := Transform3D.IDENTITY
var prev_pose := Transform3D.IDENTITY
var vel := Vector3.ZERO


func _init() -> void:
	var handle := CylinderMesh.new()
	handle.top_radius = 0.015
	handle.bottom_radius = 0.02
	handle.height = GhostSim.RING_Z + GhostSim.HEAD_HALF
	add_part(handle, Transform3D(Basis(Vector3.RIGHT, PI / 2.0), Vector3(0.0, 0.0, (GhostSim.RING_Z - GhostSim.HEAD_HALF) / 2.0)), WOOD)
	var head := CapsuleMesh.new()
	head.radius = GhostSim.CLUB_R
	head.height = 2.0 * (GhostSim.HEAD_HALF + GhostSim.CLUB_R)
	add_part(head, Transform3D(Basis(Vector3.RIGHT, PI / 2.0), Vector3.ZERO), IRON)
	filter.euro.beta = EURO_BETA


func _ready() -> void:
	top_level = true


func add_part(mesh: Mesh, at: Transform3D, color: Color) -> void:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	mesh.material = m
	var n := MeshInstance3D.new()
	n.mesh = mesh
	n.transform = at
	add_child(n)


func hand() -> XRController3D:
	return get_parent() as XRController3D


func tracking() -> bool:
	return hand() != null and rig.tracking(hand())


func sample(delta: float) -> void:
	if not tracking():
		history.clear()
		filter.started = false
		return
	var head: Vector3 = filter.update(hand().to_global(HEAD_FROM_WAND), delta, JUMP_M, PERSIST_S, GLIDE_S)
	prev_pose = pose if not history.is_empty() else Transform3D(hand().global_basis, head)
	pose = Transform3D(hand().global_basis, head)
	history.push_back(head)
	if history.size() > GhostSim.HEAD_FIT:
		history.pop_front()
	vel = GhostSim.fit_velocity(history, delta)


func motion() -> Dictionary:
	if history.is_empty():
		return {}
	return {"from": prev_pose, "to": pose, "vel": vel}


func pulse(strength := 1.0) -> void:
	if haptics and tracking():
		rig.pulse(hand(), strength, PULSE_S)


func _process(_delta: float) -> void:
	visible = not history.is_empty()
	if visible:
		global_transform = pose
