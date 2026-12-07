class_name PaddleBoatView
extends Node3D

# The boat as seen: a hull (kayak: a slim decked hull with a cockpit and spray deck; canoe: wider and open), the paddle through the
# hands with its blades, and splashes where a blade goes in or comes out. Lives in the boat frame.

const COLOURS := {"kayak": Color(0.95, 0.55, 0.1), "canoe": Color(0.2, 0.45, 0.3)}
const BLADE_W := 0.17
const SHAFT_R := 0.016

var hull := MeshInstance3D.new()
var rim := MeshInstance3D.new()
# The spray deck, closing the cockpit round the paddler.
var skirt := MeshInstance3D.new()
var shaft := MeshInstance3D.new()
var blades: Array[MeshInstance3D] = []
var splashes: Array[CPUParticles3D] = []
var paddle_mat := StandardMaterial3D.new()


func _init() -> void:
	add_child(hull)
	add_child(rim)
	add_child(skirt)
	paddle_mat.albedo_color = Color(0.12, 0.12, 0.14)
	paddle_mat.roughness = 0.4
	var cyl := CylinderMesh.new()
	cyl.top_radius = SHAFT_R
	cyl.bottom_radius = SHAFT_R
	cyl.height = 1.0
	cyl.radial_segments = 8
	shaft.mesh = cyl
	shaft.material_override = paddle_mat
	add_child(shaft)
	for i in 2:
		var b := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(BLADE_W, 1.0, 0.012)
		b.mesh = box
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.85, 0.2, 0.15)
		b.material_override = m
		add_child(b)
		blades.append(b)
		splashes.append(splash())


func build(boat: PaddleBoat) -> void:
	var p := boat.p
	hull.mesh = hull_mesh(p)
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.albedo_color = COLOURS[boat.kind]
	m.roughness = 0.35
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	hull.material_override = m
	hull.transform = Transform3D.IDENTITY
	rim.visible = p.double
	skirt.visible = p.double
	if not p.double:
		blades[1].visible = false
		return
	blades[1].visible = true
	var ring := TorusMesh.new()
	ring.inner_radius = 0.23
	ring.outer_radius = 0.27
	ring.rings = 32
	rim.mesh = ring
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.06, 0.06, 0.07)
	rim.material_override = dark
	rim.transform = Transform3D(Basis.IDENTITY.scaled(Vector3(1.0, 0.6, 1.9)), Vector3(0, deck_y(p, 0.1) + 0.01, 0.12))
	var disc := CylinderMesh.new()
	disc.top_radius = 0.24
	disc.bottom_radius = 0.24
	disc.height = 0.01
	skirt.mesh = disc
	skirt.material_override = dark
	skirt.transform = Transform3D(Basis.IDENTITY.scaled(Vector3(1.0, 1.0, 1.9)), Vector3(0, deck_y(p, 0.1) - 0.005, 0.12))


const DECK := Color(1.0, 1.0, 1.0)
const BOTTOM := Color(0.55, 0.55, 0.6)
const STATIONS := 28
const AROUND := 20


static func half_width(p: Dictionary, z: float) -> float:
	var u := clampf(2.0 * z / p.length, -1.0, 1.0)
	return p.beam / 2.0 * pow(1.0 - pow(absf(u), 2.2), 0.7)


static func deck_y(p: Dictionary, z: float) -> float:
	var u := clampf(2.0 * z / p.length, -1.0, 1.0)
	return 0.06 + (0.12 if p.double else 0.26) * (1.0 - u * u)


# A lofted hull: elliptical sections, pointed ends, half under the water. A kayak is decked over; a canoe is open,
# its sides rising to the gunwales.
static func hull_mesh(p: Dictionary) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings := []
	for i in STATIONS + 1:
		var z: float = (-0.5 + float(i) / STATIONS) * p.length
		var u: float = 2.0 * z / p.length
		var w := half_width(p, z)
		var keel := 0.17 * pow(maxf(1.0 - u * u, 0.0), 0.8)
		var top := deck_y(p, z)
		var ring := []
		var last := AROUND if p.double else AROUND / 2
		for j in last + 1:
			var a := TAU * j / AROUND if p.double else PI * j / (AROUND / 2)
			var x := w * cos(a)
			var y := top * sin(a) if p.double and sin(a) > 0.0 else -keel * absf(sin(a))
			if not p.double and (j == 0 or j == last):
				y = top
			ring.append(Vector3(x, y, z))
		rings.append(ring)
	for i in STATIONS:
		for j in rings[i].size() - 1:
			var quad: Array = [rings[i][j], rings[i + 1][j], rings[i + 1][j + 1], rings[i][j + 1]]
			for k in [0, 1, 2, 0, 2, 3]:
				var v: Vector3 = quad[k]
				st.set_color(DECK if v.y > 0.01 else BOTTOM)
				st.add_vertex(v)
	st.generate_normals()
	return st.commit()


# The paddle drawn from the physics' blades (boat frame).
func draw(boat: PaddleBoat) -> void:
	if boat.blades.is_empty():
		return
	var ends: Array = [boat.blades[0].tip, boat.blades[-1].tip]
	if not boat.p.double:
		var b: Dictionary = boat.blades[0]
		ends = [b.tip, b.tip + (b.root - b.tip).normalized() * boat.paddle_m]
	shaft.transform = along(ends[0], ends[1], 1.0)
	for i in boat.blades.size():
		var b: Dictionary = boat.blades[i]
		var face := PaddleBoat.face(b.root - b.tip, Vector3.FORWARD)
		var axis: Vector3 = (b.root - b.tip).normalized()
		var basis := Basis(axis.cross(face).normalized(), axis, face)
		blades[i].transform = Transform3D(basis.scaled(Vector3(1.0, boat.p.blade_len, 1.0)), (b.tip + b.root) / 2.0)


# A unit Y-cylinder stretched from a to b.
static func along(a: Vector3, b: Vector3, width: float) -> Transform3D:
	var y := b - a
	var x := y.cross(Vector3.UP if absf(y.normalized().y) < 0.99 else Vector3.RIGHT).normalized()
	var z := x.cross(y).normalized()
	return Transform3D(Basis(x * width, y, z * width), (a + b) / 2.0)


func splash_at(i: int, at: Vector3, strength: float) -> void:
	var s := splashes[i]
	s.position = Vector3(at.x, 0.02, at.z)
	s.initial_velocity_min = 0.6 + strength
	s.initial_velocity_max = 1.2 + 2.0 * strength
	s.restart()


func splash() -> CPUParticles3D:
	var s := CPUParticles3D.new()
	s.emitting = false
	s.one_shot = true
	s.amount = 28
	s.lifetime = 0.7
	s.explosiveness = 0.85
	s.direction = Vector3.UP
	s.spread = 35.0
	s.gravity = Vector3(0, -9.8, 0)
	s.scale_amount_min = 0.5
	s.scale_amount_max = 1.2
	var drop := SphereMesh.new()
	drop.radius = 0.018
	drop.height = 0.036
	drop.radial_segments = 6
	drop.rings = 3
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.9, 0.96, 1.0, 0.85)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	drop.material = m
	s.mesh = drop
	add_child(s)
	return s
