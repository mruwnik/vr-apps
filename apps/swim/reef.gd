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
const SCHOOLS := 5
const FISH := 14
const FLEE_M := 4.0

var rng := RandomNumberGenerator.new()
var found: Array[String] = []
var markers := {}
var schools := []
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
	for i in 90:
		var a := rng.randf() * TAU
		var r := sqrt(rng.randf()) * EDGE
		coral_head(Vector3(cos(a) * r, 0.0, sin(a) * r))
	for f in FINDS:
		markers[f.id] = find_marker(f)
		add_child(markers[f.id])
	for i in SCHOOLS:
		add_school(i)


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
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.62, 0.58, 0.45)
	mat.roughness = 0.95
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.material_override = mat
	return m


func coral_head(at: Vector3) -> void:
	var base := Vector3(at.x, height(at.x, at.z), at.z)
	for k in rng.randi_range(2, 6):
		var m := MeshInstance3D.new()
		var mat := SwimPool.plain(CORAL[rng.randi() % CORAL.size()])
		if rng.randf() < 0.5:
			var s := SphereMesh.new()
			s.radius = rng.randf_range(0.2, 0.7)
			s.height = s.radius * rng.randf_range(1.0, 1.6)
			s.material = mat
			m.mesh = s
		else:
			var c := CylinderMesh.new()
			c.top_radius = rng.randf_range(0.05, 0.25)
			c.bottom_radius = c.top_radius * 0.6
			c.height = rng.randf_range(0.4, 1.8)
			c.material = mat
			m.mesh = c
		m.position = base + Vector3(rng.randf_range(-0.8, 0.8), 0.3, rng.randf_range(-0.8, 0.8))
		m.rotation = Vector3(rng.randf_range(-0.3, 0.3), rng.randf() * TAU, rng.randf_range(-0.3, 0.3))
		add_child(m)


func find_marker(f: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.position = Vector3(f.x, height(f.x, f.z) + 0.2, f.z)
	var m := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = 0.22
	s.height = 0.44
	var mat := StandardMaterial3D.new()
	mat.albedo_color = f.colour
	mat.emission_enabled = true
	mat.emission = f.colour
	mat.emission_energy_multiplier = 1.5
	s.material = mat
	m.mesh = s
	root.add_child(m)
	# A faint shaft of light above it, to be seen from the surface.
	var beam := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = 0.3
	c.bottom_radius = 0.3
	c.height = 3.0
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glow.albedo_color = Color(f.colour, 0.18)
	c.material = glow
	beam.mesh = c
	beam.position.y = 1.5
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(beam)
	return root


func add_school(i: int) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var fish := PrismMesh.new()
	fish.size = Vector3(0.06, 0.12, 0.28)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	fish.material = mat
	mm.mesh = fish
	mm.instance_count = FISH
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	add_child(node)
	var a := TAU * i / SCHOOLS
	var centre := Vector3(cos(a), 0.0, sin(a)) * rng.randf_range(10.0, 40.0)
	centre.y = height(centre.x, centre.z) + rng.randf_range(1.0, 2.0)
	var colour := Color.from_hsv(rng.randf(), 0.7, 1.0)
	var offsets := []
	for k in FISH:
		offsets.append(Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.4, 0.4), rng.randf_range(-1, 1)))
		mm.set_instance_color(k, colour.lightened(rng.randf_range(0.0, 0.3)))
	schools.append({"mm": mm, "centre": centre, "radius": rng.randf_range(3.0, 7.0), "rate": rng.randf_range(0.15, 0.3),
			"offsets": offsets, "spread": 1.0})


func swim_fish(eye: Vector3) -> void:
	for s in schools:
		var a: float = time * s.rate
		var c: Vector3 = s.centre + Vector3(cos(a), 0.15 * sin(3.0 * a), sin(a)) * s.radius
		var ahead := Vector3(-sin(a), 0.0, cos(a))
		var near := clampf(1.0 - c.distance_to(eye) / FLEE_M, 0.0, 1.0)
		s.spread = lerpf(s.spread, 1.0 + 3.0 * near, 0.05)
		for k in FISH:
			var o: Vector3 = s.offsets[k] * s.spread + Vector3(0.0, 0.1 * sin(time * 2.0 + k), 0.0)
			var at := c + o
			s.mm.set_instance_transform(k, Transform3D(Basis.looking_at(ahead) * Basis(Vector3.RIGHT, -PI / 2), at))
