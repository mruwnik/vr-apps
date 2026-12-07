class_name WoodcutLook
extends RefCounted
# Woodcut's surfaces. Scans are CC0 Poly Haven (textures.json, tools/fetch_textures.py); a missing scan leaves
# plain colours. All wood is wood.gdshader, set up per piece of wood by its radius.

const SCANS := "res://woodcut/textures.json"
const WOOD := preload("res://woodcut/wood.gdshader")
const FLOOR := preload("res://woodcut/floor.gdshader")

static var maps_cache := {}
static var cache := {}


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


# A log of `radius` with its axis along the mesh's Y: bark outside, rings inside.
static func wood(radius: float, age := 0.0) -> ShaderMaterial:
	var t := maps("bark_brown_02")
	var m := ShaderMaterial.new()
	m.shader = WOOD
	m.set_shader_parameter("scanned", t.albedo != null)
	m.set_shader_parameter("bark_albedo", t.albedo)
	m.set_shader_parameter("bark_normal", t.normal)
	m.set_shader_parameter("bark_rough", t.rough)
	m.set_shader_parameter("bark_tint", Color(0.6, 0.52, 0.46))
	m.set_shader_parameter("bark_around", maxf(1.0, roundf(TAU * radius / t.size)))
	m.set_shader_parameter("bark_per_m", 1.0 / t.size)
	m.set_shader_parameter("bark_radius", radius)
	m.set_shader_parameter("age", age)
	return m


# Ash: pale, tight rings, no bark.
static func handle() -> Material:
	return cached("handle", func() -> Material:
		var m := wood(1.0)
		m.set_shader_parameter("ring_m", 0.004)
		m.set_shader_parameter("heart", 0.0)
		m.set_shader_parameter("sap_color", Color(0.82, 0.68, 0.46))
		return m)


# Forged steel: dark, so the honed bevel and edge read against it and against pale wood.
static func steel() -> Material:
	return cached("steel", func() -> Material:
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.3, 0.32, 0.36)
		m.metallic = 0.55
		m.roughness = 0.45
		m.rim_enabled = true
		m.rim = 0.6
		m.rim_tint = 0.3
		return m)


static func bevel() -> Material:
	return cached("bevel", func() -> Material:
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.9, 0.92, 0.95)
		m.metallic = 0.6
		m.roughness = 0.2
		m.emission_enabled = true
		m.emission = Color(0.3, 0.31, 0.33)
		return m)


static func edge() -> Material:
	return cached("edge", func() -> Material:
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = Color(1.0, 0.98, 0.92)
		return m)


static func forest_floor() -> Material:
	return cached("floor", func() -> Material:
		var t := maps("leaves_forest_ground")
		var m := ShaderMaterial.new()
		m.shader = FLOOR
		m.set_shader_parameter("scanned", t.albedo != null)
		m.set_shader_parameter("litter_albedo", t.albedo)
		m.set_shader_parameter("litter_normal", t.normal)
		m.set_shader_parameter("litter_rough", t.rough)
		m.set_shader_parameter("per_m", 1.0 / t.size)
		return m)


static func leaves() -> Material:
	return cached("leaves", func() -> Material:
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.1, 0.17, 0.07)
		m.roughness = 1.0
		return m)


static func cloth() -> Material:
	return cached("cloth", func() -> Material:
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.85, 0.12, 0.1)
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.emission_enabled = true
		m.emission = Color(0.25, 0.03, 0.02)
		return m)


static func chip() -> Material:
	return cached("chip", func() -> Material:
		var m := StandardMaterial3D.new()
		m.vertex_color_use_as_albedo = true
		m.roughness = 0.9
		return m)


static func lathe(profile: PackedVector2Array, sides: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in profile.size():
		var slope := (profile[mini(i + 1, profile.size() - 1)] - profile[maxi(i - 1, 0)]).normalized()
		for s in sides + 1:
			var a := TAU * s / sides
			var radial := Vector3(sin(a), 0.0, cos(a))
			st.set_normal((radial * slope.y - Vector3.UP * slope.x).normalized())
			st.add_vertex(radial * profile[i].x + Vector3.UP * profile[i].y)
	for i in profile.size() - 1:
		for s in sides:
			var a := i * (sides + 1) + s
			var b := a + sides + 1
			for k in [a, b, a + 1, a + 1, b, b + 1]:
				st.add_index(k)
	return st.commit()


# A closed convex solid from its triangles, each wound to face away from the centroid (CSG needs a consistent
# outside).
static func hull(tris: Array) -> ArrayMesh:
	var centre: Vector3 = tris.reduce(func(a: Vector3, v: Vector3) -> Vector3: return a + v, Vector3.ZERO) / tris.size()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(0, tris.size(), 3):
		var a: Vector3 = tris[i]
		var b: Vector3 = tris[i + 1]
		var c: Vector3 = tris[i + 2]
		var n := (b - a).cross(c - a)
		var flip := n.dot((a + b + c) / 3.0 - centre) > 0.0
		for v in ([a, c, b] if flip else [a, b, c]):
			st.add_vertex(v)
	st.generate_normals()
	return st.commit()


# Forester's paint on the bark at chest height, in the trunk's frame (axis on Y): a band from the side facing the
# wearer round to the flag's side with arrowheads along it, the last one's tip at the flag's bearing, so the side
# facing the wearer already points the way.
static func fall_arrow(marker_deg: float, radius: float) -> ArrayMesh:
	const H := 1.4
	const BAND := 0.02
	const HEAD := 0.07
	const HEAD_DEG := 14.0
	const EVERY_DEG := 28.0
	const STEP_DEG := 5.0
	var span := WoodcutSim.diff_deg(marker_deg, 180.0)
	var dir := signf(span)
	var r := radius + 0.006
	var at := func(off_deg: float, y: float) -> Vector3: return WoodcutSim.bearing_dir(180.0 + off_deg) * r + Vector3(0, y, 0)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := maxi(ceili(absf(span) / STEP_DEG), 1)
	for i in n:
		var a: float = span * i / n
		var b: float = span * (i + 1) / n
		for v: Vector3 in [at.call(a, H - BAND), at.call(b, H - BAND), at.call(b, H + BAND), at.call(a, H - BAND), at.call(b, H + BAND), at.call(a, H + BAND)]:
			st.add_vertex(v)
	var tip := span
	while tip * dir >= HEAD_DEG:
		for v: Vector3 in [at.call(tip - dir * HEAD_DEG, H - HEAD), at.call(tip, H), at.call(tip - dir * HEAD_DEG, H + HEAD)]:
			st.add_vertex(v)
		tip -= dir * EVERY_DEG
	return st.commit()


static func paint() -> Material:
	return cached("paint", func() -> Material:
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(1.0, 0.4, 0.05)
		m.roughness = 0.9
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		return m)
