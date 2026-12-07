class_name SiegeFx
# Fire, smoke and sparks. Every effect is a one-shot that frees itself; `quality` (0 low, 1 medium, 2 high) scales
# particle counts and drops the costliest parts (lights, debris, smoke) at the low end.

const FIRE := Color(1.0, 0.55, 0.18)
const SPARK := Color(1.0, 0.75, 0.35)
const SMOKE := Color(0.5, 0.47, 0.43, 0.75)
const DUST := Color(0.55, 0.5, 0.42, 0.6)

static var quality := 1


static func burst(parent: Node3D, at: Vector3, count: int, life: float, mat: Material, size: float, process: ParticleProcessMaterial) -> GPUParticles3D:
	var p := stream(process, count, life, mat, size)
	p.one_shot = true
	p.explosiveness = 0.95
	p.position = at
	parent.add_child(p)
	p.emitting = true
	p.get_tree().create_timer(life + 0.2).timeout.connect(p.queue_free)
	return p


static func process(speed: Vector2, spread: float, gravity: float, damping: float, colours: Gradient, scale: Vector2) -> ParticleProcessMaterial:
	var m := ParticleProcessMaterial.new()
	m.direction = Vector3.UP
	m.spread = spread
	m.initial_velocity_min = speed.x
	m.initial_velocity_max = speed.y
	m.gravity = Vector3(0, -gravity, 0)
	m.damping_min = damping
	m.damping_max = damping
	m.scale_min = scale.x
	m.scale_max = scale.y
	var ramp := GradientTexture1D.new()
	ramp.gradient = colours
	m.color_ramp = ramp
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	m.emission_sphere_radius = 0.2
	return m


static func fade(points: Array) -> Gradient:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array(points.map(func(p: Array) -> float: return p[0]))
	g.colors = PackedColorArray(points.map(func(p: Array) -> Color: return p[1]))
	return g


static func flash(parent: Node3D, at: Vector3, colour: Color, energy: float, reach: float, life: float) -> void:
	if quality == 0:
		return
	var l := OmniLight3D.new()
	l.light_color = colour
	l.light_energy = energy
	l.omni_range = reach
	l.shadow_enabled = false
	l.position = at
	parent.add_child(l)
	var t := l.create_tween()
	t.tween_property(l, "light_energy", 0.0, life).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_EXPO)
	t.tween_callback(l.queue_free)


# A bomb going off: flash, fireball, sparks, rolling smoke and clods of earth. `fill` (0..1) thins the fire and
# smoke of a blast close to the player, which would otherwise hide the next bomb.
static func explosion(parent: Node3D, at: Vector3, big: float, fill := 1.0) -> void:
	var q: float = [0.35, 0.6, 1.0][quality]
	flash(parent, at + Vector3(0, 0.5, 0), FIRE, 10.0 * big, 9.0 * big, 0.45)
	var core := fade([[0.0, Color(1, 1, 0.9, 1)], [1.0, Color(1, 0.7, 0.3, 0)]])
	burst(parent, at + Vector3(0, 0.3, 0), 1, 0.18, SiegeLook.puff(Color(1, 0.9, 0.7), true), 4.0 * big, process(Vector2.ZERO, 0.0, 0.0, 0.0, core, Vector2.ONE))
	var fire := fade([[0.0, Color(1, 0.95, 0.8, 1)], [0.2, Color(1.0, 0.55, 0.15, 0.95)], [0.6, Color(0.7, 0.2, 0.04, 0.6)], [1.0, Color(0.2, 0.05, 0.02, 0)]])
	var f := process(Vector2(2.0, 6.0) * big, 180.0, -1.5, 4.0, fire, Vector2(0.6, 1.4))
	f.scale_curve = grow()
	burst(parent, at + Vector3(0, 0.2, 0), int(26 * q), 0.9, SiegeLook.puff(FIRE, true), 2.0 * big * lerpf(0.5, 1.0, fill), f)
	var sparks := fade([[0.0, Color(1, 0.9, 0.6, 1)], [1.0, Color(1, 0.4, 0.1, 0)]])
	burst(parent, at, int(40 * q), 0.9, SiegeLook.puff(SPARK, true), 0.09, process(Vector2(6.0, 14.0) * big, 70.0, 9.8, 0.5, sparks, Vector2(0.5, 1.2)))
	if quality == 0:
		return
	var smoke := fade([[0.0, Color(0.35, 0.32, 0.28, 0.0)], [0.12, Color(0.45, 0.42, 0.38, 0.75)], [1.0, Color(0.75, 0.73, 0.7, 0.0)]])
	var s := process(Vector2(0.8, 3.0) * big, 60.0, -1.0, 1.2, smoke, Vector2(1.0, 2.2))
	s.scale_curve = grow()
	burst(parent, at + Vector3(0, 0.4, 0), int(18 * q * fill), lerpf(1.5, 4.5, fill), SiegeLook.puff(SMOKE, false), 2.6 * big * fill, s)
	var earth := fade([[0.0, Color(0.25, 0.2, 0.14, 1)], [0.8, Color(0.25, 0.2, 0.14, 1)], [1.0, Color(0.25, 0.2, 0.14, 0)]])
	burst(parent, at, int(20 * q), 1.3, SiegeLook.puff(Color(0.3, 0.24, 0.17), false), 0.16, process(Vector2(4.0, 9.0) * big, 40.0, 9.8, 0.2, earth, Vector2(0.4, 1.0)))


static func grow() -> CurveTexture:
	var c := Curve.new()
	c.add_point(Vector2(0, 0.35))
	c.add_point(Vector2(1, 1.0))
	var t := CurveTexture.new()
	t.curve = c
	return t


# The bat meets a bomb: a white-hot flash and a fan of sparks thrown along `dir`.
static func smack(parent: Node3D, at: Vector3, dir: Vector3) -> void:
	flash(parent, at, SPARK, 6.0, 4.0, 0.25)
	var core := fade([[0.0, Color(1, 1, 0.9, 1)], [1.0, Color(1, 0.6, 0.2, 0)]])
	burst(parent, at, 1, 0.18, SiegeLook.puff(Color(1, 0.9, 0.7), true), 0.7, process(Vector2.ZERO, 0.0, 0.0, 0.0, core, Vector2.ONE))
	var sparks := fade([[0.0, Color(1, 0.95, 0.7, 1)], [1.0, Color(1, 0.45, 0.1, 0)]])
	var m := process(Vector2(3.0, 8.0), 35.0, 6.0, 1.0, sparks, Vector2(0.5, 1.0))
	m.direction = dir.normalized() if not dir.is_zero_approx() else Vector3.UP
	m.emission_sphere_radius = 0.03
	burst(parent, at, [10, 22, 34][quality], 0.5, SiegeLook.puff(SPARK, true), 0.05, m)


# Stone dust and chips where a parapet segment gave way.
static func crumble(parent: Node3D, at: Vector3) -> void:
	var dust := fade([[0.0, Color(0.6, 0.55, 0.48, 0.0)], [0.1, Color(0.6, 0.55, 0.48, 0.7)], [1.0, Color(0.6, 0.55, 0.48, 0.0)]])
	var s := process(Vector2(0.5, 1.5), 80.0, 0.3, 1.5, dust, Vector2(0.8, 1.6))
	s.scale_curve = grow()
	burst(parent, at + Vector3(0, 0.6, 0), [6, 12, 18][quality], 2.5, SiegeLook.puff(DUST, false), 1.0, s)


# Flames and a column of smoke that keep going until freed, for a burning wreck.
static func blaze() -> Node3D:
	var n := Node3D.new()
	var flames := fade([[0.0, Color(1, 0.8, 0.4, 0.0)], [0.2, Color(1, 0.55, 0.15, 0.9)], [1.0, Color(0.5, 0.1, 0.02, 0)]])
	var f := process(Vector2(0.5, 1.5), 20.0, -1.0, 0.5, flames, Vector2(0.5, 1.0))
	f.emission_sphere_radius = 0.6
	n.add_child(stream(f, [8, 16, 24][quality], 0.8, SiegeLook.puff(FIRE, true), 0.8))
	if quality > 0:
		var smoke := fade([[0.0, Color(0.2, 0.18, 0.16, 0.0)], [0.15, Color(0.25, 0.23, 0.2, 0.7)], [1.0, Color(0.55, 0.53, 0.5, 0)]])
		var s := process(Vector2(1.0, 2.0), 15.0, -0.4, 0.2, smoke, Vector2(0.8, 1.6))
		s.scale_curve = grow()
		s.emission_sphere_radius = 0.4
		var column := stream(s, [0, 10, 16][quality], 4.0, SiegeLook.puff(SMOKE, false), 1.8)
		column.position.y = 0.8
		n.add_child(column)
	return n


static func stream(m: ParticleProcessMaterial, count: int, life: float, mat: Material, size: float) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = maxi(1, count)
	p.lifetime = life
	p.process_material = m
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * size
	quad.material = mat
	p.draw_pass_1 = quad
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3.ONE * -10.0, Vector3.ONE * 20.0)
	return p


# A bomb going off on the moat throws up a column of white water.
static func splash(parent: Node3D, at: Vector3) -> void:
	var spray := fade([[0.0, Color(0.9, 0.93, 0.95, 0.9)], [0.6, Color(0.85, 0.9, 0.92, 0.6)], [1.0, Color(0.8, 0.85, 0.9, 0)]])
	var m := process(Vector2(5.0, 10.0), 12.0, 9.8, 0.3, spray, Vector2(0.6, 1.4))
	m.emission_sphere_radius = 0.4
	burst(parent, at, [10, 20, 30][quality], 1.6, SiegeLook.puff(Color(0.9, 0.93, 0.95), false), 0.9, m)
