class_name SoarCalibView
extends Node3D

# What the set-up shows, in the room in front of the rider: the step's instruction, a ring that fills while the pose
# is held, a ghost figure demonstrating the pose as a mirror image (its arm on the rider's left is "left"), a bar per
# arm filling toward the step's target (green when there), whether the hands are still, and a skip button.

const AHEAD := 1.9
const LIFT := 0.2
const TEXT_ABOVE := 0.55
const RING_R := 0.09
const RING_W := 0.018
const RING_SEGMENTS := 48
const GHOST := Color(0.6, 0.85, 1.0, 0.45)
const FLAP_HZ := 0.6
const BAR_H := 0.4
const BAR_W := 0.05
const BAR_OUT := 0.75
const BAR_DOWN := 0.35

var text := Label3D.new()
var ring := MeshInstance3D.new()
var ring_mesh := ImmediateMesh.new()
var figure := Node3D.new()
var arms := {}
var wands := {}
var bars := {}
var status := Label3D.new()
var button := Label3D.new()
var clock := 0.0
var body := {}


func _init() -> void:
	text.font_size = 40
	text.pixel_size = 0.002
	text.outline_size = 12
	text.outline_modulate = Color.BLACK
	text.modulate = Color(1.0, 0.97, 0.85)
	add_child(text)
	HowToCard.back(text)
	ring.mesh = ring_mesh
	ring.material_override = glow(Color(0.5, 1.0, 0.6))
	add_child(ring)
	add_child(figure)
	for l: Label3D in [status, button]:
		l.font_size = 32
		l.pixel_size = 0.002
		l.outline_size = 8
		l.no_depth_test = true
		l.render_priority = 41
		add_child(l)
		HowToCard.back(l)
	button.text = "[ TRIGGER: skip this step, use the default ]\n[ GRIP: redo the step before ]"
	button.modulate = Color(1.0, 0.75, 0.4)
	for side in ["left", "right"]:
		var back := piece(BoxMesh.new(), Vector3(BAR_W, BAR_H, 0.01), Vector3.ZERO, glow(Color(1.0, 1.0, 1.0, 0.2)))
		var fill := piece(BoxMesh.new(), Vector3(BAR_W, BAR_H, 0.012), Vector3.ZERO, glow(Color(1.0, 0.8, 0.3, 0.9)))
		add_child(back)
		add_child(fill)
		bars[side] = [back, fill]
	var mat := glow(GHOST)
	figure.add_child(piece(CapsuleMesh.new(), Vector3(0.3, 0.6, 0.18), Vector3(0.0, -0.45, 0.0), mat))
	figure.add_child(piece(SphereMesh.new(), Vector3(0.2, 0.24, 0.2), Vector3.ZERO, mat))
	for side in ["left", "right"]:
		arms[side] = piece(CylinderMesh.new(), Vector3(0.07, 1.0, 0.07), Vector3.ZERO, mat)
		wands[side] = piece(BoxMesh.new(), Vector3(0.04, 0.04, 0.2), Vector3.ZERO, glow(Color(1.0, 0.8, 0.4, 0.7)))
		figure.add_child(arms[side])
		figure.add_child(wands[side])


static func glow(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = c
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA if c.a < 1.0 else BaseMaterial3D.TRANSPARENCY_DISABLED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.no_depth_test = true
	m.render_priority = 40
	return m


static func piece(m: PrimitiveMesh, size: Vector3, at: Vector3, mat: Material) -> MeshInstance3D:
	m.material = mat
	var n := MeshInstance3D.new()
	n.mesh = m
	# Godot's primitives: a sphere and a box 1 m across, cylinders and capsules 2 m long.
	n.transform = Transform3D(Basis.from_scale(size * (Vector3(1.0, 0.5, 1.0) if m is CylinderMesh or m is CapsuleMesh else Vector3.ONE)), at)
	return n


# head: the rider's head in the room; yaw: which way the rider faces.
func show_step(c: SoarCalibration, head: Vector3, yaw: float, dt: float) -> void:
	clock += dt
	var step := c.current()
	var rider := Basis(Vector3.UP, yaw)
	# The figure's head a little above the eye line, so the text above and the readouts below stay in a glance.
	var at := head + rider * Vector3(0.0, LIFT, -AHEAD)
	# The figure is built as if it were the rider, then mirrored front to back so it faces them.
	figure.transform = Transform3D(rider * Basis.from_scale(Vector3(1.0, 1.0, -1.0)), at)
	text.transform = Transform3D(rider, at + Vector3(0.0, TEXT_ABOVE, 0.0))
	ring.transform = Transform3D(rider, at + Vector3(0.0, TEXT_ABOVE - 0.22, 0.0))
	status.transform = Transform3D(rider, at + Vector3(0.0, -0.82, 0.0))
	button.transform = Transform3D(rider, at + Vector3(0.0, -0.99, 0.0))
	text.text = "Set-up %d / %d\n%s" % [c.step + 1, SoarCalibration.STEPS.size(), step.get("text", "")]
	draw_ring(c.progress())
	var shown := []
	for side in ["left", "right"]:
		var m := clampf(c.meter[side], 0.0, 1.0)
		var base := at + rider * Vector3((-1.0 if side == "left" else 1.0) * BAR_OUT, -BAR_DOWN, 0.0)
		bars[side][0].transform = Transform3D(rider * Basis.from_scale(Vector3(BAR_W, BAR_H, 0.01)), base)
		bars[side][1].transform = Transform3D(rider * Basis.from_scale(Vector3(BAR_W * 1.2, BAR_H * maxf(m, 0.01), 0.012)),
				base + Vector3(0.0, BAR_H * (m - 1.0) * 0.5, 0.0))
		(bars[side][1].mesh.material as StandardMaterial3D).albedo_color = Color(0.4, 1.0, 0.5) if m >= 1.0 else Color(1.0, 0.8, 0.3)
		shown.append("%s arm %s" % [side, "OK" if m >= 1.0 else "%d%%" % int(100 * m)])
	var flapping: bool = step.get("id", "") == "flap"
	status.text = "   ".join(shown) + ("" if flapping else "\n" + ("holding still" if c.still else "keep your hands still"))
	var ghost: Dictionary = step.get("ghost", {})
	for side in ["left", "right"]:
		var g: Array = ghost.get(side, [0.9, 0.0, 0.7 * sin(TAU * FLAP_HZ * clock), 0.0])
		pose_arm(side, g)


# g: [share of reach, sweep, dihedral, wand pitch], as SoarWingMap measures them (mirrored to each side).
func pose_arm(side: String, g: Array) -> void:
	var s := 1.0 if side == "right" else -1.0
	var reach := SoarWingMap.reach_of(body) if body.size() > 0 else 0.72
	var dir := Vector3(s * cos(g[2]) * cos(g[1]), sin(g[2]), cos(g[2]) * sin(g[1]))
	var shoulder := Vector3(s * 0.2, -0.25, SoarWingMap.BACK)
	var hand: Vector3 = shoulder + dir * reach * g[0]
	var mid: Vector3 = (shoulder + hand) * 0.5
	var length := shoulder.distance_to(hand)
	var up := dir
	var side_axis := up.cross(Vector3.FORWARD).normalized() if absf(up.dot(Vector3.FORWARD)) < 0.99 else Vector3.RIGHT
	var b := Basis(side_axis, up, side_axis.cross(up)).orthonormalized()
	arms[side].transform = Transform3D(b * Basis.from_scale(Vector3(0.07, length * 0.5, 0.07)), mid)
	var chord := (Vector3.FORWARD - dir * Vector3.FORWARD.dot(dir)).normalized()
	chord = chord.rotated(dir, g[3] * s)
	var wand_up := dir.cross(chord).normalized() * s
	wands[side].transform = Transform3D(Basis(wand_up.cross(-chord), wand_up, -chord).orthonormalized() * Basis.from_scale(Vector3(0.04, 0.04, 0.2)), hand + chord * 0.05)


func draw_ring(progress: float) -> void:
	ring_mesh.clear_surfaces()
	if progress <= 0.0:
		return
	ring_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var n := maxi(2, int(RING_SEGMENTS * progress))
	for i in n + 1:
		var a := PI * 0.5 - TAU * progress * i / n
		var d := Vector3(cos(a), sin(a), 0.0)
		ring_mesh.surface_add_vertex(d * (RING_R - RING_W))
		ring_mesh.surface_add_vertex(d * RING_R)
	ring_mesh.surface_end()
