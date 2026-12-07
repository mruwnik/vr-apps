extends Node3D

# What gives a thermal away: a cumulus where it condenses at cloudbase, dust and seeds rising in its core near the
# ground, and birds circling in it. All follow SoarAir.core, so they lean downwind with height as the lift does.
# Visuals pair with SoarAir.thermals by identity: a thermal that dies takes its visuals with it.

const CLOUD_SHADER := preload("res://soar/scenery_cloud.gdshader")
const PUFFS := 24
const DUST_HEIGHT := 260.0
const BIRDS_FROM := 2.0
const BIRD_SPAN := 2.8

var air: SoarAir
var records: Array[Dictionary] = []
var cloud_material := ShaderMaterial.new()
var dust_mesh := QuadMesh.new()
var bird_mesh := wing_mesh()
var bird_material := StandardMaterial3D.new()
var rng := RandomNumberGenerator.new()
var dust_amount := 160
var haze := 1.0


func build(p_air: SoarAir) -> void:
	air = p_air
	rng.seed = 5
	cloud_material.shader = CLOUD_SHADER
	var noise := NoiseTexture2D.new()
	noise.noise = FastNoiseLite.new()
	noise.noise.frequency = 0.02
	noise.seamless = true
	noise.generate_mipmaps = true
	cloud_material.set_shader_parameter("noise", noise)
	var dot := Gradient.new()
	dot.set_color(0, Color(1, 1, 1, 1))
	dot.set_color(1, Color(1, 1, 1, 0))
	var tex := GradientTexture2D.new()
	tex.gradient = dot
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	m.albedo_color = Color(0.85, 0.75, 0.6, 0.5)
	m.vertex_color_use_as_albedo = true
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	dust_mesh.size = Vector2.ONE * 4.0
	dust_mesh.material = m
	bird_material.albedo_color = Color(0.06, 0.05, 0.05)
	bird_material.roughness = 0.8
	bird_material.cull_mode = BaseMaterial3D.CULL_DISABLED


func set_sun(towards: Vector3, energy: float) -> void:
	cloud_material.set_shader_parameter("sun_dir", towards)
	cloud_material.set_shader_parameter("energy", clampf(energy, 0.1, 1.3))


func update(delta: float, viewer: Vector3, time_scale: float) -> void:
	var live := air.thermals
	for r in records.filter(func(r: Dictionary) -> bool: return not live.any(func(t: Dictionary) -> bool: return is_same(t, r.t))):
		for n: Node in r.nodes:
			n.queue_free()
		records.erase(r)
	for t: Dictionary in live:
		if not records.any(func(r: Dictionary) -> bool: return is_same(r.t, t)):
			records.append(make(t))
	cloud_material.set_shader_parameter("base_y", air.cloudbase)
	for r in records:
		place(r, delta, viewer, time_scale)


func make(t: Dictionary) -> Dictionary:
	var width := clampf(t.radius * 9.0, 500.0, 1100.0) * clampf(t.strength / air.thermal_strength, 0.7, 1.3)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var quad := QuadMesh.new()
	mm.mesh = quad
	mm.instance_count = PUFFS
	var puffs: Array[Vector4] = []
	# A flat-bottomed heap: a wide base layer, then narrower tiers towering in the middle.
	for i in PUFFS:
		var tier := 0 if i < 10 else (1 if i < 18 else 2)
		var spread: float = width * [0.45, 0.3, 0.17][tier]
		var a := rng.randf() * TAU
		var d: float = sqrt(rng.randf()) * spread
		var size: float = width * [rng.randf_range(0.3, 0.42), rng.randf_range(0.28, 0.36), rng.randf_range(0.22, 0.3)][tier]
		var y: float = width * [0.12, rng.randf_range(0.25, 0.4), rng.randf_range(0.42, 0.58)][tier]
		puffs.append(Vector4(cos(a) * d, y, sin(a) * d * 0.8, size))
	var cloud := MultiMeshInstance3D.new()
	cloud.multimesh = mm
	cloud.material_override = cloud_material
	cloud.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cloud.custom_aabb = AABB(Vector3(-width, -50, -width), Vector3(width * 2, width * 1.4, width * 2))
	add_child(cloud)
	var dust := GPUParticles3D.new()
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	pm.emission_ring_axis = Vector3.UP
	pm.emission_ring_radius = t.radius * 0.55
	pm.emission_ring_inner_radius = 0.0
	pm.emission_ring_height = 20.0
	pm.gravity = Vector3.ZERO
	pm.spread = 8.0
	pm.scale_min = 0.5
	pm.scale_max = 1.4
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1, 1, 1, 0))
	ramp.set_color(1, Color(1, 1, 1, 0))
	ramp.add_point(0.15, Color(1, 1, 1, 1))
	ramp.add_point(0.6, Color(1, 1, 1, 0.6))
	var ramp_tex := GradientTexture1D.new()
	ramp_tex.gradient = ramp
	pm.color_ramp = ramp_tex
	dust.process_material = pm
	dust.draw_pass_1 = dust_mesh
	dust.amount = maxi(dust_amount, 1)
	dust.emitting = dust_amount > 0
	dust.lifetime = DUST_HEIGHT / maxf(t.strength, 0.5)
	dust.preprocess = dust.lifetime
	dust.local_coords = false
	dust.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(dust)
	var birds: Array[Dictionary] = []
	var turn := 1.0 if rng.randf() < 0.5 else -1.0
	var count := 0 if t.strength < BIRDS_FROM else (2 if t.strength < BIRDS_FROM * 1.4 else 3)
	for i in count:
		var b := MeshInstance3D.new()
		b.mesh = bird_mesh
		b.material_override = bird_material
		add_child(b)
		var lo: float = t.base + 120.0
		birds.append({"node": b, "angle": rng.randf() * TAU, "r": t.radius * rng.randf_range(0.35, 0.6), "turn": turn,
				"y": lerpf(lo, maxf(air.cloudbase - 150.0, lo + 1.0), rng.randf()), "climb": rng.randf_range(0.4, 0.7)})
	return {"t": t, "cloud": cloud, "puffs": puffs, "width": width, "dust": dust, "pm": pm, "birds": birds,
			"nodes": [cloud, dust] + birds.map(func(b: Dictionary) -> Node: return b.node)}


func place(r: Dictionary, delta: float, viewer: Vector3, time_scale: float) -> void:
	var t: Dictionary = r.t
	var f := air.fade(t)
	var c := air.core(t, air.cloudbase)
	var cloud: MultiMeshInstance3D = r.cloud
	cloud.position = Vector3(c.x, air.cloudbase, c.y)
	cloud.scale = Vector3.ONE * lerpf(0.4, 1.0, f)
	cloud.visible = f > 0.01
	cloud.set_instance_shader_parameter("fade", smoothstep(0.0, 0.5, f))
	cloud.set_instance_shader_parameter("top_y", air.cloudbase + r.width * 0.7 * cloud.scale.x)
	# Back to front, for the blend.
	var eye := cloud.transform.affine_inverse() * viewer
	var puffs: Array = r.puffs.duplicate()
	puffs.sort_custom(func(a: Vector4, b: Vector4) -> bool:
		return eye.distance_squared_to(Vector3(a.x, a.y, a.z)) > eye.distance_squared_to(Vector3(b.x, b.y, b.z)))
	for i in puffs.size():
		var p: Vector4 = puffs[i]
		cloud.multimesh.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * p.w), Vector3(p.x, p.y, p.z)))
	var dust: GPUParticles3D = r.dust
	var rise := Vector3(air.wind.x, maxf(t.strength, 0.5), air.wind.z)
	r.pm.direction = rise.normalized()
	r.pm.initial_velocity_min = rise.length() * 0.8
	r.pm.initial_velocity_max = rise.length() * 1.1
	dust.position = Vector3(t.x, t.base, t.z)
	dust.speed_scale = time_scale
	dust.amount_ratio = f * haze
	dust.visible = f * haze > 0.01 and dust_amount > 0
	var top := Vector3(rise.x, rise.y, rise.z) * DUST_HEIGHT / rise.y
	dust.visibility_aabb = AABB(Vector3(minf(top.x, 0.0) - t.radius, -10.0, minf(top.z, 0.0) - t.radius),
			Vector3(absf(top.x) + 2.0 * t.radius, DUST_HEIGHT + 20.0, absf(top.z) + 2.0 * t.radius))
	for b: Dictionary in r.birds:
		b.y += b.climb * t.strength * f * delta
		if b.y > air.cloudbase - 120.0:
			b.y = t.base + 150.0
		b.angle += b.turn * delta * 12.0 / b.r
		var centre := air.core(t, b.y)
		var at := Vector3(centre.x + cos(b.angle) * b.r, b.y, centre.y + sin(b.angle) * b.r)
		var heading: Vector3 = Vector3(-sin(b.angle), 0.0, cos(b.angle)) * b.turn
		var basis := Basis.looking_at(heading, Vector3.UP).rotated(heading, -b.turn * 0.4)
		# A bird a kilometre off is a pixel; drawing it bigger keeps it a cue.
		var s := clampf(at.distance_to(viewer) / 600.0, 1.0, 3.0)
		b.node.transform = Transform3D(basis.scaled_local(Vector3.ONE * s), at)
		b.node.visible = f > 0.3


# A soaring silhouette: broad wings with a little dihedral and upswept tips, a short body and tail. Faces -Z.
static func wing_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half := BIRD_SPAN / 2.0
	for side in [-1.0, 1.0]:
		var root_le := Vector3(0.08 * side, 0.0, -0.25)
		var root_te := Vector3(0.08 * side, 0.0, 0.25)
		var mid_le := Vector3(half * 0.65 * side, 0.08, -0.22)
		var mid_te := Vector3(half * 0.65 * side, 0.08, 0.2)
		var tip := Vector3(half * side, 0.2, 0.05)
		for tri in [[root_le, mid_le, root_te], [mid_le, mid_te, root_te], [mid_le, tip, mid_te]]:
			for v: Vector3 in tri:
				st.set_normal(Vector3.UP)
				st.add_vertex(v)
	for tri in [[Vector3(0, 0.02, -0.55), Vector3(0.09, 0, 0.1), Vector3(-0.09, 0, 0.1)],
			[Vector3(0, 0, 0.1), Vector3(0.14, 0, 0.55), Vector3(-0.14, 0, 0.55)]]:
		for v: Vector3 in tri:
			st.set_normal(Vector3.UP)
			st.add_vertex(v)
	return st.commit()


func set_quality(i: int) -> void:
	if dust_amount == [0, 160, 320][i]:
		return
	dust_amount = [0, 160, 320][i]
	for r in records:
		r.dust.amount = maxi(dust_amount, 1)
		r.dust.emitting = dust_amount > 0


func status() -> Dictionary:
	return {"clouds": records.filter(func(r: Dictionary) -> bool: return r.cloud.visible).size(),
			"birds": records.reduce(func(n: int, r: Dictionary) -> int: return n + r.birds.size(), 0)}
