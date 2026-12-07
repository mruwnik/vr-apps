class_name SignsFx
# Spell, impact and enemy effects. One-shots free themselves; `quality` (0 low, 1 medium, 2 high) scales particle
# counts and drops lights at the low end. Everything that glows is unshaded and additive, so it stays readable at the
# headset's low brightness.

const SHIELD_SHADER := preload("res://signs/shield.gdshader")

const TAIL_M := 1.6

static var quality := 1
static var dot: GradientTexture2D
static var ring_tex: GradientTexture2D
static var mats := {}


static func soft_dot() -> GradientTexture2D:
	if dot:
		return dot
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	g.add_point(0.25, Color(1, 1, 1, 0.8))
	dot = GradientTexture2D.new()
	dot.gradient = g
	dot.fill = GradientTexture2D.FILL_RADIAL
	dot.fill_from = Vector2(0.5, 0.5)
	dot.fill_to = Vector2(1.0, 0.5)
	return dot


static func soft_ring() -> GradientTexture2D:
	if ring_tex:
		return ring_tex
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.72, 0.86, 1.0])
	g.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 0.15), Color(1, 1, 1, 1), Color(1, 1, 1, 0)])
	ring_tex = GradientTexture2D.new()
	ring_tex.gradient = g
	ring_tex.fill = GradientTexture2D.FILL_RADIAL
	ring_tex.fill_from = Vector2(0.5, 0.5)
	ring_tex.fill_to = Vector2(1.0, 0.5)
	return ring_tex


const GLOW_SHADER := preload("res://signs/glow.gdshader")


# Additive glow, vertex colour times `colour` times `energy`: particles and halos (billboarded) and ribbons (not).
static func glow_mat(colour: Color, billboard := true, tex: Texture2D = null, energy := 2.5) -> ShaderMaterial:
	var key := "%s %s %s %s" % [colour, billboard, tex, energy]
	if mats.has(key):
		return mats[key]
	var m := ShaderMaterial.new()
	m.shader = GLOW_SHADER
	m.set_shader_parameter("colour", colour)
	m.set_shader_parameter("energy", energy)
	m.set_shader_parameter("billboard", billboard)
	var t: Texture2D = tex if tex else (soft_dot() if billboard else null)
	m.set_shader_parameter("textured", t != null)
	m.set_shader_parameter("tex", t)
	mats[key] = m
	return m


static func smoke_mat(colour: Color) -> StandardMaterial3D:
	var key := "smoke %s" % colour
	if mats.has(key):
		return mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = colour
	m.albedo_texture = soft_dot()
	m.vertex_color_use_as_albedo = true
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.billboard_keep_scale = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	m.disable_receive_shadows = true
	mats[key] = m
	return m


static func fade(points: Array) -> Gradient:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array(points.map(func(p: Array) -> float: return p[0]))
	g.colors = PackedColorArray(points.map(func(p: Array) -> Color: return p[1]))
	return g


# White-hot to `colour` to nothing.
static func hot(colour: Color) -> Gradient:
	return fade([[0.0, Color(1, 1, 1, 1)], [0.25, Color(colour, 1)], [1.0, Color(colour * 0.5, 0)]])


static func grow(from := 0.35) -> CurveTexture:
	var c := Curve.new()
	c.add_point(Vector2(0, from))
	c.add_point(Vector2(1, 1.0))
	var t := CurveTexture.new()
	t.curve = c
	return t


static func shrink() -> CurveTexture:
	var c := Curve.new()
	c.add_point(Vector2(0, 1.0))
	c.add_point(Vector2(1, 0.0))
	var t := CurveTexture.new()
	t.curve = c
	return t


static func process(speed: Vector2, spread: float, gravity: float, damping: float, colours: Gradient, scale := Vector2(0.6, 1.2)) -> ParticleProcessMaterial:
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
	m.emission_sphere_radius = 0.05
	return m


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
	p.visibility_aabb = AABB(Vector3.ONE * -12.0, Vector3.ONE * 24.0)
	return p


static func burst(parent: Node3D, at: Vector3, count: int, life: float, mat: Material, size: float, m: ParticleProcessMaterial) -> GPUParticles3D:
	var p := stream(m, count, life, mat, size)
	p.one_shot = true
	p.explosiveness = 0.95
	p.position = at
	parent.add_child(p)
	p.emitting = true
	p.get_tree().create_timer(life + 0.3).timeout.connect(p.queue_free)
	return p


static func n(counts: Array) -> int:
	return counts[quality]


static func light(colour: Color, energy: float, reach: float) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.light_color = colour
	l.light_energy = energy
	l.omni_range = reach
	l.omni_attenuation = 1.5
	l.shadow_enabled = false
	return l


static func flash(parent: Node3D, at: Vector3, colour: Color, energy: float, reach: float, life: float) -> void:
	if quality == 0:
		return
	var l := light(colour, energy, reach)
	l.position = at
	parent.add_child(l)
	var t := l.create_tween()
	t.tween_property(l, "light_energy", 0.0, life).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_EXPO)
	t.tween_callback(l.queue_free)


# A flat glowing quad (ring or dot) facing `normal` that grows from `from` to `to` metres across and fades.
static func wave(parent: Node3D, at: Vector3, normal: Vector3, colour: Color, from: float, to: float, life: float, ring := true) -> void:
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	var mi := MeshInstance3D.new()
	mi.mesh = q
	mi.material_override = glow_mat(colour, false, soft_ring() if ring else soft_dot()).duplicate()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	var up := Vector3.UP if absf(normal.normalized().y) < 0.95 else Vector3.FORWARD
	mi.global_transform = Transform3D(Basis.looking_at(-normal, up).scaled(Vector3.ONE * from), at)
	var t := mi.create_tween().set_parallel()
	t.tween_property(mi, "scale", Vector3.ONE * to, life).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	var mat: ShaderMaterial = mi.material_override
	t.tween_method(func(a: float) -> void: mat.set_shader_parameter("colour", Color(colour, colour.a * a)), 1.0, 0.0, life).set_ease(Tween.EASE_IN)
	t.chain().tween_callback(mi.queue_free)


# A glowing dot that faces the camera, fading out over `life`.
static func glint(parent: Node3D, at: Vector3, colour: Color, size: float, life: float) -> void:
	var c := fade([[0.0, Color(1, 1, 1, 1)], [1.0, Color(colour, 0)]])
	burst(parent, at, 1, life, glow_mat(colour), size, process(Vector2.ZERO, 0.0, 0.0, 0.0, c, Vector2.ONE))


# A camera-facing glow `size` across.
static func halo(colour: Color, size: float) -> MeshInstance3D:
	var q := QuadMesh.new()
	q.size = Vector2.ONE * size
	var mi := MeshInstance3D.new()
	mi.mesh = q
	mi.material_override = glow_mat(colour)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


# --- ribbons ---

# A strip through `pts` turned to face `eye`, `width` wide, alpha along it from `alphas` (one per point, or empty).
# `angular` makes `width` per metre from the eye beyond the first, so far lines stay as thick to the eye as near ones.
static func ribbon(mesh: ImmediateMesh, pts: PackedVector3Array, eye: Vector3, width: float, colour: Color, alphas := PackedFloat32Array(), angular := false) -> void:
	if pts.size() < 2:
		return
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in pts.size():
		var tangent := pts[mini(i + 1, pts.size() - 1)] - pts[maxi(i - 1, 0)]
		var side := tangent.cross(eye - pts[i])
		var w := width * maxf(1.0, eye.distance_to(pts[i])) if angular else width
		side = side.normalized() * w * 0.5 if side.length_squared() > 1e-12 else Vector3.ZERO
		var c := Color(colour, colour.a * (alphas[i] if i < alphas.size() else 1.0))
		mesh.surface_set_color(c)
		mesh.surface_add_vertex(pts[i] - side)
		mesh.surface_set_color(c)
		mesh.surface_add_vertex(pts[i] + side)
	mesh.surface_end()


# Lightning between two points: midpoint displacement, `jag` of each segment's length sideways per level.
static func jagged(from: Vector3, to: Vector3, rng: RandomNumberGenerator, levels := 5, jag := 0.18) -> PackedVector3Array:
	var pts := PackedVector3Array([from, to])
	for level in levels:
		var out := PackedVector3Array([pts[0]])
		for i in range(1, pts.size()):
			var a := pts[i - 1]
			var b := pts[i]
			var d := b - a
			var perp := d.cross(Vector3(rng.randfn(), rng.randfn(), rng.randfn())).normalized()
			out.append((a + b) * 0.5 + perp * d.length() * jag * rng.randfn())
			out.append(b)
		pts = out
	return pts


# --- spells ---

# Sparks shed by a wand tip while it draws: a stream that follows the hand, leaving its particles behind.
static func tip_sparks(colour: Color) -> GPUParticles3D:
	var m := process(Vector2(0.05, 0.4), 180.0, 0.6, 1.5, hot(colour), Vector2(0.4, 1.0))
	m.scale_curve = shrink()
	var p := stream(m, n([12, 24, 40]), 0.6, glow_mat(colour), 0.03)
	p.local_coords = false
	p.emitting = false
	return p


# The sign was recognised: a ring bursts out of the glyph and sparks fly.
static func recognised(parent: Node3D, at: Vector3, normal: Vector3, colour: Color, size: float) -> void:
	wave(parent, at, normal, Color(colour, 0.8), size * 0.5, size * 1.5, 0.3)
	wave(parent, at, normal, Color(1, 1, 1, 0.5), size * 0.2, size * 0.9, 0.2, false)
	burst(parent, at, n([16, 28, 44]), 0.6, glow_mat(colour), 0.04, process(Vector2(0.6, 2.2), 180.0, 0.5, 2.0, hot(colour)))
	flash(parent, at, colour, 1.5, 2.5, 0.4)


static func rejected(parent: Node3D, at: Vector3, colour: Color) -> void:
	var m := process(Vector2(0.1, 0.4), 180.0, 1.2, 1.0, fade([[0.0, Color(colour, 0.8)], [1.0, Color(colour * 0.3, 0)]]))
	m.emission_sphere_radius = 0.15
	burst(parent, at, n([10, 16, 24]), 0.7, glow_mat(colour), 0.05, m)


static func impact(parent: Node3D, at: Vector3, colour: Color, big: float) -> void:
	glint(parent, at, colour, 0.9 * big, 0.18)
	burst(parent, at, n([14, 24, 36]), 0.5, glow_mat(colour), 0.06, process(Vector2(2.0, 6.0) * big, 180.0, 6.0, 1.5, hot(colour)))
	flash(parent, at, colour, 4.0 * big, 5.0 * big, 0.3)


static func fireball_mats() -> Array:
	return [glow_mat(Color(1.0, 0.55, 0.15)), smoke_mat(Color(0.18, 0.15, 0.14, 0.8))]


# Firebolt detonation: white flash, a fireball the size of the blast, sparks, a ground ring at `radius` showing what
# it reached, and smoke.
static func explosion(parent: Node3D, at: Vector3, radius: float, ground_y: float) -> void:
	var fire := Color(1.0, 0.5, 0.12)
	flash(parent, at + Vector3(0, 0.3, 0), fire, 14.0, radius * 4.0 + 4.0, 0.6)
	glint(parent, at, Color(1, 0.8, 0.5), radius * 2.0, 0.2)
	var flames := fade([[0.0, Color(1, 0.95, 0.8, 1)], [0.2, Color(1.0, 0.6, 0.18, 0.95)], [0.6, Color(0.75, 0.22, 0.05, 0.6)], [1.0, Color(0.2, 0.05, 0.02, 0)]])
	var f := process(Vector2(1.0, 3.0) * radius, 180.0, -1.5, 3.0, flames, Vector2(0.6, 1.3))
	f.scale_curve = grow()
	f.emission_sphere_radius = radius * 0.3
	burst(parent, at, n([14, 24, 36]), 0.8, fireball_mats()[0], radius * 1.1, f)
	burst(parent, at, n([20, 40, 64]), 0.9, glow_mat(Color(1, 0.7, 0.3)), 0.07, process(Vector2(4.0, 10.0), 180.0, 9.8, 0.6, hot(Color(1, 0.5, 0.1)), Vector2(0.5, 1.2)))
	wave(parent, Vector3(at.x, ground_y + 0.05, at.z), Vector3.UP, fire, radius * 0.5, radius * 2.0, 0.6)
	if quality == 0:
		return
	var smoke := fade([[0.0, Color(0.3, 0.27, 0.25, 0.0)], [0.15, Color(0.3, 0.27, 0.25, 0.6)], [1.0, Color(0.4, 0.38, 0.36, 0.0)]])
	var s := process(Vector2(0.5, 1.5), 60.0, -0.8, 1.0, smoke, Vector2(0.8, 1.6))
	s.scale_curve = grow()
	s.emission_sphere_radius = radius * 0.4
	burst(parent, at + Vector3(0, 0.3, 0), n([0, 8, 14]), 2.2, fireball_mats()[1], radius * 1.4, s)


# The firebolt in flight: a white-hot core, an orange halo, a fiery trail left in the air, and its light.
static func firebolt() -> Node3D:
	var root := Node3D.new()
	var core := SphereMesh.new()
	core.radius = 0.09
	core.height = 0.18
	var mi := MeshInstance3D.new()
	mi.mesh = core
	mi.material_override = glow_mat(Color(1, 0.9, 0.7), false)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	root.add_child(halo(Color(1, 0.55, 0.15, 0.9), 0.7))
	var tail := MeshInstance3D.new()
	tail.name = "Tail"
	tail.mesh = ImmediateMesh.new()
	tail.material_override = glow_mat(Color.WHITE, false)
	tail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(tail)
	var flames := fade([[0.0, Color(1, 0.9, 0.6, 1)], [0.3, Color(1.0, 0.5, 0.12, 0.8)], [1.0, Color(0.4, 0.08, 0.02, 0)]])
	var trail := process(Vector2(0.1, 0.5), 180.0, -0.8, 1.0, flames, Vector2(0.6, 1.2))
	trail.scale_curve = shrink()
	trail.emission_sphere_radius = 0.06
	var t := stream(trail, n([30, 60, 90]), 0.5, glow_mat(Color(1, 0.55, 0.15)), 0.28)
	t.local_coords = false
	t.emitting = true
	root.add_child(t)
	if quality > 0:
		var smoke := process(Vector2(0.05, 0.2), 180.0, -0.4, 0.5, fade([[0.0, Color(0.2, 0.18, 0.17, 0)], [0.3, Color(0.25, 0.22, 0.2, 0.4)], [1.0, Color(0.3, 0.3, 0.3, 0)]]))
		smoke.scale_curve = grow()
		var s := stream(smoke, n([0, 16, 28]), 1.2, fireball_mats()[1], 0.35)
		s.local_coords = false
		s.emitting = true
		root.add_child(s)
		root.add_child(light(Color(1.0, 0.55, 0.2), 3.0, 7.0))
	return root


# The firebolt's streak: hot near the ball, fading TAIL_M back along where it came from, turned to the eye.
static func streak(bolt: Node3D, vel: Vector3, travelled: float, eye: Vector3) -> void:
	var mesh: ImmediateMesh = (bolt.get_node("Tail") as MeshInstance3D).mesh
	mesh.clear_surfaces()
	var back := -vel.normalized()
	var pts := PackedVector3Array()
	var alphas := PackedFloat32Array()
	for i in 8:
		pts.append(back * minf(TAIL_M, travelled) * i / 7.0)
		alphas.append(pow(1.0 - i / 7.0, 1.5))
	ribbon(mesh, pts, eye - bolt.position, 0.22, Color(1, 0.45, 0.12, 0.8), alphas)
	ribbon(mesh, pts, eye - bolt.position, 0.06, Color(1, 0.9, 0.6, 1), alphas)


# Lightning from the wand to where the bolt struck: a white core and a blue glow, re-struck a few times, then gone.
static func lightning(parent: Node3D, from: Vector3, to: Vector3, eye: Vector3, colour: Color, hit: bool) -> void:
	var mesh := ImmediateMesh.new()
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = glow_mat(Color.WHITE, false)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	var rng := RandomNumberGenerator.new()
	var strike := func(fade_by: float) -> void:
		mesh.clear_surfaces()
		var main := jagged(from, to, rng)
		ribbon(mesh, main, eye, 0.07, Color(colour, 0.5 * fade_by), PackedFloat32Array(), true)
		ribbon(mesh, main, eye, 0.014, Color(1, 1, 1, fade_by), PackedFloat32Array(), true)
		for b in 3:
			var at := main[rng.randi_range(main.size() / 4, main.size() - 2)]
			var off := (to - from).length() * 0.12 * Vector3(rng.randfn(), rng.randfn(), rng.randfn())
			ribbon(mesh, jagged(at, at + (to - from).normalized() * 0.8 + off, rng, 3, 0.25), eye, 0.006, Color(colour, 0.8 * fade_by), PackedFloat32Array(), true)
	strike.call(1.0)
	var t := mi.create_tween()
	for k in 5:
		t.tween_interval(0.05)
		t.tween_callback(strike.bind(1.0 - k * 0.18))
	t.tween_callback(mi.queue_free)
	flash(parent, from.lerp(to, 0.3), colour, 3.0, 6.0, 0.25)
	impact(parent, to, colour, 1.0 if hit else 0.5)


# Frost: the cone it reached flashes icy and fades, filled with a spray of crystals and mist.
static func frost(parent: Node3D, origin: Vector3, dir: Vector3, reach: float, half_angle: float, colour: Color) -> void:
	var c := CylinderMesh.new()
	c.top_radius = 1.0
	c.bottom_radius = 0.0
	c.height = 1.0
	c.cap_top = false
	c.cap_bottom = false
	var mi := MeshInstance3D.new()
	mi.mesh = c
	var mat := shield_mat(colour, 1.2)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var r := reach * tan(half_angle)
	var a := dir.normalized()
	var basis := Basis(Quaternion(Vector3.UP, a)) if a.dot(Vector3.UP) > -0.999 else Basis(Vector3.RIGHT, PI)
	mi.transform = Transform3D(basis * Basis.from_scale(Vector3(r, reach, r)), origin + a * reach / 2.0)
	parent.add_child(mi)
	var t := mi.create_tween()
	t.tween_method(func(k: float) -> void: mat.set_shader_parameter("strength", k), 1.2, 0.0, 0.6).set_ease(Tween.EASE_IN)
	t.tween_callback(mi.queue_free)
	var m := process(Vector2(reach * 1.6, reach * 2.6), rad_to_deg(half_angle) * 0.9, 0.0, 3.0, hot(colour), Vector2(0.5, 1.2))
	m.direction = dir.normalized()
	m.emission_sphere_radius = 0.05
	burst(parent, origin, n([30, 60, 90]), 0.7, glow_mat(colour), 0.1, m)
	var mist := process(Vector2(reach * 0.8, reach * 1.6), rad_to_deg(half_angle) * 0.8, 0.0, 2.0, fade([[0.0, Color(colour, 0.0)], [0.2, Color(colour, 0.35)], [1.0, Color(colour, 0)]]), Vector2(0.8, 1.6))
	mist.direction = dir.normalized()
	mist.scale_curve = grow()
	burst(parent, origin, n([6, 12, 20]), 0.9, glow_mat(colour), 0.6, mist)
	flash(parent, origin + dir * reach * 0.5, colour, 2.5, reach * 2.0, 0.5)


# Quake: a shock ring along the ground out to `radius`, dust and thrown grit.
static func quake(parent: Node3D, at: Vector3, radius: float, colour: Color) -> void:
	wave(parent, at + Vector3(0, 0.04, 0), Vector3.UP, colour, 0.5, radius * 2.0, 0.5)
	wave(parent, at + Vector3(0, 0.06, 0), Vector3.UP, Color(1, 0.9, 0.7, 0.8), 0.3, radius * 1.4, 0.3)
	var dust := fade([[0.0, Color(0.55, 0.48, 0.4, 0.0)], [0.15, Color(0.5, 0.44, 0.38, 0.55)], [1.0, Color(0.5, 0.45, 0.4, 0.0)]])
	var d := process(Vector2(3.0, 6.0), 85.0, 0.5, 4.0, dust, Vector2(0.8, 1.6))
	d.direction = Vector3.UP
	d.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	d.emission_ring_axis = Vector3.UP
	d.emission_ring_radius = 1.0
	d.emission_ring_inner_radius = 0.6
	d.emission_ring_height = 0.05
	d.scale_curve = grow()
	burst(parent, at, n([10, 20, 32]), 1.2, smoke_mat(Color(0.55, 0.5, 0.45, 0.7)), 0.8, d)
	var grit := process(Vector2(3.0, 6.0), 50.0, 9.8, 0.3, fade([[0.0, Color(0.4, 0.33, 0.26, 1)], [1.0, Color(0.4, 0.33, 0.26, 0)]]), Vector2(0.5, 1.2))
	grit.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	grit.emission_ring_axis = Vector3.UP
	grit.emission_ring_radius = 1.5
	grit.emission_ring_inner_radius = 0.5
	grit.emission_ring_height = 0.05
	burst(parent, at, n([16, 30, 48]), 1.0, smoke_mat(Color(0.4, 0.33, 0.26)), 0.08, grit)
	flash(parent, at + Vector3(0, 0.5, 0), colour, 3.0, radius * 2.0, 0.5)


# Fire laid along the ground from a to b: flames for as long as the node lives.
static func flame_strip(a: Vector3, b: Vector3, half_width: float) -> Node3D:
	var root := Node3D.new()
	var length := a.distance_to(b)
	root.transform = Transform3D(Basis.looking_at(b - a), a)
	var flames := fade([[0.0, Color(1, 0.85, 0.5, 0.0)], [0.15, Color(1, 0.6, 0.18, 0.9)], [0.6, Color(0.9, 0.3, 0.06, 0.6)], [1.0, Color(0.3, 0.06, 0.02, 0)]])
	var m := process(Vector2(1.0, 2.4), 15.0, -1.5, 0.8, flames, Vector2(0.6, 1.3))
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	m.emission_box_extents = Vector3(half_width * 0.8, 0.05, length / 2.0)
	m.scale_curve = grow(0.5)
	var p := stream(m, n([50, 100, 150]), 0.8, glow_mat(Color(1, 0.55, 0.15)), 0.8)
	p.position = Vector3(0, 0.1, -length / 2.0)
	p.emitting = true
	p.visibility_aabb = AABB(Vector3(-2, -1, -length), Vector3(4, 4, length * 2.0))
	root.add_child(p)
	var bed := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(half_width * 2.6, length + half_width)
	bed.mesh = q
	bed.material_override = glow_mat(Color(1, 0.35, 0.08, 0.8), false, soft_dot(), 4.0)
	bed.transform = Transform3D(Basis(Vector3.RIGHT, -PI / 2.0), Vector3(0, 0.03, -length / 2.0))
	bed.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(bed)
	if quality > 0:
		var l := light(Color(1.0, 0.5, 0.15), 2.5, length * 0.8 + 2.0)
		l.position = Vector3(0, 0.8, -length / 2.0)
		root.add_child(l)
	return root


static func shield_mat(colour: Color, strength: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SHIELD_SHADER
	m.set_shader_parameter("colour", colour)
	m.set_shader_parameter("strength", strength)
	return m


# Enemy projectile: a hot violet orb with a short trail, colours no spell uses.
static func shot() -> Node3D:
	var root := Node3D.new()
	var core := SphereMesh.new()
	core.radius = 0.08
	core.height = 0.16
	var mi := MeshInstance3D.new()
	mi.mesh = core
	mi.material_override = glow_mat(Color(1, 0.75, 1.0), false)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	root.add_child(halo(Color(1, 0.3, 0.75, 0.9), 0.45))
	var trail := process(Vector2(0.0, 0.1), 180.0, 0.0, 1.0, fade([[0.0, Color(1, 0.4, 0.8, 0.8)], [1.0, Color(0.6, 0.1, 0.5, 0)]]), Vector2(0.6, 1.0))
	trail.scale_curve = shrink()
	var t := stream(trail, n([10, 20, 30]), 0.35, glow_mat(Color(1, 0.3, 0.75)), 0.16)
	t.local_coords = false
	t.emitting = true
	root.add_child(t)
	return root
