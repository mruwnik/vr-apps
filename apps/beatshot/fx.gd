class_name BeatshotFx
extends Node3D
# Short-lived effects, all pooled or on shared meshes and materials, none casting shadows: bullets (a bright slug
# with a fading streak behind it, flying at the world's BULLET_SPEED), shards that tumble and bounce on the sand,
# spark bursts, expanding rings, score pops and the hurt flash. `quality` (0 low, 1 medium, 2 high) scales counts.

const STREAK_S := 0.12
const SHARD_S := 0.9
const SPARKS := 24
const SPARK_POOL := 8
const POP_S := 0.8
const GRAVITY := 9.8

var quality := 1
var bullets: Array[Dictionary] = []
var shards: Array[Dictionary] = []
var rings: Array[Dictionary] = []
var pops: Array[Dictionary] = []
var spark_pool: Array[GPUParticles3D] = []
var next_spark := 0
var shard_mesh := BeatshotLook.gem(1.0, 4, 2)
var slug_mesh := BeatshotLook.prism(6, 1.0, 1.0, 1.0)
var ring_mesh := TorusMesh.new()
var colour_mats := {}
var hurt_shell := MeshInstance3D.new()
var hurt_mat := BeatshotLook.unshaded(Color(BeatshotLook.MAGENTA, 0.0), true)
var hurt_left := 0.0


func _ready() -> void:
	ring_mesh.inner_radius = 0.9
	ring_mesh.outer_radius = 1.0
	ring_mesh.rings = 32
	ring_mesh.ring_segments = 3
	for i in SPARK_POOL:
		spark_pool.append(spark_system())
	var shell := SphereMesh.new()
	shell.radius = 0.25
	shell.height = 0.5
	shell.flip_faces = true
	hurt_shell.mesh = shell
	hurt_shell.material_override = hurt_mat
	hurt_shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	hurt_shell.visible = false


# Parent the hurt flash to the head so it fills the view.
func attach_head(camera: Node3D) -> void:
	camera.add_child(hurt_shell)


# Hue-keeping see-through colour; additive light washes out to white against the sunlit sand.
func solid(colour: Color) -> StandardMaterial3D:
	if not colour_mats.has([colour]):
		colour_mats[[colour]] = BeatshotLook.unshaded(colour)
	return colour_mats[[colour]]


func glow(colour: Color) -> StandardMaterial3D:
	if not colour_mats.has(colour):
		colour_mats[colour] = BeatshotLook.unshaded(colour, true)
	return colour_mats[colour]


func instance(mesh: Mesh, material: Material) -> MeshInstance3D:
	var n := BeatshotLook.part(mesh, material)
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(n)
	return n


func spark_system() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	var pm := ParticleProcessMaterial.new()
	pm.gravity = Vector3(0, -6.0, 0)
	pm.spread = 50.0
	pm.initial_velocity_min = 2.0
	pm.initial_velocity_max = 7.0
	pm.damping_min = 2.0
	pm.damping_max = 4.0
	pm.scale_min = 0.6
	pm.scale_max = 1.4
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
	var quad := BeatshotLook.prism(4, 0.0, 0.025, 0.05)
	var m := BeatshotLook.unshaded(Color.WHITE, true)
	m.vertex_color_use_as_albedo = true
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


# A slug flies from `from` to `to` arriving at song time `arrive`, trailing a streak that fades behind it.
func bullet(from: Vector3, to: Vector3, now: float, arrive: float, colour: Color, ground: bool) -> void:
	var slug := instance(slug_mesh, solid(colour.lightened(0.6)))
	var streak := instance(slug_mesh, solid(Color(colour, 0.6)))
	bullets.append({"from": from, "to": to, "start": now, "arrive": maxf(arrive, now + 0.001), "slug": slug, "streak": streak,
			"colour": colour, "ground": ground, "landed": false})


func shatter(at: Vector3, colours: Array, count: int, size: float, push: Vector3, spread: float) -> void:
	var n: int = count * (quality + 1) / 3 + 2
	for i in n:
		var c: Color = colours[i % colours.size()]
		var s := instance(shard_mesh, BeatshotLook.mat(c, c, 0.4 if c == BeatshotLook.MAGENTA else 0.0))
		var r := size * randf_range(0.5, 1.0)
		var dir := Vector3(randf_range(-1, 1), randf_range(-0.3, 1), randf_range(-1, 1)).normalized()
		s.position = at + dir * size
		shards.append({"node": s, "vel": dir * spread * randf_range(0.6, 1.3) + push, "spin": Vector3(randf(), randf(), randf()) * 12.0,
				"r": r, "age": 0.0})
		s.scale = Vector3.ONE * r


# A heavy's armour plates fly off, from where they were drawn.
func shed(plates: Array[MeshInstance3D], from: Vector3) -> void:
	for p in plates:
		var s := instance(p.mesh, p.material_override)
		s.transform = p.global_transform
		var out := (s.position - from).normalized()
		shards.append({"node": s, "vel": out * randf_range(3.0, 5.0) + Vector3(0, 2.0, 0), "spin": Vector3(randf(), randf(), randf()) * 8.0,
				"r": 0.0, "age": 0.0})


func ring(at: Vector3, colour: Color, to_r: float, life: float, facing: Basis) -> void:
	var n := instance(ring_mesh, solid(colour).duplicate())
	n.position = at
	rings.append({"node": n, "to": to_r, "life": life, "age": 0.0, "basis": facing, "colour": colour})


func pop(at: Vector3, text: String, colour: Color, size := 1.0) -> void:
	var l := Label3D.new()
	l.text = text
	l.font_size = roundi(96 * size)
	l.pixel_size = 0.004 * clampf(at.length() / 4.0, 1.0, 4.0)
	l.outline_size = 18
	l.outline_modulate = Color(0.12, 0.08, 0.22)
	l.modulate = colour
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.fixed_size = false
	l.position = at
	add_child(l)
	pops.append({"node": l, "age": 0.0})


# A faceted ball of light that swells and fades: the beat-sharp moment of a kill.
func burst(at: Vector3, colour: Color, size: float) -> void:
	var n := instance(shard_mesh, solid(colour).duplicate())
	n.position = at
	rings.append({"node": n, "to": size, "life": 0.18, "age": 0.0, "basis": Basis.IDENTITY, "colour": colour, "ball": true})


func hurt() -> void:
	hurt_left = 0.35


func step(now: float, delta: float) -> void:
	step_bullets(now)
	for s in shards:
		s.age += delta
		var n: MeshInstance3D = s.node
		s.vel.y -= GRAVITY * delta
		n.position += s.vel * delta
		if n.position.y < 0.05 and s.vel.y < 0.0:
			n.position.y = 0.05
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
		n.basis = r.basis.scaled(Vector3(size, size if r.has("ball") else size * 0.15, size))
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
	hurt_shell.visible = hurt_left > 0.0
	hurt_mat.albedo_color.a = 0.45 * clampf(hurt_left / 0.35, 0.0, 1.0)


func keep(item: Dictionary, life: float) -> bool:
	if item.age < life:
		return true
	item.node.queue_free()
	return false


func drop_bullets() -> void:
	for b in bullets:
		b.slug.queue_free()
		b.streak.queue_free()
	bullets.clear()


func step_bullets(now: float) -> void:
	for b in bullets:
		var f := clampf((now - b.start) / (b.arrive - b.start), 0.0, 1.0)
		var dir: Vector3 = (b.to - b.from).normalized()
		var head: Vector3 = b.from.lerp(b.to, f)
		var length: float = minf(BeatshotSim.BULLET_SPEED * STREAK_S, head.distance_to(b.from))
		var fade := clampf((now - b.arrive) / STREAK_S, 0.0, 1.0)
		var tail := head - dir * length * (1.0 - fade)
		place(b.slug, head - dir * 0.25, head, 0.03 * (1.0 - fade))
		place(b.streak, tail, head, 0.012 * (1.0 - fade))
		if f >= 1.0 and not b.landed:
			b.landed = true
			if b.ground:
				sparks(b.to, Vector3.UP, BeatshotLook.SAND, 0.5)
				ring(b.to + Vector3(0, 0.03, 0), BeatshotLook.SAND.lightened(0.3), 0.5, 0.3, Basis.IDENTITY)
	bullets = bullets.filter(func(b: Dictionary) -> bool:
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
