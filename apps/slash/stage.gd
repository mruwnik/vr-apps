class_name SlashStage
extends Node3D

# Eclipse over a black sea: a causeway runs from the player toward a black sun on the horizon, obelisks stand in
# the water on both sides, two ridges of mountains close the horizon. Everything that moves with the music is a
# shader uniform set once per frame.

const SUN_DIR := Vector3(0.0, 0.095, -0.995)
const HORIZON := Color(0.32, 0.09, 0.26)
const WATER_Y := -0.45
const TRACK_HALF_W := 1.5
const TRACK_FROM := 3.0
const TRACK_TO := -110.0
const ECLIPSE_M := 450.0
const ECLIPSE_SIZE := 230.0
const BEAT_WAVE_MPS := 70.0
const HURT_S := 0.18
# The eclipse's light between songs: it stands right behind the results board and the prompt.
const BETWEEN_GLOW := 0.3

var floor_mat := shader("floor")
var water_mat := shader("water")
var mono_mat := shader("monolith")
var eclipse_mat := shader("eclipse")
var hurt_at := -100000
var between := false


static func shader(name: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://slash/%s.gdshader" % name)
	return m


func _ready() -> void:
	add_mesh(box(Vector3(TRACK_HALF_W * 2.0, 0.6, TRACK_FROM - TRACK_TO)), Vector3(0.0, -0.3, (TRACK_FROM + TRACK_TO) / 2.0), floor_mat)
	var sea := PlaneMesh.new()
	sea.size = Vector2(1400.0, 1400.0)
	add_mesh(sea, Vector3(0.0, WATER_Y, 0.0), water_mat)
	add_monoliths()
	add_ridge(320.0, 26.0, 11, Color(0.035, 0.014, 0.05), Color(0.5, 0.16, 0.36))
	add_ridge(190.0, 15.0, 23, Color(0.006, 0.004, 0.012), Color(0.3, 0.08, 0.25))
	var sun := QuadMesh.new()
	sun.size = Vector2.ONE * ECLIPSE_SIZE
	add_mesh(sun, SUN_DIR.normalized() * ECLIPSE_M, eclipse_mat)


func box(size: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	return b


func add_mesh(mesh: Mesh, at: Vector3, mat: Material) -> MeshInstance3D:
	var n := MeshInstance3D.new()
	n.mesh = mesh
	n.material_override = mat
	n.position = at
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(n)
	return n


# Rows of obelisks flank the causeway, taller and sparser further out: one draw call.
func add_monoliths() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var spots: Array[Transform3D] = []
	for side in [-1.0, 1.0]:
		for i in 15:
			var h := rng.randf_range(2.5, 6.0) + i * 0.25
			spots.append(Transform3D(Basis.from_scale(Vector3(1.0, h, 1.0)), Vector3(side * rng.randf_range(4.8, 6.5), WATER_Y + h / 2.0, -5.0 - i * 7.0 + rng.randf_range(-1.5, 1.5))))
		for i in 12:
			var h := rng.randf_range(9.0, 26.0)
			var w := rng.randf_range(1.6, 3.0)
			spots.append(Transform3D(Basis.from_scale(Vector3(w, h, w)), Vector3(side * rng.randf_range(12.0, 40.0), WATER_Y + h / 2.0, -rng.randf_range(10.0, 150.0))))
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = box(Vector3(0.4, 1.0, 0.4))
	mm.instance_count = spots.size()
	for i in spots.size():
		mm.set_instance_transform(i, spots[i])
	var n := MultiMeshInstance3D.new()
	n.multimesh = mm
	n.material_override = mono_mat
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(n)


# A ring of jagged peaks around the horizon, low where the sun sets so it stays in view.
func add_ridge(radius: float, height: float, seed_: int, base: Color, rim: Color) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_
	var waves: Array[Vector3] = []
	for k in 7:
		waves.append(Vector3(rng.randi_range(3, 40), rng.randf() * TAU, 1.0 / (k + 1.5)))
	var verts := PackedVector3Array()
	var colors := PackedColorArray()
	var n := 360
	for i in n + 1:
		var a := TAU * i / n
		var h := 0.0
		for w in waves:
			h += absf(sin(a * w.x + w.y)) * w.z
		var off := absf(wrapf(a, -PI, PI))
		h *= height * lerpf(0.12, 1.0, smoothstep(0.12, 0.7, off))
		var dir := Vector3(sin(a), 0.0, -cos(a))
		verts.append(dir * radius + Vector3(0.0, WATER_Y - 2.0, 0.0))
		verts.append(dir * radius + Vector3(0.0, WATER_Y + h, 0.0))
		colors.append(Color(0, 0, 0))
		colors.append(Color(1, 0, 0))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR] = colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLE_STRIP, arrays)
	var mat := shader("silhouette")
	mat.set_shader_parameter("base", base)
	mat.set_shader_parameter("rim", rim)
	add_mesh(mesh, Vector3.ZERO, mat)


func dress(env: Environment, sun: DirectionalLight3D) -> void:
	var sky := Sky.new()
	sky.sky_material = shader("sky")
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.3, 0.2, 0.45)
	env.ambient_light_energy = 0.35
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.0
	env.glow_intensity = 0.45
	env.glow_strength = 1.0
	env.glow_bloom = 0.0
	env.glow_hdr_threshold = 1.0
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	env.fog_enabled = true
	env.fog_light_color = HORIZON * 0.55
	env.fog_density = 0.006
	env.fog_sky_affect = 0.0
	sun.light_color = Color(1.0, 0.72, 0.62)
	sun.light_energy = 0.5
	sun.shadow_enabled = false
	sun.look_at_from_position(Vector3.ZERO, Vector3(0.0, -0.6, -0.5), Vector3.UP)


func hurt() -> void:
	hurt_at = Time.get_ticks_msec()


func effects(full: bool, env: Environment) -> void:
	env.glow_enabled = full


# phase: 0 on a beat, rising to 1 at the next; scroll: how far the blocks have moved since the last beat.
func beat(phase: float, beat_s: float, block_m: float, hit_z: float) -> void:
	var pulse := pow(1.0 - phase, 3.0)
	floor_mat.set_shader_parameter("pulse", pulse)
	floor_mat.set_shader_parameter("scroll", phase * block_m)
	floor_mat.set_shader_parameter("block_m", block_m)
	floor_mat.set_shader_parameter("hit_z", hit_z)
	floor_mat.set_shader_parameter("hurt", exp(-(Time.get_ticks_msec() - hurt_at) / 1000.0 / HURT_S))
	water_mat.set_shader_parameter("pulse", pulse)
	eclipse_mat.set_shader_parameter("pulse", pulse)
	eclipse_mat.set_shader_parameter("light", BETWEEN_GLOW if between else 1.0)
	mono_mat.set_shader_parameter("since", phase * beat_s)
	mono_mat.set_shader_parameter("wave_mps", BEAT_WAVE_MPS)
