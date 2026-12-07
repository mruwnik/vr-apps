extends Testing


func test_every_scan_is_fetched() -> void:
	for e: Dictionary in SiegeLook.scans():
		for kind in ["albedo", "normal", "rough"]:
			assert_true(FileAccess.file_exists(Materials.scan_path(e, kind)), "%s %s fetched (tools/fetch_textures.py)" % [e.id, kind])


func test_mangonel_releases_the_ball_where_the_world_launches_bombs() -> void:
	var m := Mangonel.new()
	m.animate(0.0, INF, 1.0)
	var ball: Vector3 = m.arm.transform * m.ball.position
	assert_near(ball.distance_to(SiegeWorld.LAUNCH_OFFSET), 0.0, 0.005, "ball at %s" % ball)
	m.free()


# Every drawn surface point from the ring's rounded end to the tip lies on the hit capsule (iron bands stand
# BAND_PROUD_M proud), and the club reaches the capsule's tip.
func test_bat_look_is_the_hit_capsule() -> void:
	for size in [[0.02, 0.3], [0.05, 0.7], [0.15, 1.2]]:
		var r: float = size[0]
		var l: float = size[1]
		var bat := SiegeBatLook.build(r, l)
		var worst := 0.0
		var tip := 0.0
		for n: MeshInstance3D in bat.find_children("*", "MeshInstance3D", true, false):
			var xf := Transform3D.IDENTITY
			var at: Node = n
			while at != bat:
				xf = (at as Node3D).transform * xf
				at = at.get_parent()
			for v: Vector3 in n.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
				var p := xf * v
				tip = minf(tip, p.z)
				if p.z > -0.001:
					continue
				var off := p.distance_to(Geometry3D.get_closest_point_to_segment(p, Vector3.ZERO, Vector3(0, 0, -l))) - r
				worst = maxf(worst, absf(off))
		assert_true(worst <= SiegeBatLook.BAND_PROUD_M + 1e-4, "r %s l %s: drawn surface %.4f m off the capsule" % [r, l, worst])
		assert_near(tip, -(l + r), 0.001, "r %s l %s: tip" % size)
		bat.free()


func test_quality_sets_particles_msaa_and_shadow_splits() -> void:
	for c in [["low", 0, Viewport.MSAA_DISABLED, DirectionalLight3D.SHADOW_ORTHOGONAL],
			["medium", 1, Viewport.MSAA_2X, DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS],
			["high", 2, Viewport.MSAA_4X, DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS]]:
		var env := Environment.new()
		env.sky = Sky.new()
		env.sky.sky_material = ProceduralSkyMaterial.new()
		var sun := DirectionalLight3D.new()
		var viewport := SubViewport.new()
		var a := SiegeAtmosphere.new(env, sun)
		a.set_quality(c[0], viewport)
		assert_true(SiegeFx.quality == c[1] and viewport.msaa_3d == c[2] and sun.directional_shadow_mode == c[3], "%s" % c[0])
		for n: Node in [sun, viewport, a]:
			n.free()
	SiegeFx.quality = 1
