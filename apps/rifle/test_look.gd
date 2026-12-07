extends Testing


func local_xf(n: Node3D, root: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var at: Node = n
	while at != root:
		xf = (at as Node3D).transform * xf
		at = at.get_parent()
	return xf


func test_every_scan_is_fetched() -> void:
	for e: Dictionary in RifleLook.scans():
		for kind in ["albedo", "normal", "rough"]:
			assert_true(FileAccess.file_exists(Materials.scan_path(e, kind)), "%s %s fetched (tools/fetch_textures.py)" % [e.id, kind])


# Wherever the rifle is and whatever the zero, the drawn barrel lies on the ray world.shoot is given and ends at
# its origin, the muzzle (where the flash is).
func test_drawn_barrel_is_the_firing_ray() -> void:
	for theta: float in [0.0, 0.004, 0.02]:
		for pose: Transform3D in [Transform3D.IDENTITY, Transform3D(Basis.from_euler(Vector3(0.4, -1.1, 0.3)), Vector3(0.3, 1.2, -0.2))]:
			var gun := RifleGun.new(theta)
			var r := RifleFrame.ray(pose, theta)
			var origin: Vector3 = r[0]
			var dir: Vector3 = r[1]
			var off_axis := 0.0
			var tip := INF
			for v: Vector3 in gun.barrel.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
				var p := pose * local_xf(gun.barrel, gun) * v
				var along := (p - origin).dot(dir)
				off_axis = maxf(off_axis, (p - origin - dir * along).length())
				tip = minf(tip, -along)
			assert_true(off_axis <= RifleFrame.BORE_R + 1e-4, "theta %s: barrel %.4f m off the ray" % [theta, off_axis])
			assert_near(tip, 0.0, 1e-4, "theta %s: barrel ends at the muzzle" % theta)
			assert_near((pose * local_xf(gun.flash, gun).origin).distance_to(origin), 0.0, 1e-5, "flash at the muzzle")
			gun.free()


# Put the front fibre dot on a mark at the zero distance, through the rear sight (or the scope's axis): the bullet
# goes through the mark.
func test_aligned_sights_hit_the_mark_at_the_zero() -> void:
	for scoped: bool in [false, true]:
		for zero: float in [25.0, 50.0, 100.0]:
			var speed := 340.0
			var theta := RifleSim.zero_angle(RifleFrame.sight_y(scoped) - RifleFrame.BORE_Y, zero, speed)
			var gun := RifleGun.new(theta)
			var eye := Vector3(0.0, 1.5, 0.0)
			# Sight line in the rifle frame: through the dots (irons) or along the scope axis.
			var rear_pt := Vector3(0, RifleFrame.sight_y(scoped), RifleFrame.REAR_SIGHT_Z)
			var front_pt := local_xf(gun.front_dot, gun).origin if not scoped else Vector3(0, RifleFrame.sight_y(true), RifleGun.SCOPE_FRONT_Z)
			var frame_basis := Basis.looking_at(Vector3.FORWARD)
			var frame := Transform3D(frame_basis, eye - frame_basis * rear_pt)
			var mark := frame * (rear_pt + (front_pt - rear_pt).normalized() * (zero + absf(RifleFrame.MUZZLE_Z - rear_pt.z)))
			var r := RifleFrame.ray(frame, theta)
			var v: Vector3 = r[1] * speed
			var t: float = (r[0].z - mark.z) / -v.z
			var at := RifleSim.bullet_at(r[0], v, t)
			assert_near(at.distance_to(mark), 0.0, 0.005, "scope %s zero %s: %.3f m off the mark" % [scoped, zero, at.distance_to(mark)])
			gun.free()


func test_quality_sets_effects_msaa_and_shadow_splits() -> void:
	for c in [["low", 0, Viewport.MSAA_DISABLED, DirectionalLight3D.SHADOW_ORTHOGONAL],
			["medium", 1, Viewport.MSAA_2X, DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS],
			["high", 2, Viewport.MSAA_4X, DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS]]:
		var env := Environment.new()
		env.sky = Sky.new()
		env.sky.sky_material = ProceduralSkyMaterial.new()
		var sun := DirectionalLight3D.new()
		var viewport := SubViewport.new()
		var a := RifleAtmosphere.new(env, sun)
		assert_true(a.set_quality(c[0], viewport) == c[1] and RifleFx.quality == c[1] and viewport.msaa_3d == c[2] and sun.directional_shadow_mode == c[3], "%s" % c[0])
		for n: Node in [sun, viewport, a]:
			n.free()
	RifleFx.quality = 1


# Every synthesised sound is audible and never clips.
func test_sounds_are_audible_and_do_not_clip() -> void:
	for kind: String in RifleSound.MIX:
		var peak := 0.0
		for v in RifleSound.make(kind):
			peak = maxf(peak, absf(v))
		assert_true(peak > 0.1 and peak <= 1.0, "%s peaks at %.2f" % [kind, peak])
