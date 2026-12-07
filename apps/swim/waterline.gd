class_name SwimWaterline
extends Node3D

# Where each arm meets the water: a foam ring on the surface where the line from shoulder to palm crosses it (or under
# a palm skimming it), and a splash of drops with a short slosh when a hand goes in. World frame, surface at y = 0.

const RING_R := 0.09
const SKIM_M := 0.08
const SPLASH_MIN_MS := 0.6
const RATE := 22050

var rings := {}
var splashes := {}
var sounds := {}
var slosh: AudioStreamWAV


func _init() -> void:
	slosh = noise_burst(0.3)
	var foam := StandardMaterial3D.new()
	foam.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	foam.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	foam.albedo_color = Color(1.0, 1.0, 1.0, 0.75)
	for side in ["left", "right"]:
		var ring := MeshInstance3D.new()
		var t := TorusMesh.new()
		t.inner_radius = RING_R * 0.6
		t.outer_radius = RING_R
		t.rings = 24
		t.ring_segments = 6
		t.material = foam
		ring.mesh = t
		ring.scale = Vector3(1.0, 0.25, 1.0)
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(ring)
		rings[side] = ring
		splashes[side] = drops(foam)
		add_child(splashes[side])
		var player := AudioStreamPlayer3D.new()
		player.stream = slosh
		player.volume_db = -6.0
		add_child(player)
		sounds[side] = player


func drops(mat: Material) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	var s := SphereMesh.new()
	s.radius = 0.008
	s.height = 0.016
	s.radial_segments = 6
	s.rings = 3
	s.material = mat
	p.mesh = s
	p.amount = 20
	p.one_shot = true
	p.emitting = false
	p.explosiveness = 0.9
	p.lifetime = 0.6
	p.direction = Vector3.UP
	p.spread = 35.0
	p.initial_velocity_min = 0.8
	p.initial_velocity_max = 2.0
	p.gravity = Vector3(0.0, -9.8, 0.0)
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.05
	return p


# shoulder and palm in world space.
func show_arm(side: String, shoulder: Vector3, palm: Vector3) -> void:
	var ring: MeshInstance3D = rings[side]
	var crosses := (shoulder.y > 0.0) != (palm.y > 0.0)
	ring.visible = crosses or absf(palm.y) < SKIM_M
	if not ring.visible:
		return
	var at := shoulder.lerp(palm, shoulder.y / (shoulder.y - palm.y)) if crosses else palm
	ring.global_position = Vector3(at.x, 0.01, at.z)


func splash(side: String, at: Vector3, speed: float) -> void:
	if speed < SPLASH_MIN_MS:
		return
	var p: CPUParticles3D = splashes[side]
	p.global_position = Vector3(at.x, 0.02, at.z)
	p.initial_velocity_max = clampf(speed, 1.0, 3.0)
	p.restart()
	var s: AudioStreamPlayer3D = sounds[side]
	s.global_position = p.global_position
	s.volume_db = linear_to_db(clampf(speed / 3.0, 0.2, 1.0))
	s.play()


# Low-passed noise with a fast attack and a decay: a slosh.
static func noise_burst(seconds: float) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var n := int(seconds * RATE)
	var data := PackedByteArray()
	data.resize(n * 2)
	var low := 0.0
	for i in n:
		var t := float(i) / RATE
		low = lerpf(low, rng.randf_range(-1.0, 1.0), 0.18)
		var env := minf(t / 0.01, 1.0) * exp(-t * 11.0)
		data.encode_s16(i * 2, int(clampf(low * env * 2.2, -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.data = data
	return w
