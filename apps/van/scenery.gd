extends Node3D
## Procedural camping spot: one polar terrain+mountain mesh, a lake on the +z side, MultiMesh conifers.

const GROUND_Y := -0.676
const WATER_Y := GROUND_Y - 0.5
const VAN_CENTER := Vector2(0.4, 0.0)
const LAKE_CENTER := Vector2(-5.0, 52.0)
const LAKE_RADII := Vector2(60.0, 42.0)
const LAKE_BED := -4.0
const RINGS := 140
const SEGMENTS := 256
const OUTER_RADIUS := 1800.0
const TREE_CAP := 500

var rolling := _noise(11, 0.012, 3)
var hills := _noise(12, 0.004, 4)
var ridges := _noise(13, 0.0028, 4)
var shore_wobble := _noise(14, 0.03, 2)
var speckle := _noise(15, 0.4, 2)
var cluster := _noise(16, 0.025, 2)


static func _noise(seed_: int, freq: float, octaves: int) -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.seed = seed_
	n.frequency = freq
	n.fractal_octaves = octaves
	return n


func _ready() -> void:
	add_child(_instance(build_terrain(), _vertex_color_material(0.95, 0.0)))
	add_child(_instance(build_water(), _water_material(), false))
	add_child(_trees())


func _instance(mesh: Mesh, mat: Material, shadows := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


func _vertex_color_material(rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = rough
	m.metallic = metal
	m.metallic_specular = 0.0
	return m


func _water_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.08, 0.27, 0.40)
	m.roughness = 0.06
	m.metallic = 0.35
	return m


func lake_distance(x: float, z: float) -> float:
	var p := Vector2(x, z) - LAKE_CENTER
	return Vector2(p.x / LAKE_RADII.x, p.y / LAKE_RADII.y).length() + shore_wobble.get_noise_2d(x, z) * 0.06


func ridge(x: float, z: float) -> float:
	var v := 1.0 - absf(ridges.get_noise_2d(x, z))
	return v * v


func mountain_height(x: float, z: float, r: float) -> float:
	return maxf(r - 250.0, 0.0) * 0.30 * pow(ridge(x, z), 1.3) * smoothstep(250.0, 600.0, r)


func height(x: float, z: float) -> float:
	var r := Vector2(x, z).distance_to(VAN_CENTER)
	var near := smoothstep(6.0, 30.0, r)
	var h := GROUND_Y + near * (rolling.get_noise_2d(x, z) * 2.2 + hills.get_noise_2d(x, z) * 10.0 * smoothstep(60.0, 400.0, r))
	h += mountain_height(x, z, r)
	return lerpf(h, LAKE_BED, 1.0 - smoothstep(0.85, 1.15, lake_distance(x, z)))


func van_distance(x: float, z: float) -> float:
	var dx := maxf(maxf(-3.2 - x, x - 4.0), 0.0)
	var dz := maxf(absf(z) - 1.6, 0.0)
	return Vector2(dx, dz).length()


func color_at(x: float, z: float, h: float) -> Color:
	var r := Vector2(x, z).distance_to(VAN_CENTER)
	var s := speckle.get_noise_2d(x, z)
	var grass := Color(0.36, 0.55, 0.18).lerp(Color(0.50, 0.66, 0.24), 0.5 + 0.5 * rolling.get_noise_2d(x * 3.0, z * 3.0))
	grass = grass.lerp(Color(0.22, 0.40, 0.16), smoothstep(80.0, 400.0, r) * 0.7)
	var rv := ridge(x, z)
	var m := mountain_height(x, z, r)
	var c := grass.lerp(Color(0.46, 0.43, 0.40), smoothstep(0.40, 0.55, rv) * smoothstep(30.0, 80.0, m))
	c = c.lerp(Color(0.95, 0.96, 1.0), smoothstep(0.78, 0.84, rv) * smoothstep(80.0, 140.0, m))
	var shore := (1.0 - smoothstep(WATER_Y + 0.1, WATER_Y + 0.45, h)) * (1.0 - smoothstep(1.0, 1.35, lake_distance(x, z)))
	c = c.lerp(Color(0.62, 0.56, 0.42), shore)
	c = c.lerp(Color(0.12, 0.17, 0.2), 1.0 - smoothstep(WATER_Y - 0.6, WATER_Y, h))
	var dirt := 1.0 - smoothstep(0.4, 2.5, van_distance(x, z) + s * 0.9)
	c = c.lerp(Color(0.52, 0.42, 0.28).lerp(Color(0.42, 0.35, 0.26), 0.5 + 0.5 * s), dirt)
	return c * (1.0 + s * 0.05)


func build_terrain() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in RINGS + 1:
		var r := OUTER_RADIUS * pow(float(i) / RINGS, 2.2)
		for j in SEGMENTS:
			var a := TAU * j / SEGMENTS
			var x := VAN_CENTER.x + r * cos(a)
			var z := VAN_CENTER.y + r * sin(a)
			var h := height(x, z)
			st.set_color(color_at(x, z, h))
			st.add_vertex(Vector3(x, h, z))
	for i in RINGS:
		for j in SEGMENTS:
			var j2 := (j + 1) % SEGMENTS
			var a := i * SEGMENTS + j
			var b := (i + 1) * SEGMENTS + j
			var c := i * SEGMENTS + j2
			var d := (i + 1) * SEGMENTS + j2
			for k in [a, b, c, c, b, d]:
				st.add_index(k)
	st.generate_normals()
	return st.commit()


func build_water() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	st.add_vertex(Vector3(LAKE_CENTER.x, WATER_Y, LAKE_CENTER.y))
	for j in 65:
		var a := TAU * j / 64.0
		st.set_normal(Vector3.UP)
		st.add_vertex(Vector3(LAKE_CENTER.x + cos(a) * LAKE_RADII.x * 1.2, WATER_Y, LAKE_CENTER.y + sin(a) * LAKE_RADII.y * 1.2))
	for j in 64:
		for k in [0, j + 1, j + 2]:
			st.add_index(k)
	return st.commit()


func tree_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sides := 6
	st.set_color(Color(0.30, 0.20, 0.12))
	_cone(st, 0.0, 1.6, 0.22, 0.18, sides)
	var tiers := [[1.0, 3.6, 1.9], [2.6, 3.4, 1.5], [4.2, 3.0, 1.05]]
	for t in tiers:
		st.set_color(Color(0.10, 0.27, 0.13).lerp(Color(0.16, 0.36, 0.16), (t[0] - 1.0) / 4.0))
		_cone(st, t[0], t[1], t[2], 0.0, sides)
	st.generate_normals()
	return st.commit()


## Frustum from radius r0 at y0 to r1 at y0+h; r1 = 0 gives a cone.
func _cone(st: SurfaceTool, y0: float, h: float, r0: float, r1: float, sides: int) -> void:
	for k in sides:
		var a0 := TAU * k / sides
		var a1 := TAU * (k + 1) / sides
		var b0 := Vector3(cos(a0) * r0, y0, sin(a0) * r0)
		var b1 := Vector3(cos(a1) * r0, y0, sin(a1) * r0)
		var t0 := Vector3(cos(a0) * r1, y0 + h, sin(a0) * r1)
		var t1 := Vector3(cos(a1) * r1, y0 + h, sin(a1) * r1)
		for v in [b0, t0, b1, b1, t0, t1]:
			st.add_vertex(v)


func tree_allowed(x: float, z: float) -> bool:
	var r := Vector2(x, z).distance_to(VAN_CENTER)
	if r < 15.0 or lake_distance(x, z) < 1.3:
		return false
	var rear_corridor := x > 3.0 and absf(z) < 8.0 and x < 80.0
	var door_corridor := z > 0.0 and absf(x - VAN_CENTER.x) < 6.0 and z < 14.0
	return not (rear_corridor or door_corridor)


func tree_transforms() -> Array[Transform3D]:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var out: Array[Transform3D] = []
	for _n in 8000:
		if out.size() >= TREE_CAP:
			break
		var a := rng.randf() * TAU
		var r := 15.0 + 70.0 * sqrt(rng.randf())
		var x := VAN_CENTER.x + r * cos(a)
		var z := VAN_CENTER.y + r * sin(a)
		if cluster.get_noise_2d(x, z) < 0.12 or not tree_allowed(x, z):
			continue
		var s := rng.randf_range(0.5, 1.0)
		var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * rng.randf_range(0.9, 1.3), s))
		out.append(Transform3D(basis, Vector3(x, height(x, z) - 0.1, z)))
	return out


func _trees() -> MultiMeshInstance3D:
	var xf := tree_transforms()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = tree_mesh()
	mm.instance_count = xf.size()
	var rng := RandomNumberGenerator.new()
	rng.seed = 8
	for i in xf.size():
		mm.set_instance_transform(i, xf[i])
		mm.set_instance_color(i, Color.WHITE.lerp(Color(0.8, 1.0, 0.8), rng.randf()) * rng.randf_range(0.8, 1.15))
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = _vertex_color_material(0.9, 0.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi
