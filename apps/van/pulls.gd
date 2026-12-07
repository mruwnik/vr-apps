class_name Pulls
extends RefCounted

# Handles as meshes, in their own frame: the long way along x, standing out along +z from the face at z = 0.

const STYLES := ["bar", "knob", "finger hole"]


static func make(style: String, length: float) -> Node3D:
	var root := Node3D.new()
	root.name = "Pull"
	root.set_meta("pull", true)
	var dark := Materials.cab_plastic()
	var metal := Materials.hardware()
	match style:
		"knob":
			var s := SphereMesh.new()
			s.radius = 0.015
			s.height = 0.03
			root.add_child(at(s, Vector3(0, 0, 0.02), metal))
			root.add_child(at(box(Vector3(0.012, 0.012, 0.012)), Vector3(0, 0, 0.006), metal))
		"finger hole":
			# A dark recess plate, flush with the face, read as the hole.
			root.add_child(at(box(Vector3(length, 0.025, 0.002)), Vector3(0, 0, 0.001), dark))
		_:
			root.add_child(at(box(Vector3(length, 0.022, 0.014)), Vector3(0, 0, 0.032), metal))
			for x in [-length / 2 + 0.012, length / 2 - 0.012]:
				root.add_child(at(box(Vector3(0.016, 0.016, 0.026)), Vector3(x, 0, 0.013), metal))
	return root


# A frame whose x runs along `long` and z out along `normal`, at `p`.
static func frame(p: Vector3, long: Vector3, normal: Vector3) -> Transform3D:
	var z := normal.normalized()
	var x := (long - z * long.dot(z)).normalized()
	return Transform3D(Basis(x, z.cross(x), z), p)


static func box(size: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	return b


static func at(m: Mesh, p: Vector3, mat: Material) -> MeshInstance3D:
	var n := MeshInstance3D.new()
	n.mesh = m
	n.material_override = mat
	n.position = p
	return n
