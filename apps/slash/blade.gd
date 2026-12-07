extends Node3D

# Child of a hand. The blade runs from the wand's aim pose (the ring) along its -Z.
const JUMP_M := 0.5
const PERSIST_S := 0.3
const GLIDE_S := 0.1
const EURO_BETA := 10.0
const PULSE_S := 0.08
const CORE_R := 0.007
const SHEATH_R := 0.026
const HILT_M := 0.16
const TrailScript := preload("res://slash/trail.gd")

var length := 0.9
var haptics := true
# The app's rig: haptics go through rig.pulse, which the puppet and headset-free runs respect.
var rig: Node3D
var filter := Filters.Settled.new()
var swing := Swing.new()
# Headless drive: {"ring": Vector3, "tip": Vector3} replaces the tracked pose while set.
var forced := {}
# Visuals, along +Z of `look` from the ring: a white-hot core in a soft sheath of the hand's colour, a dark hilt.
var look := Node3D.new()
var core := MeshInstance3D.new()
var sheath := MeshInstance3D.new()
var trail := TrailScript.new()


func _init() -> void:
	add_child(look)
	add_child(trail)
	filter.euro.beta = EURO_BETA


func _ready() -> void:
	top_level = true


func colored(color: Color) -> void:
	core.mesh = tube(CORE_R, 0.6)
	core.material_override = glow(color.lerp(Color.WHITE, 0.75), 5.0, 0.3)
	sheath.mesh = tube(SHEATH_R, 0.9)
	sheath.material_override = glow(color, 2.4, 1.0)
	var hilt := MeshInstance3D.new()
	hilt.mesh = tube(0.019, 1.0)
	hilt.mesh.height = HILT_M
	hilt.position.z = -HILT_M / 2.0
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.05, 0.045, 0.06)
	steel.metallic = 0.8
	steel.roughness = 0.3
	steel.emission_enabled = true
	steel.emission = color * 0.15
	hilt.material_override = steel
	for m in [core, sheath, hilt]:
		m.rotation.x = PI / 2.0
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		look.add_child(m)
	trail.color = color


# Unit-length cylinder along +Y (+Z once turned), scaled to the blade each frame.
static func tube(r: float, tip_scale: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = r * tip_scale
	c.bottom_radius = r
	c.height = 1.0
	c.radial_segments = 10
	c.rings = 1
	c.cap_top = false
	c.cap_bottom = false
	return c


static func glow(color: Color, energy: float, soft: float) -> ShaderMaterial:
	var m := SlashStage.shader("glow")
	m.set_shader_parameter("col", color)
	m.set_shader_parameter("energy", energy)
	m.set_shader_parameter("soft", soft)
	return m


func hand() -> XRController3D:
	return get_parent() as XRController3D


func sample(delta: float) -> void:
	if not forced.is_empty():
		swing.push(forced.ring, forced.tip, delta)
		return
	if hand() == null or not hand().get_has_tracking_data():
		swing.clear()
		filter.started = false
		return
	var ring: Vector3 = filter.update(hand().global_position, delta, JUMP_M, PERSIST_S, GLIDE_S)
	swing.push(ring, ring + hand().global_basis * Vector3(0.0, 0.0, -length), delta)


func pulse(strength := 1.0) -> void:
	if haptics and rig != null and hand() != null and hand().get_has_tracking_data():
		rig.pulse(hand(), strength, PULSE_S)


func _process(_delta: float) -> void:
	visible = swing.live()
	if not visible:
		trail.clear()
		return
	var along := swing.tip1 - swing.ring1
	var up := Vector3.UP if absf(along.normalized().y) < 0.99 else Vector3.BACK
	global_transform = Transform3D(Basis.looking_at(-along, up), swing.ring1)
	for m in [core, sheath]:
		m.scale = Vector3(1.0, along.length(), 1.0)
		m.position.z = along.length() / 2.0
	trail.push(swing.ring1, swing.tip1, swing.vel.length())
