class_name SignsScenery
extends Node3D
# The pass: a flagstone path down -Z between broken rock walls, mountains and an afterglow at its far end so enemies
# read dark against a light horizon, and standing stones every MARK_M metres with glowing runes, so range is
# something you can see. Scanned textures are CC0 Poly Haven (textures.json, tools/fetch_textures.py); a missing
# scan leaves a plain colour. Surfaces map triplanar in world space, so generated meshes need no UVs.

const SCANS := "res://signs/textures.json"
const PATH_HALF_W := 3.5
const MARK_M := 5.0
const MARKS := 5
const RUNE := Color(0.45, 0.8, 1.0)

const SKY := preload("res://signs/sky.gdshader")
const MOON_DIR := Vector3(-0.5, 0.7, 0.5)
const QUALITIES := ["low", "medium", "high"]

static var cache := {}


static func scans() -> Array:
	return JSON.parse_string(FileAccess.get_file_as_string(SCANS))


static func scanned(id: String, tint: Color, scale := 1.0) -> StandardMaterial3D:
	if cache.has(id + str(tint) + str(scale)):
		return cache[id + str(tint) + str(scale)]
	var e: Dictionary = scans()[scans().find_custom(func(x: Dictionary) -> bool: return x.id == id)]
	var m := StandardMaterial3D.new()
	m.albedo_color = tint
	m.albedo_texture = Materials.compressed(Materials.scan_path(e, "albedo"), false)
	var normal := Materials.compressed(Materials.scan_path(e, "normal"), true)
	m.normal_enabled = normal != null
	m.normal_texture = normal
	m.roughness_texture = Materials.compressed(Materials.scan_path(e, "rough"), false)
	m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_triplanar_sharpness = 4.0
	m.uv1_scale = Vector3.ONE / (e.size_m[0] * scale)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	cache[id + str(tint) + str(scale)] = m
	return m


static func rock_material() -> StandardMaterial3D:
	return scanned("cliff_side", Color(0.62, 0.6, 0.68))


# A faceted boulder: a coarse sphere pushed in and out by noise, `size` across.
static func rock(size: Vector3, seed_: int, mat: Material) -> MeshInstance3D:
	var sphere := SphereMesh.new()
	sphere.radial_segments = 10
	sphere.rings = 6
	var noise := FastNoiseLite.new()
	noise.seed = seed_
	noise.frequency = 1.3
	var arrays := sphere.get_mesh_arrays()
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	for i in idx:
		var v := verts[i]
		var bumped := v * (1.0 + 0.35 * noise.get_noise_3dv(v * 2.0))
		st.add_vertex(Vector3(bumped.x * size.x, maxf(bumped.y, -0.25) * size.y, bumped.z * size.z))
	st.generate_normals()
	var n := MeshInstance3D.new()
	n.mesh = st.commit()
	n.material_override = mat
	return n


func _init() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	add_child(slab(Vector3(80, 0.2, 130), scanned("withered_grass", Color(0.42, 0.42, 0.46)), Vector3(0, -0.1, -45)))
	add_child(slab(Vector3(PATH_HALF_W * 2.0, 0.04, 130), scanned("stone_floor", Color(0.8, 0.78, 0.8)), Vector3(0, 0.0, -45)))
	var rocks := rock_material()
	for side in [-1, 1]:
		for i in 18:
			var size := Vector3(rng.randf_range(2.5, 4.5), rng.randf_range(3.0, 9.0), rng.randf_range(3.0, 5.0))
			var r := rock(size, rng.randi(), rocks)
			r.position = Vector3(side * (PATH_HALF_W + 4.0 + rng.randf_range(0.0, 3.0)), size.y * 0.3, 10.0 - i * 6.0)
			r.rotation.y = rng.randf_range(-PI, PI)
			add_child(r)
		for i in 10:
			var size := Vector3.ONE * rng.randf_range(0.3, 0.9)
			var r := rock(size, rng.randi(), rocks)
			r.position = Vector3(side * (PATH_HALF_W + rng.randf_range(0.4, 2.5)), 0.05, 4.0 - i * 4.0 - rng.randf() * 2.0)
			add_child(r)
	for i in 7:
		var peak := rock(Vector3(rng.randf_range(12, 20), rng.randf_range(20, 40), rng.randf_range(10, 16)), rng.randi(), scanned("cliff_side", Color(0.3, 0.32, 0.42), 8.0))
		peak.position = Vector3(-48 + i * 16 + rng.randf_range(-4, 4), -2.0, -105 - rng.randf() * 10.0)
		add_child(peak)
	for k in range(1, MARKS + 1):
		for side in [-1, 1]:
			add_child(marker(Vector3(side * (PATH_HALF_W + 0.5), 0.0, -k * MARK_M), k * int(MARK_M), side))


# Night sky with the afterglow down the pass, depth fog toward it, and the moon high behind the player's left
# shoulder so enemies coming down the pass are lit from the front.
static func dress(env: Environment, moon: DirectionalLight3D) -> void:
	var sky := ShaderMaterial.new()
	sky.shader = SKY
	sky.set_shader_parameter("moon_dir", MOON_DIR.normalized())
	env.sky.sky_material = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.5, 0.55, 0.8)
	env.ambient_light_energy = 0.8
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_white = 4.0
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_light_color = Color(0.22, 0.24, 0.36)
	env.fog_density = 0.012
	env.fog_sky_affect = 0.0
	env.glow_intensity = 0.7
	env.glow_strength = 1.0
	env.glow_bloom = 0.0
	env.glow_hdr_threshold = 0.9
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	moon.transform = Transform3D(Basis.looking_at(-MOON_DIR.normalized()), moon.position)
	moon.light_color = Color(0.72, 0.8, 1.0)
	moon.light_energy = 1.2


# Low: no glow, no MSAA, one shadow split, fewer particles and no effect lights. Medium: glow, 2x MSAA, two
# splits. High: 4x MSAA, more particles. Glow stays on from medium up: it is what makes effects read at low brightness.
static func set_quality(q: String, env: Environment, moon: DirectionalLight3D, viewport: Viewport) -> void:
	var i := maxi(QUALITIES.find(q), 0)
	SignsFx.quality = i
	moon.shadow_enabled = true
	moon.directional_shadow_mode = [DirectionalLight3D.SHADOW_ORTHOGONAL, DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS, DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS][i]
	moon.directional_shadow_max_distance = [20.0, 35.0, 40.0][i]
	viewport.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][i]
	env.glow_enabled = i >= 1


static func slab(size: Vector3, mat: Material, at: Vector3) -> MeshInstance3D:
	var m := BoxMesh.new()
	m.size = size
	var n := MeshInstance3D.new()
	n.mesh = m
	n.material_override = mat
	n.position = at
	return n


static func rune_material() -> StandardMaterial3D:
	if cache.has("rune"):
		return cache.rune
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = RUNE * 1.6
	cache.rune = m
	return m


# A standing stone at the path's edge, its rune band and distance facing the player, and a faint line across the path.
static func marker(at: Vector3, metres: int, side: int) -> Node3D:
	var n := Node3D.new()
	n.position = at
	var stone := rock(Vector3(0.28, 1.1, 0.22), metres * 3 + side, rock_material())
	stone.position.y = 0.5
	n.add_child(stone)
	var band := slab(Vector3(0.12, 0.5, 0.03), rune_material(), Vector3(0, 0.75, 0.2))
	n.add_child(band)
	var label := Label3D.new()
	label.text = "%d" % metres
	label.font_size = 64
	label.pixel_size = 0.004
	label.modulate = RUNE
	label.outline_size = 0
	label.position = Vector3(0, 1.35, 0.1)
	n.add_child(label)
	var line := slab(Vector3(PATH_HALF_W, 0.005, 0.03), rune_material(), Vector3(-side * PATH_HALF_W / 2.0 - side * 0.5, 0.03, 0))
	line.transparency = 0.75
	n.add_child(line)
	return n
