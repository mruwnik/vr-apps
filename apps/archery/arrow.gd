extends Node3D

# One arrow in flight. Stepped with ArcheryPhysics, not Godot physics; the tip is the state's position.
signal landed(result: Dictionary)

const SINK := 0.09 # less than the butt's 0.1 m so the tip does not poke out of the back
const GIVE_UP_Z := -120.0
const MIN_VISIBLE_SHAFT_M := 0.012
const FLETCH := Color(0.9, 0.15, 0.1)

var spec: Dictionary
var state: Dictionary
var wind: ArcheryPhysics.Wind
var lane: Node3D
var axis := Vector3.FORWARD
var flying := true
var trail := PackedVector3Array()


# Tip at the origin, shaft trailing along +Z. The shaft is drawn thicker than life so it reads from the line.
static func make_visual(arrow: Dictionary) -> Node3D:
	var root := Node3D.new()
	var length: float = arrow.length_m
	var radius := maxf(arrow.diameter_m, MIN_VISIBLE_SHAFT_M) / 2.0
	var shaft := CylinderMesh.new()
	shaft.top_radius = radius
	shaft.bottom_radius = radius
	shaft.height = length
	shaft.material = flat(Color(0.75, 0.6, 0.4))
	add_part(root, shaft, Vector3(0, 0, length / 2.0), Basis(Vector3.RIGHT, PI / 2.0))
	var tip := CylinderMesh.new()
	tip.top_radius = 0.0
	tip.bottom_radius = radius * 1.3
	tip.height = 0.05
	tip.material = flat(Color(0.6, 0.6, 0.65))
	add_part(root, tip, Vector3(0, 0, 0.025), Basis(Vector3.RIGHT, -PI / 2.0))
	for i in 3:
		var vane := BoxMesh.new()
		vane.size = Vector3(0.002, 0.035, 0.12)
		vane.material = flat(FLETCH)
		var around := Basis(Vector3.BACK, TAU * i / 3.0)
		add_part(root, vane, around * Vector3(0, 0.018, 0) + Vector3(0, 0, length - 0.1), around)
	return root


# A vertical shot has no defined 'up' for looking_at.
static func facing(dir: Vector3) -> Basis:
	return Basis.looking_at(dir, Vector3.RIGHT if absf(dir.y) > 0.999 else Vector3.UP)


static func flat(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	return m


static func add_part(root: Node3D, mesh: Mesh, pos: Vector3, basis: Basis) -> void:
	var n := MeshInstance3D.new()
	n.mesh = mesh
	n.transform = Transform3D(basis, pos)
	root.add_child(n)


func launch(arrow: Dictionary, pos: Vector3, vel: Vector3, wind_: ArcheryPhysics.Wind, lane_: Node3D) -> void:
	spec = arrow
	wind = wind_
	lane = lane_
	axis = vel.normalized()
	state = ArcheryPhysics.initial_state(pos, vel)
	add_child(make_visual(arrow))
	trail.append(pos)
	pose()


func _physics_process(delta: float) -> void:
	if not flying:
		return
	var until: float = state.t + delta
	while flying and until - state.t > 1e-9:
		var prev := state
		state = ArcheryPhysics.step(state, minf(ArcheryPhysics.DT, until - state.t), spec, wind.value())
		var hit: Dictionary = lane.segment_hit(prev.pos, state.pos)
		if not hit.is_empty():
			land(hit, prev)
		elif state.pos.z < GIVE_UP_Z or state.t > ArcheryPhysics.MAX_FLIGHT_S:
			finish({"hit": "none", "pos": state.pos, "flight_s": state.t})
	if not flying:
		return
	axis = ArcheryPhysics.relax_axis(axis, state.vel, wind.value(), delta, spec.align_tau)
	trail.append(state.pos)
	pose()


func land(hit: Dictionary, prev: Dictionary) -> void:
	var dir: Vector3 = state.vel.normalized()
	axis = dir
	transform = Transform3D(facing(dir), hit.pos + dir * SINK)
	if hit.kind == "butt":
		reparent(hit.node)
	finish({"hit": hit.kind, "pos": hit.pos, "offset": hit.get("offset"), "distance": hit.get("distance"),
			"flight_s": lerpf(prev.t, state.t, hit.frac)})


func finish(result: Dictionary) -> void:
	flying = false
	trail.append(result.pos)
	landed.emit(result)


func pose() -> void:
	transform = Transform3D(facing(axis), state.pos)
