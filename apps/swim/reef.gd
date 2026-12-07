class_name SwimReef
extends Node3D

# Open water over a reef: a sandy seabed 3-8 m down (one height function for the look and the swimmer's floor),
# coral heads, schools of fish that circle and scatter from the swimmer, and things to find on the bottom: touch one
# (a hand or the eyes within FIND_M) for FIND_SCORE. Past EDGE a gentle current pushes back toward the middle.

const SIZE := 150.0
const STEP := 2.5
const EDGE := 60.0
const CURRENT := 0.8
const FIND_M := 1.6
const FIND_SCORE := 100.0
const KEEP_OFF := 0.5
const START := Vector3(0.0, 0.0, 8.0)
const FINDS := [
	{"id": "pearl", "label": "a pearl in a giant clam", "x": 12.0, "z": -18.0, "colour": Color(1.0, 0.95, 0.9)},
	{"id": "anchor", "label": "an old anchor", "x": -20.0, "z": -34.0, "colour": Color(0.45, 0.3, 0.2)},
	{"id": "bottle", "label": "a message in a bottle", "x": 28.0, "z": -48.0, "colour": Color(0.3, 0.8, 0.4)},
	{"id": "starfish", "label": "a blue starfish", "x": -34.0, "z": -8.0, "colour": Color(0.2, 0.4, 1.0)},
	{"id": "amphora", "label": "a clay amphora", "x": 4.0, "z": -58.0, "colour": Color(0.8, 0.45, 0.25)},
]
const CORAL := [Color(0.95, 0.45, 0.4), Color(0.95, 0.7, 0.3), Color(0.6, 0.35, 0.75), Color(0.35, 0.75, 0.65),
		Color(0.9, 0.85, 0.6), Color(0.85, 0.3, 0.55)]
const SCHOOLS := 8
const FISH := 24
const PATCHES := 16
const HEADS_PER_PATCH := 7
const ROCKS := 30
const KELP_BEDS := 14
const FISH_COLOURS := [Color(1.0, 0.75, 0.1), Color(0.2, 0.6, 1.0), Color(1.0, 0.4, 0.2), Color(0.85, 0.85, 0.9),
		Color(0.3, 0.9, 0.6), Color(0.95, 0.3, 0.6)]
const SAND := preload("res://swim/sand.gdshader")
const KELP := preload("res://swim/kelp.gdshader")
const FLEE_M := 4.0

var rng := RandomNumberGenerator.new()
var found: Array[String] = []
var markers := {}
var schools := []
var palette: Array[Material] = []
var time := 0.0


static func height(x: float, z: float) -> float:
	var r := Vector2(x, z).length()
	return -3.0 - 0.05 * r - 1.2 * sin(x * 0.11) * cos(z * 0.09) - 0.5 * sin(x * 0.31 + z * 0.23)


func start(sim: SwimSim) -> void:
	sim.room_yaw = 0.0
	sim.body.pos = START
	sim.body.vel = Vector3.ZERO
	found.clear()
	for id in markers:
		markers[id].visible = true


# Returns the label of what was just found, else "".
func update(sim: SwimSim, dt: float, touch: Array) -> String:
	time += dt
	var b := sim.body
	sim.floor_y = height(b.pos.x, b.pos.z) + KEEP_OFF
	var flat := Vector2(b.pos.x, b.pos.z)
	if flat.length() > EDGE:
		var back := -flat.normalized() * CURRENT * (flat.length() - EDGE) * dt
		b.vel += Vector3(back.x, 0.0, back.y)
	swim_fish(sim.eye)
	for f in FINDS:
		if f.id in found:
			continue
		var at := Vector3(f.x, height(f.x, f.z) + 0.2, f.z)
		if not touch.any(func(p: Vector3) -> bool: return p.distance_to(at) < FIND_M):
			continue
		found.append(f.id)
		markers[f.id].visible = false
		b.score += FIND_SCORE
		return f.label
	return ""


func status() -> String:
	return "found %d/%d" % [found.size(), FINDS.size()] + (": " + ", ".join(found) if found.size() > 0 else "")


# --- the look ---

func build() -> void:
	rng.seed = 7
	add_child(seabed())
	for k in CORAL.size():
		palette.append(SwimPool.plain(CORAL[k]))
	# Coral grows in patches with sand between, as on a real reef flat.
	for i in PATCHES:
		var a := rng.randf() * TAU
		var centre := Vector2(cos(a), sin(a)) * sqrt(rng.randf()) * EDGE
		for k in HEADS_PER_PATCH:
			var at := centre + Vector2(rng.randfn(0.0, 3.0), rng.randfn(0.0, 3.0))
			coral_head(Vector3(at.x, 0.0, at.y))
	var stone := SwimPool.plain(Color(0.42, 0.38, 0.34))
	for i in ROCKS:
		var a := rng.randf() * TAU
		var r := sqrt(rng.randf()) * EDGE
		rock(Vector3(cos(a) * r, 0.0, sin(a) * r), stone)
	var kelp_mat := ShaderMaterial.new()
	kelp_mat.shader = KELP
	for i in KELP_BEDS:
		var a := rng.randf() * TAU
		var r := rng.randf_range(10.0, EDGE)
		kelp(Vector3(cos(a) * r, 0.0, sin(a) * r), kelp_mat)
	for f in FINDS:
		markers[f.id] = find_marker(f)
		add_child(markers[f.id])
	var fish := fish_mesh()
	for i in SCHOOLS:
		add_school(i, fish)


func seabed() -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := int(SIZE / STEP)
	var p := func(i: int, j: int) -> Vector3:
		var x := -SIZE / 2 + i * STEP
		var z := -SIZE / 2 + j * STEP
		return Vector3(x, height(x, z), z)
	for i in n:
		for j in n:
			var a: Vector3 = p.call(i, j)
			var b: Vector3 = p.call(i + 1, j)
			var c: Vector3 = p.call(i, j + 1)
			var d: Vector3 = p.call(i + 1, j + 1)
			for v in [a, b, c, b, d, c]:
				st.add_vertex(v)
	st.generate_normals()
	var m := MeshInstance3D.new()
	m.mesh = st.commit()
	var mat := ShaderMaterial.new()
	mat.shader = SAND
	m.material_override = mat
	return m


func coral_head(at: Vector3) -> void:
	var base := Vector3(at.x, height(at.x, at.z), at.z)
	for k in rng.randi_range(2, 5):
		var spot := base + Vector3(rng.randf_range(-1.0, 1.0), 0.0, rng.randf_range(-1.0, 1.0))
		spot.y = height(spot.x, spot.z)
		var mat: Material = palette[rng.randi() % palette.size()]
		match rng.randi() % 5:
			0:
				var brain := blob(SphereMesh.new(), mat, spot, Vector3(1.0, 0.6, 1.0) * rng.randf_range(0.3, 0.7))
				brain.mesh.is_hemisphere = true
			1:
				for b in rng.randi_range(4, 7):
					var tilt := Vector3(rng.randf_range(-0.6, 0.6), 0.0, rng.randf_range(-0.6, 0.6))
					var len := rng.randf_range(0.4, 1.0)
					stick(spot, spot + (Vector3.UP + tilt).normalized() * len, 0.04, mat)
			2:
				var fan := blob(CylinderMesh.new(), mat, spot + Vector3(0.0, 0.5, 0.0), Vector3(1.0, 0.03, 1.0) * rng.randf_range(0.5, 0.9))
				fan.rotation = Vector3(PI / 2, rng.randf() * TAU, 0.0)
			3:
				stick(spot, spot + Vector3.UP * 0.5, 0.06, mat)
				blob(CylinderMesh.new(), mat, spot + Vector3(0.0, 0.5, 0.0), Vector3(rng.randf_range(1.2, 2.0), 0.06, rng.randf_range(1.2, 2.0)))
			_:
				for t in rng.randi_range(3, 6):
					var off := Vector3(rng.randf_range(-0.2, 0.2), 0.0, rng.randf_range(-0.2, 0.2))
					stick(spot + off, spot + off + Vector3.UP * rng.randf_range(0.3, 0.9), 0.07, mat)


# A unit primitive scaled to `size` at `at`.
func blob(mesh: PrimitiveMesh, mat: Material, at: Vector3, size: Vector3) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	if mesh is SphereMesh:
		mesh.radius = 0.5
		mesh.height = 1.0
		mesh.radial_segments = 16
		mesh.rings = 8
	if mesh is CylinderMesh:
		mesh.top_radius = 0.5
		mesh.bottom_radius = 0.5
		mesh.height = 1.0
	mesh.material = mat
	m.mesh = mesh
	m.scale = size
	m.position = at
	add_child(m)
	return m


func stick(from: Vector3, to: Vector3, radius: float, mat: Material) -> void:
	var m := MeshInstance3D.new()
	var c := CapsuleMesh.new()
	c.radius = radius
	c.height = from.distance_to(to) + 2.0 * radius
	c.radial_segments = 8
	c.rings = 2
	c.material = mat
	m.mesh = c
	add_child(m)
	Body.span(m, from, to)


func rock(at: Vector3, mat: Material) -> void:
	var r := blob(SphereMesh.new(), mat, Vector3(at.x, height(at.x, at.z), at.z),
			Vector3(rng.randf_range(0.8, 2.5), rng.randf_range(0.5, 1.4), rng.randf_range(0.8, 2.5)))
	r.mesh.radial_segments = 7
	r.mesh.rings = 4
	r.rotation.y = rng.randf() * TAU


func kelp(at: Vector3, mat: Material) -> void:
	for k in rng.randi_range(5, 10):
		var spot := at + Vector3(rng.randf_range(-1.5, 1.5), 0.0, rng.randf_range(-1.5, 1.5))
		var h := minf(rng.randf_range(1.5, 4.0), -height(spot.x, spot.z) - 0.8)
		var m := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(0.18, h)
		q.material = mat
		m.mesh = q
		m.position = Vector3(spot.x, height(spot.x, spot.z) + h / 2, spot.z)
		m.rotation.y = rng.randf() * TAU
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(m)


func find_marker(f: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.position = Vector3(f.x, height(f.x, f.z) + 0.05, f.z)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = f.colour
	mat.emission_enabled = true
	mat.emission = f.colour
	mat.emission_energy_multiplier = 0.35
	mat.roughness = 0.4
	match f.id:
		"pearl":
			var shell := SwimPool.plain(Color(0.75, 0.62, 0.66))
			var low := blob(SphereMesh.new(), shell, Vector3.ZERO, Vector3(0.7, 0.25, 0.5))
			low.mesh.is_hemisphere = true
			low.rotation.x = PI
			low.position.y = 0.12
			var lid := blob(SphereMesh.new(), shell, Vector3(0.0, 0.12, 0.25), Vector3(0.7, 0.25, 0.5))
			lid.mesh.is_hemisphere = true
			lid.rotation.x = -0.7
			for m: Node in [low, lid]:
				remove_child(m)
				root.add_child(m)
			root.add_child(piece(SphereMesh.new(), mat, Vector3(0.0, 0.16, 0.0), Vector3.ONE * 0.12))
		"anchor":
			root.rotation.z = 1.2
			root.add_child(piece(CylinderMesh.new(), mat, Vector3(0.0, 0.6, 0.0), Vector3(0.08, 1.2, 0.08)))
			root.add_child(piece(CylinderMesh.new(), mat, Vector3(0.0, 1.05, 0.0), Vector3(0.06, 0.7, 0.06), Vector3(0.0, 0.0, PI / 2)))
			for side in [-1.0, 1.0]:
				root.add_child(piece(CylinderMesh.new(), mat, Vector3(side * 0.22, 0.12, 0.0), Vector3(0.07, 0.55, 0.07), Vector3(0.0, 0.0, side * 0.9)))
			var ring := MeshInstance3D.new()
			var t := TorusMesh.new()
			t.inner_radius = 0.08
			t.outer_radius = 0.12
			t.material = mat
			ring.mesh = t
			ring.position.y = 1.3
			ring.rotation.x = PI / 2
			root.add_child(ring)
		"bottle":
			var glass := mat.duplicate() as StandardMaterial3D
			glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			glass.albedo_color = Color(f.colour, 0.55)
			root.rotation = Vector3(0.0, 0.6, PI / 2 - 0.15)
			root.add_child(piece(CylinderMesh.new(), glass, Vector3(0.0, 0.12, 0.0), Vector3(0.11, 0.24, 0.11)))
			root.add_child(piece(CylinderMesh.new(), glass, Vector3(0.0, 0.29, 0.0), Vector3(0.04, 0.1, 0.04)))
			root.add_child(piece(CylinderMesh.new(), SwimPool.plain(Color(0.6, 0.45, 0.3)), Vector3(0.0, 0.35, 0.0), Vector3(0.035, 0.04, 0.035)))
			root.add_child(piece(CylinderMesh.new(), SwimPool.plain(Color(0.95, 0.92, 0.8)), Vector3(0.0, 0.12, 0.0), Vector3(0.05, 0.16, 0.05)))
		"starfish":
			root.add_child(piece(CylinderMesh.new(), mat, Vector3(0.0, 0.02, 0.0), Vector3(0.12, 0.04, 0.12)))
			for k in 5:
				var arm := piece(CylinderMesh.new(), mat, Vector3.ZERO, Vector3(0.06, 0.18, 0.04))
				arm.mesh.top_radius = 0.15
				var dir := Vector3(cos(TAU * k / 5), 0.0, sin(TAU * k / 5))
				arm.transform = Transform3D(Basis(dir.cross(Vector3.UP), dir, Vector3.UP) * Basis.from_scale(Vector3(0.06, 0.18, 0.04)), dir * 0.13 + Vector3.UP * 0.02)
				root.add_child(arm)
		"amphora":
			root.rotation = Vector3(0.3, 0.0, PI / 2 - 0.1)
			root.position.y += 0.2
			root.add_child(piece(SphereMesh.new(), mat, Vector3(0.0, 0.3, 0.0), Vector3(0.32, 0.55, 0.32)))
			root.add_child(piece(CylinderMesh.new(), mat, Vector3(0.0, 0.65, 0.0), Vector3(0.1, 0.25, 0.1)))
			for side in [-1.0, 1.0]:
				root.add_child(piece(CylinderMesh.new(), mat, Vector3(side * 0.1, 0.62, 0.0), Vector3(0.03, 0.18, 0.03), Vector3(0.0, 0.0, side * 0.5)))
	# A faint shaft of light above it, to be found from the surface.
	var beam := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = 0.5
	c.bottom_radius = 0.2
	c.height = 4.0
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glow.albedo_color = Color(1.0, 0.95, 0.7, 0.08)
	glow.cull_mode = BaseMaterial3D.CULL_DISABLED
	c.material = glow
	beam.mesh = c
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beam.top_level = true
	beam.position = root.position + Vector3(0.0, 2.0, 0.0)
	root.add_child(beam)
	return root


func piece(mesh: PrimitiveMesh, mat: Material, at: Vector3, size: Vector3, rot := Vector3.ZERO) -> MeshInstance3D:
	var m := blob(mesh, mat, at, size)
	remove_child(m)
	m.rotation = rot
	return m


# A small fish pointing -Z: a stretched diamond body and a tail fin.
static func fish_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var nose := Vector3(0.0, 0.0, -0.16)
	var back := Vector3(0.0, 0.0, 0.1)
	var ring := [Vector3(0.0, 0.06, -0.02), Vector3(0.025, 0.0, -0.02), Vector3(0.0, -0.05, -0.02), Vector3(-0.025, 0.0, -0.02)]
	for i in 4:
		var a: Vector3 = ring[i]
		var b: Vector3 = ring[(i + 1) % 4]
		for v in [nose, b, a, back, a, b]:
			st.add_vertex(v)
	var tail := [Vector3(0.0, 0.0, 0.08), Vector3(0.0, 0.06, 0.2), Vector3(0.0, -0.06, 0.2)]
	for v in tail + [tail[0], tail[2], tail[1]]:
		st.add_vertex(v)
	st.generate_normals()
	return st.commit()


func add_school(i: int, fish: ArrayMesh) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var mesh := fish.duplicate() as ArrayMesh
	mesh.surface_set_material(0, mat)
	mm.mesh = mesh
	mm.instance_count = FISH
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	add_child(node)
	var a := TAU * i / SCHOOLS
	var centre := Vector3(cos(a), 0.0, sin(a)) * rng.randf_range(8.0, 45.0)
	centre.y = height(centre.x, centre.z) + rng.randf_range(1.0, 2.5)
	var colour: Color = FISH_COLOURS[i % FISH_COLOURS.size()]
	var size := rng.randf_range(0.8, 2.0)
	var offsets := []
	for k in FISH:
		offsets.append(Vector3(rng.randf_range(-1.2, 1.2), rng.randf_range(-0.5, 0.5), rng.randf_range(-1.2, 1.2)))
		mm.set_instance_color(k, colour.lightened(rng.randf_range(0.0, 0.25)))
	schools.append({"mm": mm, "centre": centre, "radius": rng.randf_range(3.0, 8.0), "rate": rng.randf_range(0.12, 0.3),
			"offsets": offsets, "spread": 1.0, "size": size})


func swim_fish(eye: Vector3) -> void:
	for s in schools:
		var a: float = time * s.rate
		var c: Vector3 = s.centre + Vector3(cos(a), 0.15 * sin(3.0 * a), sin(a)) * s.radius
		var ahead := Vector3(-sin(a), 0.0, cos(a))
		var near := clampf(1.0 - c.distance_to(eye) / FLEE_M, 0.0, 1.0)
		s.spread = lerpf(s.spread, 1.0 + 3.0 * near, 0.05)
		for k in FISH:
			var o: Vector3 = s.offsets[k] * s.spread + Vector3(0.0, 0.1 * sin(time * 2.0 + k), 0.0)
			var wag := Basis(Vector3.UP, 0.25 * sin(time * 9.0 + k))
			s.mm.set_instance_transform(k, Transform3D((Basis.looking_at(ahead) * wag).scaled(Vector3.ONE * s.size), c + o))
