class_name Chassis
extends Node3D

# What stands the van on the ground: wheels at the drawings' axles and track, a dark underbody down to 0.25 m above
# the ground, side skirts with wheel openings, bumpers. Van frame (x rearward, y up from the floor line).

const TYRE_RADIUS := 0.355 # 235/65 R16
const TYRE_WIDTH := 0.235
const RIM_RADIUS := 0.2
const UNDERBODY_CLEARANCE := 0.25
const WHEEL_OPENING := 0.45
const SKIRT_DEPTH := 0.3

var ground_y: float


func _init(shell: Dictionary, half_width: float) -> void:
	name = "Chassis"
	var cab: Dictionary = shell.cab
	ground_y = -cab.floor_height_above_ground.value
	var front: float = cab.profile_side_xy.front_fascia_bottom.x
	var rear: float = cab.axles_x.rear + cab.overall.rear_overhang
	var dark := Materials.cab_plastic()
	var bottom := ground_y + UNDERBODY_CLEARANCE
	var inner := half_width - 0.05
	add_child(block(Vector3(front + 0.2, bottom, -inner), Vector3(rear - 0.1, 0, inner), dark))
	for side in [1.0, -1.0]:
		for span in skirt_spans(front, rear, [cab.axles_x.front, cab.axles_x.rear]):
			add_child(block(Vector3(span.x, -SKIRT_DEPTH, side * (half_width - 0.04)), Vector3(span.y, 0, side * half_width), dark))
	add_child(block(Vector3(front - 0.06, ground_y + 0.3, -half_width), Vector3(front + 0.12, ground_y + 0.6, half_width), dark))
	add_child(block(Vector3(rear - 0.05, ground_y + 0.3, -half_width), Vector3(rear + 0.1, ground_y + 0.58, half_width), dark))
	for w in wheels(shell):
		add_wheel(w)


# Centres of the four wheels.
static func wheels(shell: Dictionary) -> Array[Vector3]:
	var cab: Dictionary = shell.cab
	var y: float = -cab.floor_height_above_ground.value + TYRE_RADIUS
	var out: Array[Vector3] = []
	for axle in [[cab.axles_x.front, cab.track.front], [cab.axles_x.rear, cab.track.rear]]:
		for side in [1.0, -1.0]:
			out.append(Vector3(axle[0], y, side * axle[1] / 2))
	return out


# Stretches of [front, rear] along x clear of the wheel openings.
static func skirt_spans(front: float, rear: float, axles: Array) -> Array[Vector2]:
	var out: Array[Vector2] = []
	var start := front
	for a in axles:
		out.append(Vector2(start, a - WHEEL_OPENING))
		start = a + WHEEL_OPENING
	out.append(Vector2(start, rear))
	return out


func add_wheel(at: Vector3) -> void:
	var tyre := CylinderMesh.new()
	tyre.top_radius = TYRE_RADIUS
	tyre.bottom_radius = TYRE_RADIUS
	tyre.height = TYRE_WIDTH
	tyre.radial_segments = 32
	var rim := CylinderMesh.new()
	rim.top_radius = RIM_RADIUS
	rim.bottom_radius = RIM_RADIUS
	rim.height = TYRE_WIDTH + 0.01
	rim.radial_segments = 24
	var axis := Basis(Vector3.RIGHT, PI / 2)
	for part in [[tyre, rubber()], [rim, Materials.metal()]]:
		var node := MeshInstance3D.new()
		node.mesh = part[0]
		node.material_override = part[1]
		node.transform = Transform3D(axis, at)
		add_child(node)


static func rubber() -> Material:
	return Materials.cached("rubber", func() -> Material:
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.05, 0.05, 0.05)
		m.roughness = 0.9
		return m)


# A box between two opposite corners.
static func block(a: Vector3, b: Vector3, mat: Material) -> MeshInstance3D:
	var box := BoxMesh.new()
	box.size = (b - a).abs()
	var node := MeshInstance3D.new()
	node.mesh = box
	node.material_override = mat
	node.position = (a + b) / 2
	return node
