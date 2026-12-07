class_name SlashFx
extends Node3D

# Short-lived effects of a cut: the two halves, a spray of sparks, a flash. All pooled or shared, nothing
# casts shadows, and the additive parts stay small on screen.

const HALF_S := 0.55
const FLASH_S := 0.16
const SPARKS := 22
const SPARK_S := 0.45
const POOL := 6
const SPLIT_MPS := 1.3
const SPIN := 5.0
const POP_S := 0.7

var full := true
var halves: Array[Dictionary] = []
var flashes: Array[Dictionary] = []
var pops: Array[Dictionary] = []
var pool: Array[GPUParticles3D] = []
var next_spark := 0
var quads := {}
var half_mats := {}
var flash_mesh := QuadMesh.new()


func _ready() -> void:
	flash_mesh.size = Vector2.ONE


static func dot_texture() -> GradientTexture2D:
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	g.add_point(0.25, Color(1, 1, 1, 0.6))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(0.5, 0.0)
	t.width = 64
	t.height = 64
	return t


static func additive(billboard: BaseMaterial3D.BillboardMode) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	m.vertex_color_use_as_albedo = true
	m.billboard_mode = billboard
	m.albedo_texture = dot_texture()
	m.disable_fog = true
	return m


# One-shot bursts from a small pool; a burst steals the oldest system when all are busy.
func spark_system() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	var pm := ParticleProcessMaterial.new()
	pm.gravity = Vector3(0.0, -5.0, 0.0)
	pm.damping_min = 2.5
	pm.damping_max = 4.0
	pm.spread = 40.0
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.12
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 1))
	fade.set_color(1, Color(1, 1, 1, 0))
	var ramp := GradientTexture1D.new()
	ramp.gradient = fade
	pm.color_ramp = ramp
	var shrink := Curve.new()
	shrink.add_point(Vector2(0, 1))
	shrink.add_point(Vector2(1, 0.2))
	var sc := CurveTexture.new()
	sc.curve = shrink
	pm.scale_curve = sc
	p.process_material = pm
	p.amount = SPARKS
	p.lifetime = SPARK_S
	p.one_shot = true
	p.explosiveness = 1.0
	p.emitting = false
	p.local_coords = false
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-4, -4, -4), Vector3(8, 8, 8))
	add_child(p)
	return p


func spark_quad(color: Color) -> QuadMesh:
	if not quads.has(color):
		var quad := QuadMesh.new()
		quad.size = Vector2.ONE * 0.05
		var m := additive(BaseMaterial3D.BILLBOARD_PARTICLES)
		m.albedo_color = Color(color.lightened(0.35) * 3.0, 1.0)
		quad.material = m
		quads[color] = quad
	return quads[color]


func half_material(block_mat: ShaderMaterial) -> ShaderMaterial:
	if not half_mats.has(block_mat):
		var m := SlashStage.shader("block_half")
		m.set_shader_parameter("tint", block_mat.get_shader_parameter("tint"))
		m.set_shader_parameter("half_size", block_mat.get_shader_parameter("half_size"))
		half_mats[block_mat] = m
	return half_mats[block_mat]


# The cut plane holds the blade and its sweep; the halves part along its normal and keep the track's motion.
func split(block: MeshInstance3D, block_mat: ShaderMaterial, color: Color, motion: Dictionary, clean: bool, track_mps: float) -> void:
	var at := block.global_position
	var vel: Vector3 = motion.get("vel", Vector3.ZERO)
	var along: Vector3 = (motion.get("tip1", at) - motion.get("ring1", at + Vector3.BACK)).normalized()
	var normal := along.cross(vel).normalized()
	if not normal.is_normalized():
		normal = Vector3.RIGHT
	var swing := vel.normalized() if vel.length() > 0.1 else Vector3.DOWN
	var mat := half_material(block_mat)
	for side in [-1.0, 1.0]:
		var h := MeshInstance3D.new()
		h.mesh = block.mesh
		h.material_override = mat
		h.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		h.set_instance_shader_parameter("arrow", block.get_instance_shader_parameter("arrow"))
		h.set_instance_shader_parameter("clip", Vector4(normal.x, normal.y, normal.z, side))
		h.set_instance_shader_parameter("glow", 1.0 if clean else 0.25)
		add_child(h)
		h.global_transform = block.global_transform
		var drift: Vector3 = normal * side * (SPLIT_MPS if clean else 0.4) + Vector3(0.0, 0.0, track_mps * 0.6) + swing * (1.2 if clean else 0.2)
		halves.append({"node": h, "age": 0.0, "vel": drift, "spin": normal.cross(swing).normalized() * side * SPIN, "glow": 1.0 if clean else 0.25})
	block.queue_free()
	if not clean or not full:
		return
	burst(at, color, swing, vel.length())
	flash(at, color)


func burst(at: Vector3, color: Color, swing: Vector3, speed: float) -> void:
	if pool.is_empty():
		for i in POOL:
			pool.append(spark_system())
	var p: GPUParticles3D = pool[next_spark]
	next_spark = (next_spark + 1) % POOL
	var pm: ParticleProcessMaterial = p.process_material
	pm.direction = swing
	pm.initial_velocity_min = 1.0
	pm.initial_velocity_max = 1.5 + speed * 0.4
	p.draw_pass_1 = spark_quad(color)
	p.global_position = at
	p.restart()


func flash(at: Vector3, color: Color) -> void:
	var f := MeshInstance3D.new()
	f.mesh = flash_mesh
	var m := additive(BaseMaterial3D.BILLBOARD_ENABLED)
	m.vertex_color_use_as_albedo = false
	f.material_override = m
	f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(f)
	f.global_position = at
	flashes.append({"node": f, "mat": m, "age": 0.0, "color": color.lightened(0.5)})


# The verdict at the block, rising and fading: a cut's score, or why the block was lost.
func pop(at: Vector3, text: String, color: Color) -> void:
	var l := Label3D.new()
	l.text = text
	l.font_size = 64
	l.pixel_size = 0.0011
	l.outline_size = 14
	l.outline_modulate = Color(0.06, 0.02, 0.1)
	l.modulate = color
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	add_child(l)
	l.global_position = at
	pops.append({"node": l, "age": 0.0})


func _process(delta: float) -> void:
	for h in halves:
		h.age += delta
		var n: MeshInstance3D = h.node
		n.global_position += h.vel * delta
		h.vel += Vector3(0.0, -6.0, 0.0) * delta
		if h.spin.length() > 0.0:
			n.global_basis = Basis(h.spin.normalized(), h.spin.length() * delta) * n.global_basis
		var k: float = h.age / HALF_S
		n.set_instance_shader_parameter("glow", h.glow * (1.0 - k * 0.6))
		n.scale = Vector3.ONE * (1.0 - smoothstep(0.6, 1.0, k)) + Vector3.ONE * 0.001
	for f in flashes:
		f.age += delta
		var k: float = f.age / FLASH_S
		f.node.scale = Vector3.ONE * lerpf(0.35, 1.3, sqrt(k))
		f.mat.albedo_color = Color(f.color * 4.0 * (1.0 - k) * (1.0 - k), 1.0)
	for p in pops:
		p.age += delta
		p.node.position.y += delta * 0.5
		p.node.modulate.a = 1.0 - smoothstep(POP_S * 0.5, POP_S, p.age)
		p.node.outline_modulate.a = p.node.modulate.a
	expire(halves, HALF_S)
	expire(flashes, FLASH_S)
	expire(pops, POP_S)


func expire(list: Array[Dictionary], life: float) -> void:
	for e in list.filter(func(e: Dictionary) -> bool: return e.age >= life):
		e.node.queue_free()
		list.erase(e)


func clear() -> void:
	for e in halves + flashes + pops:
		e.node.queue_free()
	halves.clear()
	flashes.clear()
	pops.clear()
