class_name RifleLook
extends RefCounted
# The range's surfaces and mesh helpers. Scans are CC0 Poly Haven ones (textures.json, tools/fetch_textures.py),
# mapped triplanar so generated meshes need no UVs; a missing scan leaves the tint. Targets are flat bright paint
# (orange clays, white steel, a red bull) so they read against grass and sky at the headset's low brightness.

const SCANS := "res://rifle/textures.json"
const GROUND := preload("res://rifle/ground.gdshader")

const CLAY := Color(1.0, 0.42, 0.08)
const PAINT := Color(0.95, 0.94, 0.88)
const BULL := Color(0.85, 0.12, 0.08)
const BLUED := Color(0.07, 0.08, 0.1)
const FIBRE_FRONT := Color(1.0, 0.18, 0.08)
const FIBRE_REAR := Color(0.3, 1.0, 0.2)
const RUNNER := Color(0.72, 0.58, 0.36)

static var cache := {}
static var maps_cache := {}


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


static func plain(colour: Color, roughness := 0.8, metallic := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = colour
	m.roughness = roughness
	m.metallic = metallic
	return m


static func glow(colour: Color, energy := 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = colour * energy
	return m


static func walnut() -> Material:
	return cached("walnut", func() -> Material:
		var m := scanned("oak_veneer_01", Color(0.62, 0.36, 0.2), false, 0.25)
		m.roughness_texture = null
		m.roughness = 0.4
		return m)


static func blued() -> Material:
	return cached("blued", func() -> Material: return plain(BLUED, 0.32, 0.85))


static func rubber() -> Material:
	return cached("rubber", func() -> Material: return plain(Color(0.05, 0.05, 0.05), 0.9))


static func brass() -> Material:
	return cached("brass", func() -> Material: return plain(Color(0.85, 0.62, 0.25), 0.3, 1.0))


static func timber() -> Material:
	return cached("timber", func() -> Material: return scanned("rough_wood", Color(0.8, 0.68, 0.55), false))


static func deck() -> Material:
	return cached("deck", func() -> Material: return scanned("rough_wood", Color(0.7, 0.6, 0.5), true, 2.0))


static func concrete() -> Material:
	return cached("concrete", func() -> Material:
		var m := scanned("stone_floor", Color(0.8, 0.8, 0.78), true)
		m.albedo_texture = null
		return m)


static func steel_post() -> Material:
	return cached("steel_post", func() -> Material:
		var m := scanned("rust_coarse_01", Color(0.3, 0.27, 0.25), false, 0.3)
		m.metallic = 0.5
		return m)


static func earth() -> Material:
	return cached("earth", func() -> Material: return scanned("forrest_ground_01", Color(0.62, 0.7, 0.42), true, 1.5))


static func reed() -> Material:
	return cached("reed", func() -> Material:
		var m := scanned("withered_grass", Color(1.0, 0.95, 0.75), true, 0.6)
		m.vertex_color_use_as_albedo = true
		m.vertex_color_is_srgb = true
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.roughness_texture = null
		m.roughness = 0.9
		return m)


static func paint(colour: Color) -> Material:
	return cached("paint " + colour.to_html(), func() -> Material: return plain(colour, 0.55))


static func water() -> Material:
	return cached("water", func() -> Material:
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.16, 0.22, 0.24)
		m.roughness = 0.06
		m.metallic_specular = 0.7
		m.normal_enabled = true
		m.normal_texture = maps("stone_floor").normal
		m.normal_scale = 0.06
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
		m.uv1_scale = Vector3.ONE / 4.0
		return m)


static func ground() -> Material:
	return cached("ground", func() -> Material:
		var near := maps("forrest_ground_01")
		var rough := maps("withered_grass")
		var far := maps("aerial_grass_rock")
		var m := ShaderMaterial.new()
		m.shader = GROUND
		m.set_shader_parameter("near_albedo", near.albedo)
		m.set_shader_parameter("near_normal", near.normal)
		m.set_shader_parameter("near_size", near.size)
		m.set_shader_parameter("rough_albedo", rough.albedo)
		m.set_shader_parameter("rough_size", rough.size)
		m.set_shader_parameter("far_albedo", far.albedo)
		m.set_shader_parameter("far_size", far.size)
		return m)


# A soft round dot that faces the camera, for particles; the particle's colour (ramp) multiplies `colour`.
static func puff(colour: Color, additive: bool) -> StandardMaterial3D:
	var key := "puff %s %s" % [colour.to_html(), additive]
	return cached(key, func() -> Material:
		var m := StandardMaterial3D.new()
		m.albedo_color = colour
		m.albedo_texture = soft_dot()
		m.vertex_color_use_as_albedo = true
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if additive else BaseMaterial3D.BLEND_MODE_MIX
		m.no_depth_test = false
		return m)


static var dot: GradientTexture2D

static func soft_dot() -> Texture2D:
	if dot == null:
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
		g.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.5), Color(1, 1, 1, 0)])
		dot = GradientTexture2D.new()
		dot.gradient = g
		dot.fill = GradientTexture2D.FILL_RADIAL
		dot.fill_from = Vector2(0.5, 0.5)
		dot.fill_to = Vector2(1.0, 0.5)
		dot.width = 64
		dot.height = 64
	return dot


# --- meshes ---

static func box(size: Vector3, mat: Material, at := Vector3.ZERO, basis := Basis.IDENTITY) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	return part(mesh, mat, at, basis)


static func cylinder(r_top: float, r_bottom: float, h: float, mat: Material, at := Vector3.ZERO, basis := Basis.IDENTITY, sides := 12) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = r_top
	mesh.bottom_radius = r_bottom
	mesh.height = h
	mesh.radial_segments = sides
	mesh.rings = 1
	return part(mesh, mat, at, basis)


static func sphere(r: float, mat: Material, at := Vector3.ZERO, segments := 12) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = r
	mesh.height = 2.0 * r
	mesh.radial_segments = segments
	mesh.rings = segments / 2
	return part(mesh, mat, at)


static func part(mesh: Mesh, mat: Material, at := Vector3.ZERO, basis := Basis.IDENTITY) -> MeshInstance3D:
	var n := MeshInstance3D.new()
	n.mesh = mesh
	n.material_override = mat
	n.transform = Transform3D(basis, at)
	return n


# Basis turning a mesh's +Y (cylinders) onto `dir`.
static func along(dir: Vector3) -> Basis:
	var y := dir.normalized()
	var x := (Vector3.RIGHT if absf(y.x) < 0.9 else Vector3.BACK).cross(y).normalized()
	return Basis(x, y, x.cross(y))
