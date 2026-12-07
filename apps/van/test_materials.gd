extends Testing


# Shared instances keep the van to a handful of materials however many panels use them.
func test_materials_are_shared() -> void:
	for make in [Materials.flooring, Materials.wall, Materials.ceiling, Materials.metal, Materials.cab_plastic, Materials.hardware]:
		assert_true(make.call() == make.call(), "%s cached" % make.get_method())
	assert_true(Materials.wood("fronts") == Materials.wood("fronts") and Materials.wood("fronts") != Materials.wood("carcass"), "wood shared per role")
	assert_true(Materials.fabric(Color.RED) == Materials.fabric(Color.RED), "fabric cached per colour")
	assert_true(Materials.fabric(Color.RED) != Materials.fabric(Color.BLUE), "fabric differs by colour")


# The edge plies run across a panel's thinnest side, whichever axis that is.
func test_ply_finds_the_thin_side() -> void:
	for size in [Vector3(0.6, 0.018, 0.4), Vector3(0.012, 0.7, 0.5), Vector3(1.2, 0.5, 0.018)]:
		var box := BoxMesh.new()
		box.size = size
		var node := MeshInstance3D.new()
		node.mesh = box
		Materials.ply(node)
		var panel: Vector4 = node.get_instance_shader_parameter("panel")
		var thin: int = [0, 1, 2].filter(func(i: int) -> bool: return size[i] < 0.05)[0]
		assert_true(int(panel.x) == thin, "%s: thin axis %d, got %d" % [size, thin, panel.x])
		assert_near(panel.w - panel.z, size[thin], 1e-5, "%s: ply stack spans the thickness" % size)
		node.free()


# Without a role, the CAD's opening parts take the fronts' finish and the rest the carcass's; a role overrides both.
func test_ply_roles() -> void:
	for case in [["kitchen_flap_1", "", "fronts"], ["locker_door", "", "fronts"], ["bench_lid", "", "fronts"], ["bench_side", "", "carcass"], ["top", "worktop", "worktop"]]:
		var node := MeshInstance3D.new()
		node.name = case[0]
		node.mesh = BoxMesh.new()
		Materials.ply(node, case[1])
		assert_true(node.material_override == Materials.wood(case[2]), "%s -> %s" % [case[0], case[2]])
		node.free()


# A new theme dresses the materials already handed out, so nothing has to be rebuilt.
func test_show_changes_shared_materials_in_place() -> void:
	var fronts: ShaderMaterial = Materials.wood("fronts")
	var blanket: StandardMaterial3D = Materials.textile("blanket")
	Materials.show(Themes.resolve({"theme": "white laminate"}))
	assert_true(Materials.wood("fronts") == fronts and fronts.get_shader_parameter("albedo_map") == null, "laminate is untextured")
	Materials.show(Themes.resolve({"theme": "góral pine"}))
	assert_true(fronts.get_shader_parameter("albedo_map") == Materials.maps("coated_pine_02").albedo, "pine on the same fronts")
	assert_true(blanket.albedo_texture == Materials.maps("fabric_pattern_07").albedo, "check blanket")
	Materials.show(Themes.resolve({}))


# Each triangle lands in its picked material, and a metal skin sits just outside (against the inward normal).
func test_shell_groups_by_pick_and_paints_outside() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.DOWN)
	for v in [Vector3(0, 2, 0), Vector3(1, 2, 0), Vector3(0, 2, 1), Vector3(5, 2, 0), Vector3(6, 2, 0), Vector3(5, 2, 1)]:
		st.add_vertex(v)
	var pick := func(centre: Vector3, _n: Vector3) -> Material: return Materials.ceiling() if centre.x < 3 else Materials.wall()
	var mesh := Materials.shell(st.commit(), pick)
	var by_material := {}
	for i in mesh.get_surface_count():
		by_material[mesh.surface_get_material(i)] = mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]
	assert_true(by_material.size() == 3, "ceiling, wall and paint surfaces")
	assert_true(by_material[Materials.ceiling()][0].x < 3, "near triangle is ceiling")
	assert_true(by_material[Materials.wall()][0].x > 3, "far triangle is wall")
	var skin: PackedVector3Array = by_material[Materials.metal()]
	assert_true(skin.size() == 6, "both triangles painted")
	assert_near(skin[0].y, 2.003, 1e-6, "skin is 3 mm outside")
	var skin_normals: PackedVector3Array = mesh.surface_get_arrays(by_material.keys().find(Materials.metal()))[Mesh.ARRAY_NORMAL]
	assert_near(skin_normals[0].y, 1.0, 0.01, "skin lit from outside")


# Compressing a scan costs up to a second at app start, so the result is kept next to it and reused unchanged.
func test_compressed_maps_are_cached_next_to_the_scan() -> void:
	for is_normal in [false, true]:
		var dir := OS.get_user_data_dir().path_join("test_compressed")
		DirAccess.make_dir_recursive_absolute(dir)
		var path := dir.path_join("scan.png")
		var img := Image.create(64, 64, false, Image.FORMAT_RGB8)
		img.fill(Color(0.8, 0.3, 0.1))
		img.save_png(path)
		DirAccess.remove_absolute(Materials.compressed_cache(path))
		var made := Materials.compressed(path, is_normal).get_image()
		assert_true(FileAccess.file_exists(Materials.compressed_cache(path)), "cache written")
		var reused := Materials.compressed(path, is_normal).get_image()
		assert_true(made.get_format() == reused.get_format() and made.get_data() == reused.get_data() and made.has_mipmaps() == reused.has_mipmaps(), "cache round-trips (normal %s)" % is_normal)
