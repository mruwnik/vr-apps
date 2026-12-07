extends Testing

const Ground := preload("res://soar/scenery_ground.gd")
const Thermals := preload("res://soar/scenery_thermals.gd")


func test_every_scan_is_fetched() -> void:
	for e: Dictionary in JSON.parse_string(FileAccess.get_file_as_string(SoarScenery.SCANS)):
		for kind in ["albedo", "normal"]:
			assert_true(FileAccess.file_exists(Materials.scan_path(e, kind)), "%s %s fetched (tools/fetch_textures.py)" % [e.id, kind])


# The mesh is what the bird collides with: every grid vertex sits on SoarTerrain.height, skirts hang below.
func test_ground_vertices_lie_on_the_terrain() -> void:
	var t := SoarTerrain.new()
	for spacing in Ground.SPACINGS:
		var rect := Rect2(Vector2(t.ledge.x, t.ledge.z) - Vector2(300, 300), Vector2(750, 750))
		var g := Ground.grid(t, rect, spacing, Rect2())
		var grid_count: int = (g.n + 1) * (g.n + 1)
		var worst := 0.0
		for i in range(0, grid_count, 7):
			var v: Vector3 = g.verts[i]
			worst = maxf(worst, absf(v.y - t.height(v.x, v.z)))
		assert_near(worst, 0.0, 1e-3, "spacing %s" % spacing)
		var skirts: PackedVector3Array = g.verts.slice(grid_count)
		assert_true(skirts.size() == 4 * g.n and Array(skirts).all(func(v: Vector3) -> bool: return v.y < t.height(v.x, v.z)),
				"spacing %s: skirts below the edge" % spacing)


# The ledge patch meets the finest chunk mesh around it without a crack: its rim runs along the chunk's grid lines.
func test_ledge_patch_rim_follows_the_chunk_grid() -> void:
	var t := SoarTerrain.new()
	var ground := Ground.new()
	ground.build(t, {})
	var rim := Ground.perimeter(int(roundf(ground.patch_rect.size.x / Ground.PATCH_SPACING)))
	var verts: PackedVector3Array = ground.patch.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var step: float = Ground.SPACINGS[0]
	var worst := 0.0
	for i in rim:
		var v := verts[i]
		var along_x := absf(v.z - ground.patch_rect.position.y) < 0.01 or absf(v.z - ground.patch_rect.end.y) < 0.01
		var s := v.x if along_x else v.z
		var origin := ground.patch_rect.position.x if along_x else ground.patch_rect.position.y
		var a := origin + floorf((s - origin) / step + 1e-4) * step
		var at := func(u: float) -> float: return t.height(u, v.z) if along_x else t.height(v.x, u)
		worst = maxf(worst, absf(v.y - lerpf(at.call(a), at.call(a + step), (s - a) / step)))
	assert_near(worst, 0.0, 1e-3, "rim off the chunk's grid lines")
	ground.free()


# Visuals pair with the air's thermals by identity: a replaced thermal gets fresh visuals and the cloud sits where
# the thermal reaches cloudbase.
func test_thermal_visuals_follow_the_air() -> void:
	var air := SoarAir.new()
	air.wind = Vector3(0, 0, 7)
	air.thermal_count = 3
	air.reset()
	var th := Thermals.new()
	th.build(air)
	th.update(0.1, Vector3.ZERO, 1.0)
	var first: Dictionary = air.thermals[0]
	air.thermals[0].age = air.thermals[0].life
	air.step(0.0)
	th.update(0.1, Vector3.ZERO, 1.0)
	assert_true(th.records.size() == 3, "one record per thermal, got %d" % th.records.size())
	assert_true(not th.records.any(func(r: Dictionary) -> bool: return is_same(r.t, first)), "dead thermal's visuals gone")
	for r: Dictionary in th.records:
		var c: Vector2 = air.core(r.t, air.cloudbase)
		assert_near(r.cloud.position.distance_to(Vector3(c.x, air.cloudbase, c.y)), 0.0, 1e-3, "cloud over the core at cloudbase")
	th.free()
