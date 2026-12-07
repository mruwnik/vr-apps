class_name Mangonel
extends Node3D
# A torsion catapult on wheels, built to the world's catapult box and facing +Z. Its arm swings about the rope
# skein so the cup passes SiegeWorld.LAUNCH_OFFSET at release; between shots a windlass at the back winds it down
# and a ball appears in the cup.

const PIVOT := Vector3(0.0, 0.75, -0.3)
# The ball rides this far out from the arm's axis, in the cup at its tip.
const CUP_DEPTH := 0.02 + SiegeSim.BOMB_R + 0.01
const REST_DEG := -97.0
const SWING_S := 0.14
const SETTLE_S := 0.45
const WIND_MAX_S := 2.0
const BOUNCE_DEG := 14.0
const WINDLASS := Vector3(0.0, 0.62, -1.05)

# Arm length and release angle that put the ball on the world's launch point.
static var arm_m := sqrt((SiegeWorld.LAUNCH_OFFSET - PIVOT).length_squared() - CUP_DEPTH * CUP_DEPTH)
static var release_deg := rad_to_deg(atan2(SiegeWorld.LAUNCH_OFFSET.z - PIVOT.z, SiegeWorld.LAUNCH_OFFSET.y - PIVOT.y) - atan2(CUP_DEPTH, arm_m))

var arm := Node3D.new()
var ball := MeshInstance3D.new()
var winch_rope := MeshInstance3D.new()
var wreck := 0.0
var fire: Node3D
var skins := {}


func _init() -> void:
	var t := SiegeLook.timber()
	var dark := SiegeLook.dark_timber()
	for x in [-0.62, 0.62]:
		SiegeLook.beam(self, Vector3(x, 0.32, -1.25), Vector3(x, 0.32, 1.05), 0.16, 0.18, t)
		for z in [-0.48, -0.12]:
			SiegeLook.beam(self, Vector3(x, 0.24, z), Vector3(x, 1.0, z), 0.13, 0.13, t)
		SiegeLook.beam(self, Vector3(x, 1.0, -0.56), Vector3(x, 1.0, -0.04), 0.15, 0.15, dark)
		# The stop's uprights lean back over the skein, braced to the front of the frame.
		SiegeLook.beam(self, Vector3(x, 0.32, 0.45), Vector3(x * 0.92, 1.72, 0.06), 0.12, 0.12, t)
		SiegeLook.beam(self, Vector3(x, 0.32, 1.0), Vector3(x * 0.95, 1.25, 0.25), 0.09, 0.09, dark)
		SiegeLook.beam(self, Vector3(x, 0.6, -1.15), Vector3(x, 0.6, -0.95), 0.12, 0.3, dark)
		for z in [-0.85, 0.75]:
			wheel(Vector3(x * 1.2, 0.3, z))
	for z in [-1.18, -0.3, 0.45, 0.98]:
		SiegeLook.beam(self, Vector3(-0.7, 0.36, z), Vector3(0.7, 0.36, z), 0.14, 0.14, t)
	SiegeLook.beam(self, Vector3(-0.62, 1.7, 0.06), Vector3(0.62, 1.7, 0.06), 0.16, 0.16, t)
	var pad := SiegeLook.beam(self, Vector3(-0.3, 1.66, 0.0), Vector3(0.3, 1.66, 0.0), 0.2, 0.12, SiegeLook.leather())
	pad.mesh.size.x = 0.2
	skein()
	windlass()
	build_arm()
	winch_rope.mesh = rope_mesh()
	winch_rope.material_override = SiegeLook.rope()
	add_child(winch_rope)


func wheel(at: Vector3) -> void:
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.3
	mesh.bottom_radius = 0.3
	mesh.height = 0.09
	mesh.radial_segments = 14
	var n := MeshInstance3D.new()
	n.mesh = mesh
	n.material_override = SiegeLook.dark_timber()
	n.transform = Transform3D(Basis(Vector3.BACK, PI / 2.0), at)
	add_child(n)
	var hub := MeshInstance3D.new()
	var h := CylinderMesh.new()
	h.top_radius = 0.07
	h.bottom_radius = 0.07
	h.height = 0.14
	hub.mesh = h
	hub.material_override = SiegeLook.iron()
	n.add_child(hub)


# The twisted rope bundle the arm springs from, between the side frames.
func skein() -> void:
	var profile := PackedVector2Array()
	for i in 9:
		var y := -0.62 + 1.24 * i / 8.0
		profile.append(Vector2(0.15 - 0.03 * absf(y) / 0.62, y))
	var n := MeshInstance3D.new()
	n.mesh = SiegeLook.lathe(profile, 14)
	n.material_override = SiegeLook.rope()
	n.transform = Transform3D(Basis(Vector3.BACK, PI / 2.0), PIVOT)
	add_child(n)
	for x in [-0.66, 0.66]:
		var ring := MeshInstance3D.new()
		var torus := TorusMesh.new()
		torus.inner_radius = 0.13
		torus.outer_radius = 0.19
		ring.mesh = torus
		ring.material_override = SiegeLook.iron()
		ring.transform = Transform3D(Basis(Vector3.BACK, PI / 2.0), PIVOT + Vector3(x, 0, 0))
		add_child(ring)


func windlass() -> void:
	var drum := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.09
	mesh.bottom_radius = 0.09
	mesh.height = 1.2
	drum.mesh = mesh
	drum.material_override = SiegeLook.dark_timber()
	drum.transform = Transform3D(Basis(Vector3.BACK, PI / 2.0), WINDLASS)
	add_child(drum)
	for x in [-0.72, 0.72]:
		for a in [0.0, PI / 2.0]:
			var arm_end := Vector3(0, 0.32 * cos(a), 0.32 * sin(a))
			SiegeLook.beam(self, WINDLASS + Vector3(x, 0, 0) - arm_end, WINDLASS + Vector3(x, 0, 0) + arm_end, 0.04, 0.04, SiegeLook.timber())


func build_arm() -> void:
	arm.position = PIVOT
	add_child(arm)
	SiegeLook.beam(arm, Vector3(0, -0.12, 0), Vector3(0, arm_m - 0.05, 0), 0.13, 0.15, SiegeLook.timber())
	for y in [0.35, 0.9]:
		SiegeLook.block(arm, Vector3(0.15, 0.05, 0.17), Vector3(0, y, 0), SiegeLook.iron())
	var cup := MeshInstance3D.new()
	var profile := PackedVector2Array()
	for i in 7:
		var a := PI / 2.0 * i / 6.0
		profile.append(Vector2(0.14 * sin(a) + 0.01, 0.14 * (1.0 - cos(a))))
	cup.mesh = SiegeLook.lathe(profile, 14)
	cup.material_override = SiegeLook.dark_timber()
	cup.position = Vector3(0, arm_m, 0.02)
	cup.rotation.x = PI / 2.0
	arm.add_child(cup)
	var mesh := SphereMesh.new()
	mesh.radius = SiegeSim.BOMB_R
	mesh.height = SiegeSim.BOMB_R * 2.0
	ball.mesh = mesh
	ball.material_override = SiegeLook.iron()
	ball.position = Vector3(0, arm_m, CUP_DEPTH)
	arm.add_child(ball)


func rope_mesh() -> CylinderMesh:
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.015
	mesh.bottom_radius = 0.015
	mesh.height = 1.0
	mesh.radial_segments = 5
	mesh.rings = 1
	return mesh


# `to_lob`: seconds until the next shot (INF when none is due), `since_lob`: since the last, `wind_s`: how long the
# crew takes to wind it down again.
func animate(to_lob: float, since_lob: float, wind_s: float) -> void:
	if wreck > 0.0:
		return
	var deg := REST_DEG
	var loaded := true
	if to_lob < SWING_S:
		var u := 1.0 - to_lob / SWING_S
		deg = lerpf(REST_DEG, release_deg, u * u)
	elif since_lob < SETTLE_S:
		deg = release_deg - BOUNCE_DEG * exp(-since_lob * 7.0) * absf(sin(since_lob * 22.0))
		loaded = false
	else:
		var u := clampf((since_lob - SETTLE_S) / maxf(wind_s, 0.05), 0.0, 1.0)
		deg = lerpf(release_deg, REST_DEG, smoothstep(0.0, 1.0, u))
		loaded = u >= 1.0
	arm.rotation_degrees.x = deg
	ball.visible = loaded
	var tip := arm.transform * Vector3(0, arm_m * 0.92, 0)
	var winding := deg < release_deg - 20.0
	winch_rope.visible = winding
	if winding:
		var from := WINDLASS + Vector3(0, 0.09, 0)
		winch_rope.transform = Transform3D(stretch(tip - from), (from + tip) / 2.0)


# Takes a unit-long mesh along Y to span `d`.
static func stretch(d: Vector3) -> Basis:
	var up := d.normalized()
	var side := up.cross(Vector3.RIGHT if absf(up.x) < 0.9 else Vector3.FORWARD).normalized()
	return Basis(side, d, side.cross(up))


# Knocked over, charred and burning until the world brings it back.
func wrecked(on: bool) -> void:
	wreck = 1.0 if on else 0.0
	rotation = Vector3(deg_to_rad(-6.0) if on else 0.0, rotation.y, deg_to_rad(22.0) if on else 0.0)
	position.y = -0.25 if on else 0.0
	arm.rotation_degrees.x = -150.0 if on else REST_DEG
	ball.visible = false
	winch_rope.visible = false
	for m: MeshInstance3D in find_children("*", "MeshInstance3D", true, false):
		if on:
			skins[m] = m.material_override
			m.material_override = SiegeLook.charred()
		elif skins.has(m):
			m.material_override = skins[m]
	if fire:
		fire.queue_free()
		fire = null
	if on:
		fire = SiegeFx.blaze()
		fire.position = Vector3(0, 0.8, 0)
		add_child(fire)
