extends Node3D

# Child of the bat hand. The collider is a capsule on the wand's -Z from the ring (the aim pose's origin), drawn
# (SiegeBatLook) at the pose the world was stepped with so what you see is what hits.
const PULSE_S := 0.08

var haptics := true
var radius := 0.05
var length := 0.7
var rig: Node3D
var pose := Transform3D.IDENTITY
var prev_pose := Transform3D.IDENTITY
var dt := 0.0
var sampled := false
var look: Node3D


func _init() -> void:
	resize(radius, length)


func _ready() -> void:
	top_level = true


func resize(r: float, l: float) -> void:
	radius = r
	length = l
	if look:
		look.free()
	look = SiegeBatLook.build(r, l)
	add_child(look)


func hand() -> XRController3D:
	return get_parent() as XRController3D


func tracking() -> bool:
	return hand() != null and rig.tracking(hand())


func sample(delta: float) -> void:
	if not tracking():
		sampled = false
		return
	var now := hand().global_transform
	prev_pose = pose if sampled else now
	pose = now
	dt = delta
	sampled = true


func motion() -> Dictionary:
	return {"from": prev_pose, "to": pose, "dt": dt, "radius": radius, "length": length} if sampled else {}


func pulse() -> void:
	if haptics and tracking():
		rig.pulse(hand(), 1.0, PULSE_S)


func _process(_delta: float) -> void:
	visible = sampled
	if visible:
		global_transform = pose
