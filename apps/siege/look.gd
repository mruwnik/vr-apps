class_name SiegeLook
extends RefCounted
# Siege's surfaces and mesh helpers. Scanned textures are CC0 Poly Haven ones (textures.json, tools/fetch_textures.py);
# a missing scan leaves a plain colour. Surfaces map triplanar, so generated meshes need no UVs: stone and ground in
# world space, timber in its own space so the grain runs along each beam's local Y.

const SCANS := "res://siege/textures.json"
const TERRAIN := preload("res://siege/terrain.gdshader")

static var cache := {}
static var maps_cache := {}
static var dot: GradientTexture2D


static func scans() -> Array:
	return JSON.parse_string(FileAccess.get_file_as_string(SCANS))


static func maps(id: String) -> Dictionary:
	if maps_cache.has(id):
		return maps_cache[id]
	var e: Dictionary = scans()[scans().find_custom(func(x: Dictionary) -> bool: return x.id == id)]
	var out := {"size": e.size_m[0]}
	for kind in ["albedo", "normal", "rough"]:
		out[kind] = Materials.compressed(Materials.scan_path(e, kind), kind == "normal")
	maps_cache[id] = out
	return out


static func cached(key: String, make: Callable) -> Material:
	if not cache.has(key):
		cache[key] = make.call()
	return cache[key]


static func scanned(id: String, tint: Color, world: bool, scale := 1.0) -> StandardMaterial3D:
	var t := maps(id)
	var m := StandardMaterial3D.new()
	m.albedo_texture = t.albedo
	m.normal_enabled = t.normal != null
	m.normal_texture = t.normal
	m.roughness_texture = t.rough
	m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	m.albedo_color = tint
	m.uv1_triplanar = true
	m.uv1_world_triplanar = world
	m.uv1_triplanar_sharpness = 4.0
	m.uv1_scale = Vector3.ONE / (t.size * scale)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m


static func stone() -> Material:
	return cached("stone", func() -> Material: return scanned("castle_wall_slates", Color(0.95, 0.92, 0.86), true))


static func coping() -> Material:
	return cached("coping", func() -> Material: return scanned("castle_wall_slates", Color(0.7, 0.68, 0.64), true, 0.4))


static func flags() -> Material:
	return cached("flags", func() -> Material: return scanned("stone_floor", Color(0.85, 0.83, 0.8), true))


static func timber() -> Material:
	return cached("timber", func() -> Material: return scanned("rough_wood", Color(0.85, 0.72, 0.58), false))


static func dark_timber() -> Material:
	return cached("dark_timber", func() -> Material: return scanned("rough_wood", Color(0.45, 0.36, 0.28), false))


static func charred() -> Material:
	return cached("charred", func() -> Material: return scanned("rough_wood", Color(0.09, 0.07, 0.06), false))


static func iron() -> Material:
	return cached("iron", func() -> Material:
		var m := scanned("rust_coarse_01", Color(0.16, 0.15, 0.15), false, 0.25)
		m.metallic = 0.7
		return m)


static func rope() -> Material:
	return cached("rope", func() -> Material:
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.55, 0.45, 0.3)
		m.roughness = 1.0
		return m)


static func leather() -> Material:
	return cached("leather", func() -> Material:
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.2, 0.11, 0.06)
		m.roughness = 0.55
		return m)


static func barrel() -> Material:
	return cached("barrel", func() -> Material:
		var t := maps("wooden_barrel")
		var m := StandardMaterial3D.new()
		m.albedo_texture = t.albedo
		m.normal_enabled = t.normal != null
		m.normal_texture = t.normal
		m.roughness_texture = t.rough
		m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		return m)


static func roof() -> Material:
	return cached("roof", func() -> Material: return scanned("rough_wood", Color(0.42, 0.25, 0.2), true, 0.6))


# Pine foliage: the aerial field scan, darkened to needles, mottles the flat tiers; MultiMesh colours vary each tree.
static func needles() -> Material:
	return cached("needles", func() -> Material:
		var m := scanned("aerial_grass_rock", Color(0.3, 0.42, 0.24), true, 0.12)
		m.vertex_color_use_as_albedo = true
		m.vertex_color_is_srgb = true
		m.roughness_texture = null
		m.roughness = 0.95
		return m)


static func water() -> Material:
	return cached("water", func() -> Material:
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.06, 0.09, 0.07)
		m.roughness = 0.08
		m.metallic_specular = 0.6
		m.normal_enabled = true
		m.normal_texture = maps("stone_floor").normal
		m.normal_scale = 0.08
		m.uv1_scale = Vector3.ONE * 6.0
		return m)


static func cloth(colour: Color) -> Material:
	return cached("cloth " + colour.to_html(), func() -> Material:
		var m := StandardMaterial3D.new()
		m.albedo_color = colour
		m.roughness = 0.9
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		return m)


static func terrain() -> Material:
	return cached("terrain", func() -> Material:
		var near := maps("forrest_ground_01")
		var far := maps("aerial_grass_rock")
		var m := ShaderMaterial.new()
		m.shader = TERRAIN
		m.set_shader_parameter("near_albedo", near.albedo)
		m.set_shader_parameter("near_normal", near.normal)
		m.set_shader_parameter("near_rough", near.rough)
		m.set_shader_parameter("near_size", near.size)
		m.set_shader_parameter("far_albedo", far.albedo)
		m.set_shader_parameter("far_normal", far.normal)
		m.set_shader_parameter("far_size", far.size)
		return m)


# A soft round puff that faces the camera, for particles: additive for fire and sparks, alpha-blended for smoke.
# The particle's colour multiplies `colour`, so a colour ramp fades it.
static func puff(colour: Color, additive: bool, mode := BaseMaterial3D.BILLBOARD_PARTICLES) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = colour
	m.albedo_texture = soft_dot()
	m.vertex_color_use_as_albedo = true
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = mode
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if additive else BaseMaterial3D.BLEND_MODE_MIX
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	m.disable_receive_shadows = true
	return m


static func soft_dot() -> GradientTexture2D:
	if dot:
		return dot
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	g.add_point(0.35, Color(1, 1, 1, 0.75))
	dot = GradientTexture2D.new()
	dot.gradient = g
	dot.fill = GradientTexture2D.FILL_RADIAL
	dot.fill_from = Vector2(0.5, 0.5)
	dot.fill_to = Vector2(1.0, 0.5)
	dot.width = 64
	dot.height = 64
	return dot


static func glow(colour: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = colour
	m.emission_enabled = true
	m.emission = colour
	m.emission_energy_multiplier = energy
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m


# A box from `a` to `b` (its length along local Y, so timber grain follows it), `w` x `d` thick.
static func beam(parent: Node3D, a: Vector3, b: Vector3, w: float, d: float, mat: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = Vector3(w, a.distance_to(b), d)
	var n := MeshInstance3D.new()
	n.mesh = mesh
	n.material_override = mat
	var up := (b - a).normalized()
	var side := up.cross(Vector3.FORWARD if absf(up.z) < 0.9 else Vector3.RIGHT).normalized()
	n.transform = Transform3D(Basis(side, up, side.cross(up)), (a + b) / 2.0)
	parent.add_child(n)
	return n


static func block(parent: Node3D, size: Vector3, at: Vector3, mat: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var n := MeshInstance3D.new()
	n.mesh = mesh
	n.material_override = mat
	n.position = at
	parent.add_child(n)
	return n


# A solid of revolution about local Y through `profile` (Vector2(radius, y) from bottom to top), UV u around, v up.
static func lathe(profile: PackedVector2Array, sides: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var length := 0.0
	var along := PackedFloat32Array([0.0])
	for i in range(1, profile.size()):
		length += profile[i].distance_to(profile[i - 1])
		along.append(length)
	for i in profile.size():
		var slope := (profile[mini(i + 1, profile.size() - 1)] - profile[maxi(i - 1, 0)]).normalized()
		for s in sides + 1:
			var a := TAU * s / sides
			var radial := Vector3(sin(a), 0.0, cos(a))
			st.set_uv(Vector2(float(s) / sides, along[i] / length))
			st.set_normal((radial * slope.y - Vector3.UP * slope.x).normalized())
			st.add_vertex(radial * profile[i].x + Vector3.UP * profile[i].y)
	for i in profile.size() - 1:
		for s in sides:
			var a := i * (sides + 1) + s
			var b := a + sides + 1
			st.add_index(a)
			st.add_index(b)
			st.add_index(a + 1)
			st.add_index(a + 1)
			st.add_index(b)
			st.add_index(b + 1)
	return st.commit()
