class_name SoarCockpit
extends Node3D

# The rider's own bird, drawn in its body frame so it banks and pitches with the flight even when the view stays level:
# head and beak just below the eyes, the white ruff, the body, and both wings exactly as the flight model has them
# (each blade element a strip from leading to trailing edge), with the slotted primaries at the tips.

const FINGERS := 6
const FINGER_SPREAD := 0.5
const FINGER_LENGTH := 0.35

var species: SoarSpecies
var wings := MeshInstance3D.new()
var mesh := ImmediateMesh.new()
var colours := {}


# body: false draws the wings alone (the instruments' wing diagram).
func build(p_species: SoarSpecies, body := true) -> void:
	species = p_species
	for key: String in species.data.colors:
		var c: Array = species.data.colors[key]
		colours[key] = Color(c[0], c[1], c[2])
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.roughness = 0.85
	wings.mesh = mesh
	wings.material_override = mat
	add_child(wings)
	if not body:
		return
	var d: Dictionary = species.data
	# The eyes ride a little above and behind the head (see the species file), so head and beak sit ahead and below
	# them as a fixed reference, the way a cockpit's nose does.
	var head := Vector3(0.0, -0.06, -d.head_ahead_m)
	part(SphereMesh.new(), Vector3(0.06, 0.06, 0.1), head, colours.head)
	var beak := CylinderMesh.new()
	beak.top_radius = 0.15
	part(beak, Vector3(0.03, 0.1, 0.035), head + Vector3(0.0, -0.01, -0.09), colours.beak, Basis(Vector3.RIGHT, -1.7))
	part(SphereMesh.new(), Vector3(0.2, 0.13, 0.15), head + Vector3(0.0, -0.06, 0.13), colours.ruff)
	part(CapsuleMesh.new(), Vector3(0.24, 0.75, 0.24), Vector3(0.0, -0.05, 0.08), colours.body, Basis(Vector3.RIGHT, PI / 2))


func part(m: PrimitiveMesh, size: Vector3, at: Vector3, colour: Color, turn := Basis.IDENTITY) -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = colour
	mat.roughness = 0.8
	m.material = mat
	var n := MeshInstance3D.new()
	n.mesh = m
	# Godot's primitives: a sphere 1 m across, cylinders and capsules 2 m long.
	var fit := Vector3.ONE if m is SphereMesh else Vector3(1.0, 0.5, 1.0)
	n.transform = Transform3D(turn * Basis.from_scale(size * fit), at)
	add_child(n)


# Redraws the wings from the flight model's elements (body frame).
# warn: a stalling wing turns red.
func draw(flight: SoarFlight, warn := false) -> void:
	mesh.clear_surfaces()
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for side in flight.elements:
		var stalled: bool = warn and flight.telemetry.has(side) and flight.telemetry[side].stall > 0.3
		var tint := func(c: Color) -> Color: return c.lerp(Color(1.0, 0.15, 0.1), 0.7) if stalled else c
		var els: Array = flight.elements[side]
		var step: float = species.semi_span() * flight.shapes[side].span / els.size()
		var edges := []
		for e: Dictionary in els:
			var c: float = e.area / step
			edges.append([e.pos + e.chord * 0.25 * c, e.pos - e.chord * 0.75 * c])
		var root := Vector3(signf(els[0].pos.x) * species.root(), 0.0, 0.0)
		var root_c: float = els[0].area / step
		edges.push_front([root + Vector3.FORWARD * 0.25 * root_c, root + Vector3.BACK * 0.75 * root_c])
		for i in edges.size() - 1:
			var band: Color = tint.call(colours.coverts if i > 0 and i < edges.size() * 0.6 else colours.body)
			quad(edges[i][0], edges[i + 1][0], edges[i + 1][1].lerp(edges[i + 1][0], 0.35), edges[i][1].lerp(edges[i][0], 0.35), band)
			quad(edges[i][1].lerp(edges[i][0], 0.35), edges[i + 1][1].lerp(edges[i + 1][0], 0.35), edges[i + 1][1], edges[i][1], tint.call(colours.body))
		fingers(els[-1], edges[-1], step, tint.call(colours.body))
	mesh.surface_end()


func fingers(tip: Dictionary, edge: Array, step: float, colour: Color) -> void:
	var out: Vector3 = tip.span_dir
	for f in FINGERS:
		var u := float(f) / (FINGERS - 1)
		var base: Vector3 = edge[0].lerp(edge[1], u * 0.8)
		var dir := out.rotated(tip.normal, (u - 0.35) * FINGER_SPREAD * signf(tip.pos.x))
		var length := FINGER_LENGTH * (1.0 - 0.5 * absf(u - 0.35)) * clampf(step * 8.0 / species.semi_span(), 0.3, 1.0)
		var width: float = 0.035
		var side: Vector3 = tip.chord * width
		quad(base + side, base + dir * length + side * 0.4, base + dir * length - side * 0.4, base - side, colour)


func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, colour: Color) -> void:
	for p in [a, b, c, a, c, d]:
		mesh.surface_set_color(colour)
		mesh.surface_add_vertex(p)
