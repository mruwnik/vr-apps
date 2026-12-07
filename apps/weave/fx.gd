class_name WeaveFx
extends Node3D
# Short-lived effects on shared meshes, none casting shadows: the player's tracers (a bright slug and a streak, timed
# to arrive with the hit), shards, spark bursts, rings, score pops, and the damage vignette on the head.
# `quality` (0 low, 1 medium, 2 high) scales counts.

const STREAK_S := 0.1
const SHARD_S := 0.9
const SPARKS := 24
const SPARK_POOL := 8
const POP_S := 0.8
const GRAVITY := 9.8
const HURT_S := 0.6
const VIGNETTE_M := 0.12

var quality := 1
var tracers: Array[Dictionary] = []
var shards: Array[Dictionary] = []
var rings: Array[Dictionary] = []
var pops: Array[Dictionary] = []
var spark_pool: Array[GPUParticles3D] = []
var next_spark := 0
var shard_mesh := WeaveLook.gem(1.0, 4, 2)
var slug_mesh := WeaveLook.prism(6, 1.0, 1.0, 1.0)
var ring_mesh := TorusMesh.new()
var vignette := MeshInstance3D.new()
var vignette_mat := ShaderMaterial.new()
var hurt_left := 0.0
var hurt_side := 0.0


func _ready() -> void:
	ring_mesh.inner_radius = 0.9
	ring_mesh.outer_radius = 1.0
	ring_mesh.rings = 32
	ring_mesh.ring_segments = 3
	for i in SPARK_POOL:
		spark_pool.append(spark_system())
	var quad := QuadMesh.new()
	quad.size = Vector2(0.4, 0.3)
	vignette.mesh = quad
	vignette_mat.shader = preload("res://weave/vignette.gdshader")
	vignette.material_override = vignette_mat
	vignette.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	vignette.position = Vector3(0, 0, -VIGNETTE_M)
	vignette.visible = false


func attach_head(camera: Node3D) -> void:
	camera.add_child(vignette)


func instance(mesh: Mesh, material: Material) -> MeshInstance3D:
	var n := WeaveLook.part(mesh, material)
	add_child(n)
	return n


func spark_system() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	var pm := ParticleProcessMaterial.new()
	pm.gravity = Vector3(0, -5.0, 0)
	pm.spread = 55.0
	pm.initial_velocity_min = 2.0
	pm.initial_velocity_max = 7.0
	pm.damping_min = 2.0
	pm.damping_max = 4.0
	var shrink := Curve.new()
	shrink.add_point(Vector2(0, 1))
	shrink.add_point(Vector2(1, 0))
	var sc := CurveTexture.new()
	sc.curve = shrink
	pm.scale_curve = sc
	p.process_material = pm
	p.amount = SPARKS
	p.lifetime = 0.45
	p.one_shot = true
	p.explosiveness = 1.0
	p.emitting = false
	var quad := WeaveLook.prism(4, 0.0, 0.022, 0.05)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.vertex_color_use_as_albedo = true
	m.albedo_color = Color(2.0, 2.0, 2.0)
	quad.material = m
	p.draw_pass_1 = quad
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3.ONE * -4.0, Vector3.ONE * 8.0)
	add_child(p)
	return p


func sparks(at: Vector3, dir: Vector3, colour: Color, count_scale := 1.0) -> void:
	if quality == 0:
		return
	var p := spark_pool[next_spark]
	next_spark = (next_spark + 1) % SPARK_POOL
	var pm: ParticleProcessMaterial = p.process_material
	pm.direction = dir.normalized() if not dir.is_zero_approx() else Vector3.UP
	pm.color = colour
	p.amount_ratio = clampf(count_scale * (0.5 if quality == 1 else 1.0), 0.05, 1.0)
	p.position = at
	p.restart()


# The player's bullet: a slug from `from` reaching `to` at song time `arrive`, a streak fading behind it.
func tracer(from: Vector3, to: Vector3, now: float, arrive: float, colour: Color) -> void:
	tracers.append({"from": from, "to": to, "start": now, "arrive": maxf(arrive, now + 0.001),
			"slug": instance(slug_mesh, WeaveLook.unshaded(colour.lightened(0.5), false, 2.0)),
			"streak": instance(slug_mesh, WeaveLook.unshaded(Color(colour, 0.7), true, 1.5))})


func shatter(at: Vector3, colours: Array, count: int, size: float, push: Vector3, spread: float) -> void:
	var n: int = count * (quality + 1) / 3 + 2
	for i in n:
		var c: Color = colours[i % colours.size()]
		var s := instance(shard_mesh, WeaveLook.mat(c, c, 0.8 if c in [WeaveLook.EMBER, WeaveLook.LILAC] else 0.0))
		var r := size * randf_range(0.5, 1.0)
		var dir := Vector3(randf_range(-1, 1), randf_range(-0.3, 1), randf_range(-1, 1)).normalized()
		s.position = at + dir * size
		s.scale = Vector3.ONE * r
		shards.append({"node": s, "vel": dir * spread * randf_range(0.6, 1.3) + push, "spin": Vector3(randf(), randf(), randf()) * 12.0,
				"r": r, "age": 0.0})


func shed(plates: Array[MeshInstance3D], from: Vector3) -> void:
	for p in plates:
		var s := instance(p.mesh, p.material_override)
		s.transform = p.global_transform
		p.visible = false
		shards.append({"node": s, "vel": (s.position - from).normalized() * randf_range(3.0, 5.0) + Vector3(0, 2.0, 0),
				"spin": Vector3(randf(), randf(), randf()) * 8.0, "r": 0.0, "age": 0.0})


func ring(at: Vector3, colour: Color, to_r: float, life: float, facing: Basis) -> void:
	var m := WeaveLook.unshaded(colour, true, 1.5).duplicate()
	rings.append({"node": instance(ring_mesh, m), "to": to_r, "life": life, "age": 0.0, "basis": facing, "colour": m.albedo_color, "at": at})


func burst(at: Vector3, colour: Color, size: float) -> void:
	var m := WeaveLook.unshaded(colour, true, 2.0).duplicate()
	rings.append({"node": instance(shard_mesh, m), "to": size, "life": 0.18, "age": 0.0, "basis": Basis.IDENTITY, "colour": m.albedo_color,
			"at": at, "ball": true})


func pop(at: Vector3, text: String, colour: Color, size := 1.0) -> void:
	var l := Label3D.new()
	l.text = text
	l.font_size = roundi(96 * size)
	l.pixel_size = 0.004 * clampf(at.length() / 4.0, 1.0, 4.0)
	l.outline_size = 18
	l.outline_modulate = Color(0.02, 0.03, 0.08)
	l.modulate = colour
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.position = at
	add_child(l)
	pops.append({"node": l, "age": 0.0})


# side: -1 hit from the left .. 1 from the right.
func hurt(side: float) -> void:
	hurt_left = HURT_S
	hurt_side = clampf(side, -1.0, 1.0)


func step(now: float, delta: float) -> void:
	step_tracers(now)
	for s in shards:
		s.age += delta
		var n: MeshInstance3D = s.node
		s.vel.y -= GRAVITY * delta
		n.position += s.vel * delta
		if n.position.y < 0.03 and s.vel.y < 0.0:
			n.position.y = 0.03
			s.vel = Vector3(s.vel.x * 0.5, -s.vel.y * 0.35, s.vel.z * 0.5)
		n.rotation += s.spin * delta
		var k := 1.0 - smoothstep(SHARD_S * 0.6, SHARD_S, s.age)
		n.scale = Vector3.ONE * s.r * k if s.r > 0.0 else n.scale * (1.0 - delta * 1.5 * float(s.age > SHARD_S * 0.5))
	shards = shards.filter(func(s: Dictionary) -> bool: return keep(s, SHARD_S))
	for r in rings:
		r.age += delta
		var f: float = r.age / r.life
		var n: MeshInstance3D = r.node
		var size: float = lerpf(0.2, r.to, 1.0 - pow(1.0 - f, 3.0))
		n.transform = Transform3D(r.basis.scaled(Vector3(size, size if r.has("ball") else size * 0.15, size)), r.at)
		n.material_override.albedo_color = Color(r.colour, 0.9 * (1.0 - f))
	rings = rings.filter(func(r: Dictionary) -> bool: return keep(r, r.life))
	for p in pops:
		p.age += delta
		var l: Label3D = p.node
		l.position.y += delta * 0.6
		l.modulate.a = 1.0 - smoothstep(POP_S * 0.5, POP_S, p.age)
		l.outline_modulate.a = l.modulate.a
	pops = pops.filter(func(p: Dictionary) -> bool: return keep(p, POP_S))
	hurt_left -= delta
	vignette.visible = hurt_left > 0.0
	vignette_mat.set_shader_parameter("amount", pow(clampf(hurt_left / HURT_S, 0.0, 1.0), 0.7))
	vignette_mat.set_shader_parameter("from", hurt_side)


func keep(item: Dictionary, life: float) -> bool:
	if item.age < life:
		return true
	item.node.queue_free()
	return false


func drop_tracers() -> void:
	for b in tracers:
		b.slug.queue_free()
		b.streak.queue_free()
	tracers.clear()


func step_tracers(now: float) -> void:
	for b in tracers:
		var f := clampf((now - b.start) / (b.arrive - b.start), 0.0, 1.0)
		var dir: Vector3 = (b.to - b.from).normalized()
		var head: Vector3 = b.from.lerp(b.to, f)
		var length: float = minf(WeaveSim.SHOT_SPEED * STREAK_S, head.distance_to(b.from))
		var fade := clampf((now - b.arrive) / STREAK_S, 0.0, 1.0)
		place(b.slug, head - dir * 0.3, head, 0.02 * (1.0 - fade))
		place(b.streak, head - dir * length * (1.0 - fade), head, 0.008 * (1.0 - fade))
	tracers = tracers.filter(func(b: Dictionary) -> bool:
		if now < b.arrive + STREAK_S:
			return true
		b.slug.queue_free()
		b.streak.queue_free()
		return false)


# Stretch a unit prism (axis Y) from a to b with radius r.
static func place(n: MeshInstance3D, a: Vector3, b: Vector3, r: float) -> void:
	var d := b - a
	if d.length() < 0.001 or r <= 0.0:
		n.visible = false
		return
	n.visible = true
	var y := d.normalized()
	var x := y.cross(Vector3.UP if absf(y.y) < 0.99 else Vector3.RIGHT).normalized()
	n.transform = Transform3D(Basis(x * r, y * d.length(), x.cross(y) * r), (a + b) / 2.0)
