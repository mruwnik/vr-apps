extends Testing


func test_every_manifest_entry_has_its_file() -> void:
	for e in Backgrounds.entries():
		assert_true(FileAccess.file_exists(Backgrounds.path_for(e)), "%s fetched (tools/fetch_backgrounds.py)" % e.id)


func test_options_are_procedural_then_the_manifest() -> void:
	var titles: Array = Backgrounds.entries().map(func(e: Dictionary) -> String: return e.title)
	assert_true(Backgrounds.setting().options == [Backgrounds.PROCEDURAL] + titles, "choice options")
	assert_true(Backgrounds.setting().default == Backgrounds.PROCEDURAL, "default keeps the procedural scene")


# The ground shader and the sky must agree on where a panorama pixel points.
func test_panorama_uv_round_trips() -> void:
	for uv in [Vector2(0.1, 0.3), Vector2(0.6, 0.45), Vector2(0.9, 0.8)]:
		var back := Backgrounds.uv_of(Backgrounds.direction_of(uv))
		assert_near(back.x, uv.x, 1e-4, "u of %s" % uv)
		assert_near(back.y, uv.y, 1e-4, "v of %s" % uv)
	assert_true(Backgrounds.direction_of(Vector2(0.5, 0.25)).is_equal_approx(Vector3(0, sqrt(0.5), sqrt(0.5))), "u 0.5 looks to +z")


func test_switching_swaps_sky_fog_sun_and_scenery() -> void:
	var env := Environment.new()
	var before := ProceduralSkyMaterial.new()
	env.sky = Sky.new()
	env.sky.sky_material = before
	env.fog_enabled = true
	var sun := DirectionalLight3D.new()
	var scenery := Node3D.new()
	var bg := Backgrounds.new(env, sun, [scenery], -0.7, Vector3(1.5, 1.65, 0))
	var e: Dictionary = Backgrounds.entries()[0]
	bg.show_photo(e, Backgrounds.load_texture(e))
	assert_true(env.sky.sky_material is PanoramaSkyMaterial and env.sky.sky_material.panorama != null, "panorama sky")
	assert_true(not env.fog_enabled and not scenery.visible and bg.ground.visible, "photo: fog and scenery off, ground on")
	bg.show_procedural()
	assert_true(env.sky.sky_material == before and env.fog_enabled and scenery.visible and not bg.ground.visible, "procedural restored")
	for n in [bg, sun, scenery]:
		n.free()
