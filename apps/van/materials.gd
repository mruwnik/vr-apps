class_name Materials
extends RefCounted
# The van's surfaces, one shared instance each. Themed ones (wood panels, linings, textiles, hardware) take their
# finish from Themes and change in place when it does. Textures are mapped in world or panel space, so neither the
# generated shell nor resized furniture needs UVs.

const TEXTURES := "res://van/assets/textures/"
const SCANS := "res://van/textures.json"
const PLYWOOD := preload("res://van/plywood.gdshader")
const LINING := preload("res://van/lining.gdshader")
const PLY_MM := 1.4

static var cache := {}
# Texture id -> {albedo, normal, rough, size, grain_v}.
static var maps_cache := {}
# Surface -> the finish it shows (Themes.resolve).
static var finishes := Themes.resolve({})


static func wood(role: String) -> Material:
	return cached("wood " + role, func() -> Material:
		var m := ShaderMaterial.new()
		m.shader = PLYWOOD
		dress(m, finishes[role])
		return m)


# Plywood on every mesh under `node`; each mesh is taken as one box panel, its thinnest side the ply stack. Without a
# `role` the CAD's doors, flaps and lids are fronts, the rest carcass.
static func ply(node: Node, role := "") -> void:
	for m: MeshInstance3D in meshes(node):
		var size := m.get_aabb().size
		var thin := axis(size, func(a: float, b: float) -> bool: return a < b)
		var rest := [0, 1, 2].filter(func(i: int) -> bool: return i != thin)
		var along: int = rest[0] if size[rest[0]] >= size[rest[1]] else rest[1]
		var lo: float = m.get_aabb().position[thin]
		m.material_override = wood(role if role else "fronts" if is_front(m.name) else "carcass")
		m.set_instance_shader_parameter("panel", Vector4(thin, along, lo, lo + size[thin]))
		m.set_instance_shader_parameter("plies", Vector2(maxf(3, roundf(size[thin] * 1000 / PLY_MM)), absi(hash(m.name) % 1000) / 1000.0))


# Doors.gd's names for what swings open.
static func is_front(n: String) -> bool:
	return "_flap_" in n or n.ends_with("_door") or n.ends_with("_lid")


static func axis(v: Vector3, better: Callable) -> int:
	return [0, 1, 2].reduce(func(best: int, i: int) -> int: return i if better.call(v[i], v[best]) else best, 0)


static func flooring() -> Material:
	return cached("flooring", func() -> Material: return triplanar("planks", 1 / 1.2, 0.55, 0.6))


static func clash() -> Material:
	return cached("clash", func() -> Material:
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(1, 0.15, 0.1)
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.no_depth_test = true
		return m)


static func wall() -> Material:
	return lining("wall")


static func ceiling() -> Material:
	return lining("ceiling")


static func lining(surface: String) -> Material:
	return cached("lining " + surface, func() -> Material:
		var m := ShaderMaterial.new()
		m.shader = LINING
		dress(m, finishes[surface])
		return m)


# Bedding: "blanket" or "pillow".
static func textile(kind: String) -> Material:
	return cached("textile " + kind, func() -> Material:
		var m := triplanar("", 1, 1.0, 1.0)
		dress_textile(m, finishes[kind])
		return m)


static func hardware() -> Material:
	return cached("hardware", func() -> Material:
		var m := StandardMaterial3D.new()
		dress_hardware(m, finishes.hardware)
		return m)


# Puts the finishes of `resolved` (Themes.resolve) on the shared materials.
static func show(resolved: Dictionary) -> void:
	finishes = resolved
	for role in ["carcass", "fronts", "worktop"]:
		if cache.has("wood " + role):
			dress(cache["wood " + role], resolved[role])
	for surface in ["wall", "ceiling"]:
		if cache.has("lining " + surface):
			dress(cache["lining " + surface], resolved[surface])
	for kind in ["blanket", "pillow"]:
		if cache.has("textile " + kind):
			dress_textile(cache["textile " + kind], resolved[kind])
	if cache.has("hardware"):
		dress_hardware(cache.hardware, resolved.hardware)


static func dress(m: ShaderMaterial, f: Dictionary) -> void:
	var t := maps(f.tex)
	m.set_shader_parameter("albedo_map", t.albedo)
	m.set_shader_parameter("normal_map", t.normal)
	m.set_shader_parameter("rough_map", t.rough)
	m.set_shader_parameter("tile", t.size)
	m.set_shader_parameter("grain_v", t.grain_v)
	m.set_shader_parameter("tint", f.get("tint", Themes.WHITE))
	m.set_shader_parameter("lime", f.get("lime", 0.0))
	m.set_shader_parameter("saturation", f.get("saturation", 1.0))
	m.set_shader_parameter("roughness", f.get("rough", 1.0))
	m.set_shader_parameter("bump", f.get("bump", 1.0))
	m.set_shader_parameter("ply_edge", f.get("edge", "ply") == "ply")


static func dress_textile(m: StandardMaterial3D, f: Dictionary) -> void:
	var t := maps(f.tex)
	m.albedo_texture = t.albedo
	m.normal_texture = t.normal
	m.roughness_texture = t.rough
	m.albedo_color = f.get("tint", Themes.WHITE)
	m.uv1_scale = Vector3.ONE / ((t.size.x + t.size.y) / 2)


static func dress_hardware(m: StandardMaterial3D, f: Dictionary) -> void:
	m.albedo_color = f.colour
	m.metallic = f.metallic
	m.roughness = f.rough


# A texture's maps, compressed with mipmaps: a Poly Haven scan from SCANS, else one of tools/van_textures.py's
# (no roughness map), else none (plain colour). Missing files leave their map unset rather than failing.
static func maps(id: String) -> Dictionary:
	if maps_cache.has(id):
		return maps_cache[id]
	var scan: Array = scans().filter(func(e: Dictionary) -> bool: return e.id == id)
	var out := {"albedo": null, "normal": null, "rough": null, "size": Vector2.ONE, "grain_v": false}
	if scan:
		var e: Dictionary = scan[0]
		out.size = Vector2(e.size_m[0], e.size_m[1])
		out.grain_v = e.get("grain", "u") == "v"
		for kind in ["albedo", "normal", "rough"]:
			out[kind] = compressed(scan_path(e, kind), kind == "normal")
	elif Themes.PROCEDURAL.has(id):
		out.size = Themes.PROCEDURAL[id].size
		out.albedo = compressed(ProjectSettings.globalize_path(TEXTURES + id + ".png"), false)
		out.normal = compressed(ProjectSettings.globalize_path(TEXTURES + id + "_n.png"), true)
	maps_cache[id] = out
	return out


static func scans() -> Array:
	return JSON.parse_string(FileAccess.get_file_as_string(SCANS))


# Where tools/fetch_textures.py puts a scan's map, outside the repo.
static func scan_path(e: Dictionary, kind: String) -> String:
	return ProjectSettings.globalize_path("res://").path_join("../assets/textures/%s/%s_%s_%s.jpg" % [e.id, e.id, kind, e.resolution]).simplify_path()


# Compressing takes up to 0.5 s for a 2k map, so the result is kept next to the scan: format, width and height as u32,
# then the mipmapped data.
static func compressed(path: String, normal: bool) -> Texture2D:
	if not FileAccess.file_exists(path):
		return null
	var cache := compressed_cache(path)
	var f := FileAccess.open(cache, FileAccess.READ) if FileAccess.get_modified_time(cache) >= FileAccess.get_modified_time(path) else null
	if f:
		var format := f.get_32()
		var w := f.get_32()
		var h := f.get_32()
		var cached_img := Image.create_from_data(w, h, true, format, f.get_buffer(f.get_length() - 12))
		if not cached_img.is_empty():
			return ImageTexture.create_from_image(cached_img)
	var img := Image.load_from_file(path)
	img.generate_mipmaps(normal)
	img.compress(Image.COMPRESS_S3TC, Image.COMPRESS_SOURCE_NORMAL if normal else Image.COMPRESS_SOURCE_GENERIC)
	# Per-process part file: parallel test instances may compress the same scan.
	var part := "%s.%d.part" % [cache, OS.get_process_id()]
	var out := FileAccess.open(part, FileAccess.WRITE)
	out.store_32(img.get_format())
	out.store_32(img.get_width())
	out.store_32(img.get_height())
	out.store_buffer(img.get_data())
	out.close()
	DirAccess.rename_absolute(part, cache)
	return ImageTexture.create_from_image(img)


static func compressed_cache(path: String) -> String:
	return path.get_basename() + ".s3tc"


static func metal() -> Material:
	return cached("metal", func() -> Material:
		var m := triplanar("", 1 / 0.08, 0.28, 0.12)
		m.albedo_color = Color(0.9, 0.91, 0.9)
		m.normal_texture = texture("stipple_n")
		return m)


static func cab_plastic() -> Material:
	return cached("cab_plastic", func() -> Material:
		var m := triplanar("", 1 / 0.08, 0.7, 0.6)
		m.albedo_color = Color(0.11, 0.11, 0.12)
		m.normal_texture = texture("stipple_n")
		return m)


static func fabric(colour: Color) -> Material:
	return cached("fabric " + colour.to_html(), func() -> Material:
		var m := triplanar("weave", 1 / 0.04, 1.0, 0.7)
		m.albedo_color = colour
		return m)


static func cached(key: String, make: Callable) -> Material:
	if not cache.has(key):
		cache[key] = make.call()
	return cache[key]


# `name` picks <name>.png and <name>_n.png; empty for an untextured surface.
static func triplanar(name: String, tiles_per_m: float, roughness: float, bump: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.roughness = roughness
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE * tiles_per_m
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	m.normal_enabled = true
	m.normal_scale = bump
	if name != "":
		m.albedo_texture = texture(name)
		m.normal_texture = texture(name + "_n")
	return m


static func texture(name: String) -> Texture2D:
	var image := Image.load_from_file(ProjectSettings.globalize_path(TEXTURES + name + ".png"))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


# A body panel mesh (normals pointing into the van) regrouped into one surface per material, `pick(centre, normal)`
# choosing per triangle, plus a painted skin 3 mm outside it, wound and lit outward, for anyone looking from outdoors.
# Materials are single-sided: double-sided ones light inside out under the mirrored (left-hand drive) interior.
static func shell(mesh: Mesh, pick: Callable) -> ArrayMesh:
	var arrays := mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] else PackedInt32Array(range(verts.size()))
	var tools := {}
	var add := func(mat: Material, i: int, outside: float) -> void:
		if not tools.has(mat):
			tools[mat] = SurfaceTool.new()
			tools[mat].begin(Mesh.PRIMITIVE_TRIANGLES)
		tools[mat].set_normal(normals[i] * (-1.0 if outside > 0 else 1.0))
		tools[mat].add_vertex(verts[i] - normals[i] * outside)
	for t in range(0, index.size(), 3):
		var tri := [index[t], index[t + 1], index[t + 2]]
		var centre: Vector3 = tri.reduce(func(c: Vector3, i: int) -> Vector3: return c + verts[i] / 3, Vector3.ZERO)
		var normal: Vector3 = tri.reduce(func(c: Vector3, i: int) -> Vector3: return c + normals[i], Vector3.ZERO).normalized()
		var mat: Material = pick.call(centre, normal)
		for i in tri:
			add.call(mat, i, 0.0)
		for i in [tri[0], tri[2], tri[1]]:
			add.call(metal(), i, 0.003)
	var out := ArrayMesh.new()
	for mat in tools:
		tools[mat].set_material(mat)
		tools[mat].commit(out)
	return out


static func meshes(node: Node) -> Array:
	var out := node.find_children("*", "MeshInstance3D", true, false)
	if node is MeshInstance3D:
		out.append(node)
	return out
