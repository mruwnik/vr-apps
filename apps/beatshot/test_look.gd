extends Testing

const Pistol := preload("res://beatshot/pistol.gd")


func local_xf(n: Node3D, root: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var at: Node = n
	while at != root:
		xf = (at as Node3D).transform * xf
		at = at.get_parent()
	return xf


# Wherever the wand is and however the grip is set, the drawn bore runs along the ray world.shoot is given (the pistol
# node sits at PistolPose.frame), the muzzle (where the flash and tracer start) is on it, and the drawn grip is the
# wand's handle, through the fist.
func test_barrel_is_the_firing_ray_and_grip_the_handle() -> void:
	var wands: Array[Transform3D] = [Transform3D.IDENTITY, Transform3D(Basis.from_euler(Vector3(0.4, -1.1, 0.3)), Vector3(0.3, 1.2, -0.2))]
	for wand in wands:
		for deg: float in [95.0, PistolPose.DEFAULT_DEG, 125.0]:
			var gun := BeatshotGun.new(Color.WHITE, deg)
			var pistol := wand * PistolPose.frame(deg)
			var r := Pistol.ray(pistol)
			var origin: Vector3 = r[0]
			var dir: Vector3 = r[1]
			var off_axis := 0.0
			var tip := INF
			for v: Vector3 in gun.barrel.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
				var p := pistol * local_xf(gun.barrel, gun) * v
				var along := (p - origin).dot(dir)
				off_axis = maxf(off_axis, (p - origin - dir * along).length())
				tip = minf(tip, -along)
			assert_true(off_axis <= BeatshotGun.BORE_R + 1e-4, "%s: bore %.4f m off the ray" % [deg, off_axis])
			assert_near(-tip, BeatshotGun.MUZZLE_M, 1e-4, "%s: barrel ends at the muzzle" % deg)
			var muzzle := pistol * local_xf(gun.flash, gun).origin
			assert_near(muzzle.distance_to(origin + dir * BeatshotGun.MUZZLE_M), 0.0, 1e-5, "%s: flash at the muzzle" % deg)
			var grip := pistol * local_xf(gun.grip, gun)
			var handle := wand.basis * Controls.VIVE_GRIP.basis * Vector3.FORWARD
			var fist := wand * Controls.VIVE_GRIP.origin
			assert_near(grip.basis.y.normalized().angle_to(handle), 0.0, 1e-4, "%s: grip along the handle" % deg)
			assert_near(grip.origin.distance_to(fist), 0.0, 1e-4, "%s: grip through the fist" % deg)
			gun.free()


# Distance from p to the world's hit shape for `kind` around the origin (negative inside).
func outside_hit_shape(kind: String, p: Vector3) -> float:
	var lo := Vector3(0, -BeatshotSim.GUNNER_DOWN_M, 0) if kind == "gunner" else Vector3.ZERO
	var hi := Vector3(0, BeatshotSim.GUNNER_UP_M, 0) if kind == "gunner" else Vector3.ZERO
	return p.distance_to(Geometry3D.get_closest_point_to_segment(p, lo, hi)) - BeatshotSim.HIT_R[kind]


# What you see is what you hit: every armour part lies in the kind's hit shape and spans most of its width.
func test_enemy_armour_is_the_hit_shape() -> void:
	for kind: String in BeatshotSim.HIT_R:
		var e := BeatshotEnemy.new(kind, Color.WHITE)
		var worst := -INF
		var span := 0.0
		for n in e.core:
			for v: Vector3 in n.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
				var p := local_xf(n, e) * v
				worst = maxf(worst, outside_hit_shape(kind, p))
				span = maxf(span, absf(p.x))
		assert_true(worst <= 0.005, "%s: armour %.3f m outside the hit shape" % [kind, worst])
		assert_true(span >= 0.75 * BeatshotSim.HIT_R[kind], "%s: armour only %.2f m wide of %.2f" % [kind, span, BeatshotSim.HIT_R[kind]])
		e.free()
