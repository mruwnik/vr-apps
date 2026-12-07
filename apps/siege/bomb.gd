class_name SiegeBomb
extends Node3D
# A cast-iron ball with a burning fuse that shortens as its time runs out. Batted back it trails fire and smoke.
# Incoming it wears a glow of constant apparent size and a faint spark trail, so it can be followed against a dark sky
# from the catapult on.

const FUSE_M := 0.07
const TUMBLE := 2.5
const GLOW_SIZE := 0.05

var body := MeshInstance3D.new()
var fuse := MeshInstance3D.new()
var flame := MeshInstance3D.new()
var light: OmniLight3D
var sparks: GPUParticles3D
var trail: GPUParticles3D
var glow := MeshInstance3D.new()
var wake: GPUParticles3D
var flicker := 0.0


func _init() -> void:
	var mesh := SphereMesh.new()
	mesh.radius = SiegeSim.BOMB_R
	mesh.height = 2.0 * SiegeSim.BOMB_R
	mesh.radial_segments = 20
	mesh.rings = 10
	body.mesh = mesh
	body.material_override = SiegeLook.iron()
	add_child(body)
	var neck := MeshInstance3D.new()
	var n := CylinderMesh.new()
	n.top_radius = 0.022
	n.bottom_radius = 0.026
	n.height = 0.03
	neck.mesh = n
	neck.material_override = SiegeLook.iron()
	neck.position.y = SiegeSim.BOMB_R
	body.add_child(neck)
	var cord := CylinderMesh.new()
	cord.top_radius = 0.005
	cord.bottom_radius = 0.006
	cord.height = 1.0
	cord.radial_segments = 6
	cord.rings = 1
	fuse.mesh = cord
	fuse.material_override = SiegeLook.rope()
	body.add_child(fuse)
	var q := QuadMesh.new()
	q.size = Vector2.ONE * 0.09
	flame.mesh = q
	flame.material_override = SiegeLook.puff(Color(1.0, 0.7, 0.3), true, BaseMaterial3D.BILLBOARD_ENABLED)
	flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.add_child(flame)
	var g := QuadMesh.new()
	g.size = Vector2.ONE * GLOW_SIZE
	glow.mesh = g
	var gm := SiegeLook.puff(Color(1.0, 0.8, 0.45), true, BaseMaterial3D.BILLBOARD_ENABLED)
	gm.fixed_size = true
	gm.no_depth_test = true
	glow.material_override = gm
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(glow)
	var w := SiegeFx.process(Vector2(0.0, 0.1), 180.0, 0.0, 0.0, SiegeFx.fade([[0.0, Color(1, 0.85, 0.55, 0.7)], [1.0, Color(1, 0.5, 0.2, 0)]]), Vector2(0.6, 1.0))
	wake = stream(w, [10, 16, 24][SiegeFx.quality], 0.5, SiegeLook.puff(SiegeFx.SPARK, true), 0.12)
	add_child(wake)
	if SiegeFx.quality > 0:
		light = OmniLight3D.new()
		light.light_color = SiegeFx.FIRE
		light.omni_range = 1.5
		light.light_energy = 1.2
		add_child(light)
		var m := SiegeFx.process(Vector2(0.4, 1.2), 60.0, 3.0, 0.5, SiegeFx.fade([[0.0, Color(1, 0.9, 0.6, 1)], [1.0, Color(1, 0.4, 0.1, 0)]]), Vector2(0.5, 1.0))
		m.emission_sphere_radius = 0.01
		sparks = stream(m, [6, 12, 18][SiegeFx.quality], 0.35, SiegeLook.puff(SiegeFx.SPARK, true), 0.025)
		body.add_child(sparks)
	burn(1.0)


func stream(m: ParticleProcessMaterial, count: int, life: float, mat: Material, size: float) -> GPUParticles3D:
	var p := SiegeFx.stream(m, count, life, mat, size)
	p.local_coords = false
	return p


# `left`: share of the fuse still to burn.
func burn(left: float) -> void:
	var len := maxf(FUSE_M * left, 0.004)
	var base := Vector3(0, SiegeSim.BOMB_R + 0.012, 0)
	var tip := base + Vector3(0.25, 1.0, 0.0).normalized() * len
	fuse.transform = Transform3D(Mangonel.stretch(tip - base), (base + tip) / 2.0)
	flame.position = tip
	if sparks:
		sparks.position = tip


# Returned bombs no longer show a fuse: they glow and trail fire until they land.
func arm() -> void:
	if trail:
		return
	fuse.visible = false
	glow.visible = false
	wake.emitting = false
	var hot := SiegeLook.iron().duplicate() as StandardMaterial3D
	hot.emission_enabled = true
	hot.emission = Color(1.0, 0.3, 0.05)
	hot.emission_energy_multiplier = 1.5
	body.material_override = hot
	flame.position = Vector3.ZERO
	flame.scale = Vector3.ONE * 3.0
	if sparks:
		sparks.emitting = false
	var fire := SiegeFx.fade([[0.0, Color(1, 0.8, 0.4, 0.9)], [0.3, Color(1.0, 0.4, 0.1, 0.6)], [1.0, Color(0.3, 0.28, 0.26, 0)]])
	var m := SiegeFx.process(Vector2(0.1, 0.4), 180.0, -0.5, 0.5, fire, Vector2(0.5, 1.2))
	m.emission_sphere_radius = 0.05
	m.scale_curve = SiegeFx.grow()
	trail = stream(m, [12, 24, 40][SiegeFx.quality], 0.7, SiegeLook.puff(SiegeFx.FIRE, true), 0.28)
	add_child(trail)
	if light:
		light.omni_range = 2.5


func show_bomb(b: Dictionary, delta: float) -> void:
	position = b.pos
	body.rotation.x = b.age * TUMBLE
	if b.armed:
		arm()
	else:
		burn(clampf(1.0 - b.age / b.fuse, 0.0, 1.0))
	flicker += delta
	var f := 0.75 + 0.25 * sin(flicker * 37.0) * sin(flicker * 23.0)
	flame.scale = Vector3.ONE * f * (3.0 if b.armed else 1.0)
	if light:
		light.light_energy = (2.5 if b.armed else 1.2) * f
