class_name RifleFx
# One-shot effects that free themselves: clay bursts, dust, splashes, steel sparks, muzzle smoke. `quality` (0 low,
# 1 medium, 2 high) scales particle counts.

const DUST := Color(0.62, 0.55, 0.42)
const SPRAY := Color(0.85, 0.9, 0.95)
const SPARK := Color(1.0, 0.85, 0.5)
const SMOKE := Color(0.8, 0.8, 0.78)

static var quality := 1


static func scale() -> float:
	return [0.4, 0.7, 1.0][quality]


static func burst(parent: Node3D, at: Vector3, count: int, life: float, mat: Material, mesh: Mesh, process: ParticleProcessMaterial) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.process_material = process
	p.amount = maxi(count, 1)
	p.lifetime = life
	p.one_shot = true
	p.explosiveness = 0.95
	p.draw_pass_1 = mesh
	p.material_override = mat
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-15, -15, -15), Vector3(30, 30, 30))
	p.position = at
	parent.add_child(p)
	p.emitting = true
	p.finished.connect(p.queue_free)
	return p


static func quad(size: float) -> QuadMesh:
	var q := QuadMesh.new()
	q.size = Vector2.ONE * size
	return q


static func process(dir: Vector3, speed: Vector2, spread: float, gravity: float, damping: float, colours: Array, size: Vector2) -> ParticleProcessMaterial:
	var m := ParticleProcessMaterial.new()
	m.direction = dir
	m.spread = spread
	m.initial_velocity_min = speed.x
	m.initial_velocity_max = speed.y
	m.gravity = Vector3(0, -gravity, 0)
	m.damping_min = damping
	m.damping_max = damping
	m.scale_min = size.x
	m.scale_max = size.y
	var g := Gradient.new()
	g.offsets = PackedFloat32Array(colours.map(func(c: Array) -> float: return c[0]))
	g.colors = PackedColorArray(colours.map(func(c: Array) -> Color: return c[1]))
	var ramp := GradientTexture1D.new()
	ramp.gradient = g
	m.color_ramp = ramp
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	m.emission_sphere_radius = 0.05
	return m


# A clay breaking: orange chips carried on along its path, a puff of its black-and-orange dust.
static func clay_burst(parent: Node3D, at: Vector3, vel: Vector3) -> void:
	var q := scale()
	var chips := process(vel.normalized() if vel.length() > 0.1 else Vector3.UP, Vector2(4.0, 10.0), 70.0, 9.8, 0.6,
			[[0.0, Color(1, 1, 1, 1)], [0.8, Color(1, 1, 1, 1)], [1.0, Color(1, 1, 1, 0)]], Vector2(0.5, 1.4))
	chips.angle_min = 0.0
	chips.angle_max = 360.0
	chips.inherit_velocity_ratio = 0.0
	var chip_mat := RifleLook.plain(RifleLook.CLAY, 0.6)
	chip_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	chip_mat.vertex_color_use_as_albedo = false
	var shard := PrismMesh.new()
	shard.size = Vector3(0.06, 0.05, 0.012)
	burst(parent, at, int(26 * q), 1.4, chip_mat, shard, chips)
	var cloud := process(Vector3.UP, Vector2(0.5, 2.5), 180.0, 0.0, 2.0,
			[[0.0, Color(1.0, 0.55, 0.25, 0.0)], [0.1, Color(1.0, 0.6, 0.3, 0.85)], [1.0, Color(0.6, 0.5, 0.45, 0.0)]], Vector2(0.6, 1.4))
	burst(parent, at, int(14 * q), 1.2, RifleLook.puff(Color.WHITE, false), quad(0.7), cloud)


static func dust(parent: Node3D, at: Vector3, big := 1.0) -> void:
	var q := scale()
	var p := process(Vector3.UP, Vector2(1.0, 3.5) * big, 30.0, 4.0, 2.5,
			[[0.0, Color(DUST, 0.0)], [0.08, Color(DUST, 0.9)], [1.0, Color(DUST, 0.0)]], Vector2(0.5, 1.2))
	burst(parent, at, int(12 * q), 1.3, RifleLook.puff(Color.WHITE, false), quad(0.45 * big), p)


static func splash(parent: Node3D, at: Vector3) -> void:
	var q := scale()
	var p := process(Vector3.UP, Vector2(2.5, 5.5), 18.0, 9.8, 0.5,
			[[0.0, Color(SPRAY, 0.95)], [1.0, Color(SPRAY, 0.0)]], Vector2(0.4, 1.0))
	burst(parent, at, int(24 * q), 0.9, RifleLook.puff(Color.WHITE, false), quad(0.14), p)
	var ring := RifleLook.cylinder(0.05, 0.05, 0.01, RifleLook.puff(Color(SPRAY, 0.6), false), at + Vector3(0, 0.03, 0))
	ring.material_override = ring_mat()
	parent.add_child(ring)
	var t := ring.create_tween().set_parallel()
	t.tween_property(ring, "scale", Vector3(14, 1, 14), 0.9).set_ease(Tween.EASE_OUT)
	t.tween_property(ring, "transparency", 1.0, 0.9)
	t.chain().tween_callback(ring.queue_free)


static func ring_mat() -> StandardMaterial3D:
	var m := RifleLook.plain(SPRAY, 0.2)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(SPRAY, 0.5)
	return m


# Lead on steel: a bright splash of sparks and grey spatter off the face.
static func ping(parent: Node3D, at: Vector3, normal: Vector3) -> void:
	var q := scale()
	var p := process(normal, Vector2(2.0, 6.0), 75.0, 9.8, 1.0,
			[[0.0, Color(1, 0.95, 0.8, 1)], [1.0, Color(1, 0.5, 0.2, 0)]], Vector2(0.4, 1.0))
	burst(parent, at, int(16 * q), 0.4, RifleLook.puff(SPARK, true), quad(0.06), p)


static func smoke(parent: Node3D, at: Vector3, dir: Vector3) -> void:
	if quality == 0:
		return
	var p := process(dir, Vector2(0.3, 0.9), 25.0, -0.15, 3.0,
			[[0.0, Color(SMOKE, 0.0)], [0.1, Color(SMOKE, 0.35)], [1.0, Color(SMOKE, 0.0)]], Vector2(0.6, 1.5))
	burst(parent, at, 6, 1.2, RifleLook.puff(Color.WHITE, false), quad(0.12), p)
