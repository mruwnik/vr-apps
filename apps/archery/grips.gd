extends RefCounted

# Chunky hands for the bow and the string. `s` is +1 for a right hand, -1 for a left one; each model has a "Wrist"
# child where the arm (common/body.gd) ends.

const SKIN := Hands.SKIN
const FINGER_R := 0.0095


# Bow frame (riser along +Y, shooting -Z, archer +Z), arrow at the origin: a fist around the riser just below the arrow,
# palm on the back and the arrow side of the grip, fingers round the front, thumb round the back to the far side.
static func bow_fist(s: float) -> Node3D:
	var root := Node3D.new()
	root.add_child(box(Vector3(0.03, 0.085, 0.045), Vector3(s * 0.022, -0.06, 0.028)))
	for y in [-0.026, -0.046, -0.066, -0.084]:
		chain(root, [Vector3(s * 0.03, y, 0.0), Vector3(s * 0.026, y, -0.034), Vector3(-s * 0.012, y, -0.036), Vector3(-s * 0.026, y, -0.01)])
	chain(root, [Vector3(s * 0.026, -0.03, 0.04), Vector3(-s * 0.004, -0.028, 0.036), Vector3(-s * 0.026, -0.03, 0.014)])
	return with_wrist(root, Vector3(s * 0.024, -0.06, 0.085))


# Arrow frame at the nock (-Z toward the bow, +Y the bow's up): a Mediterranean draw, the hand upright beside the
# string on its own side, index above the nock and two fingers below hooked round the string from the bow side.
static func string_hook(s: float) -> Node3D:
	var root := Node3D.new()
	root.add_child(box(Vector3(0.028, 0.085, 0.08), Vector3(s * 0.03, -0.012, 0.075)))
	for y in [0.02, -0.02, -0.04]:
		chain(root, [Vector3(s * 0.026, y, 0.036), Vector3(s * 0.014, y, -0.012), Vector3(-s * 0.01, y, -0.01), Vector3(-s * 0.014, y, 0.008)])
	chain(root, [Vector3(s * 0.03, -0.058, 0.036), Vector3(s * 0.02, -0.062, 0.012), Vector3(s * 0.012, -0.058, 0.03)])
	chain(root, [Vector3(s * 0.02, -0.05, 0.1), Vector3(s * 0.006, -0.058, 0.07), Vector3(s * 0.004, -0.05, 0.045)])
	return with_wrist(root, Vector3(s * 0.03, -0.015, 0.14))


static func with_wrist(root: Node3D, at: Vector3) -> Node3D:
	var wrist := Node3D.new()
	wrist.name = "Wrist"
	wrist.position = at
	root.add_child(wrist)
	return root


# Capsules joint to joint.
static func chain(root: Node3D, joints: Array) -> void:
	for i in joints.size() - 1:
		var m := MeshInstance3D.new()
		var c := CapsuleMesh.new()
		c.radius = FINGER_R
		c.height = joints[i].distance_to(joints[i + 1]) + 2 * FINGER_R
		c.material = skin()
		m.mesh = c
		Body.span(m, joints[i], joints[i + 1])
		root.add_child(m)


static func box(size: Vector3, at: Vector3) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	b.material = skin()
	m.mesh = b
	m.position = at
	return m


static func skin() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = SKIN
	mat.roughness = 0.8
	return mat
