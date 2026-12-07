extends Testing


func local_xf(n: Node3D, root: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var at: Node = n
	while at != root:
		xf = (at as Node3D).transform * xf
		at = at.get_parent()
	return xf


func vertices(root: Node3D, under: Node3D) -> PackedVector3Array:
	var out := PackedVector3Array()
	for n in under.find_children("*", "MeshInstance3D", true, false) + ([under] if under is MeshInstance3D else []):
		var m := n as MeshInstance3D
		var xf := local_xf(m, root)
		for v in m.mesh.get_faces():
			out.append(xf * v)
	return out


# What you see of an enemy is what you can hit: its body lies in the world's hit ball (the slab it rides does not
# count), so a shot that clips the drawn body always counts.
func test_enemy_bodies_lie_inside_their_hit_balls() -> void:
	for kind: String in WeaveSim.HIT_R:
		var e := WeaveEnemy.new(kind)
		e.show_at(Vector3.ZERO, Vector3(0, 0, 5), null, 1.0, 0.0, 0.0)
		e.position = Vector3.ZERO
		var far := 0.0
		for v in vertices(e, e.model):
			far = maxf(far, v.length())
		assert_true(far <= WeaveSim.HIT_R[kind] + 1e-3 and far > 0.7 * WeaveSim.HIT_R[kind], "%s reaches %.2f m, ball %.2f" % [kind, far, WeaveSim.HIT_R[kind]])
		e.free()


# The drawn bore is the firing ray at every grip angle: the barrel's axis is the gun's -Z, ending at the muzzle,
# where the flash and the tracer start.
func test_the_drawn_barrel_lies_on_the_firing_ray() -> void:
	for deg in [90.0, PistolPose.DEFAULT_DEG, 130.0]:
		var g := WeaveGun.new(WeaveLook.MINT)
		g.grip.basis = Basis(Vector3.RIGHT, deg_to_rad(90.0 - deg))
		var barrel := g.body.get_child(1) as MeshInstance3D
		var off_axis := 0.0
		var tip := INF
		for v in vertices(g, barrel):
			off_axis = maxf(off_axis, Vector2(v.x, v.y).length())
			tip = minf(tip, v.z)
		assert_true(off_axis < 0.02, "%.0f deg: bore %.3f m off the ray" % [deg, off_axis])
		assert_near(tip, -WeaveGun.MUZZLE_M, 1e-4, "%.0f deg: barrel ends at the muzzle" % deg)
		assert_near(local_xf(g.flash, g).origin.distance_to(Vector3(0, 0, -WeaveGun.MUZZLE_M)), 0.0, 1e-6, "flash at the muzzle")
		g.free()
