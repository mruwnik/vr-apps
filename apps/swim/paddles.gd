class_name SwimHands
extends Node3D

# Open, flat hands with the fingers together, on the wands in place of the framework's gripping hands: the hand you
# see is the paddle the physics uses, its flat facing the paddle normal (SwimSim.normal_of), at the palm point.

const SKIN := Color(0.87, 0.67, 0.55)

var rig: Node3D
var models := {}


func _init(p_rig: Node3D) -> void:
	rig = p_rig
	add_to_group("hands")
	var mat := StandardMaterial3D.new()
	mat.albedo_color = SKIN
	mat.roughness = 0.6
	for hand: XRController3D in [rig.left, rig.right]:
		var mesh: Node = hand.get_node_or_null("Mesh")
		if mesh:
			mesh.visible = false
		var model := Node3D.new()
		model.position = Hands.PALM_OFFSET
		# Built with the flat across local X (its normal), fingers toward -Z.
		model.add_child(part(Vector3(0.03, 0.085, 0.1), Vector3(0.0, 0.0, 0.0), mat))
		model.add_child(part(Vector3(0.022, 0.075, 0.09), Vector3(0.0, 0.0, -0.085), mat))
		var thumb := part(Vector3(0.024, 0.024, 0.065), Vector3(0.0, 0.05, -0.02), mat)
		thumb.rotation.x = -0.6
		model.add_child(thumb)
		hand.add_child(model)
		models[rig.side(hand)] = model


func part(size: Vector3, at: Vector3, mat: Material) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = 0.5
	s.height = 1.0
	s.material = mat
	m.mesh = s
	m.scale = size
	m.position = at
	return m


# "palm": flat across the wand's X; "flat": across its Y (the top face).
func set_paddle(mode: String) -> void:
	for model: Node3D in models.values():
		model.rotation = Vector3(0.0, 0.0, PI / 2 if mode == "flat" else 0.0)
