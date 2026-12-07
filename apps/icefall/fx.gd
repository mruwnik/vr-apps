class_name IcefallFx
extends Node3D

# Feedback where it happens: a thunk, chips and a pock mark for a bite; a scrape, a streak of frost and the reason in
# words for a skid; a crack for brittle ice breaking; a crunch for crampons. Sounds are synthesised, no assets.

const RATE := 22050
const VOICES := 6
const MARKS := 40
const WHY := {"weak": "too slow:\nswing harder", "glancing": "too glancing:\nswing square on",
		"angle": "turn the pick\ninto the ice", "pumped": "pumped:\nrest first"}
const WARN := Color(1.0, 0.85, 0.6)
# Said below the axe, nearer eye level, where it's read without looking up.
const SAY_BELOW := Vector3(0, -0.4, 0.15)
const CHIP := Color(0.9, 0.97, 1.0)
const MARK := Color(0.2, 0.35, 0.5)
const SAY_S := 1.6

var sounds := {}
var voices: Array[AudioStreamPlayer3D] = []
var next_voice := 0
var marks: Array[Node3D] = []
var rng := RandomNumberGenerator.new()


func _ready() -> void:
	sounds = {"thunk": thunk(), "scrape": scrape(), "crack": crack(), "crunch": crunch()}
	for i in VOICES:
		var v := AudioStreamPlayer3D.new()
		v.unit_size = 3.0
		add_child(v)
		voices.append(v)


static func wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		bytes.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.data = bytes
	return w


# Builds `seconds` of sound from f(t, noise) -> sample.
static func synth(seconds: float, f: Callable) -> AudioStreamWAV:
	var r := RandomNumberGenerator.new()
	r.seed = 3
	var out := PackedFloat32Array()
	out.resize(int(seconds * RATE))
	for i in out.size():
		out[i] = f.call(float(i) / RATE, r.randf_range(-1.0, 1.0))
	return wav(out)


static func thunk() -> AudioStreamWAV:
	return synth(0.25, func(t: float, n: float) -> float:
		return 0.9 * sin(TAU * 110.0 * t * (1.0 - t)) * exp(-t * 22.0) + 0.6 * n * exp(-t * 90.0))


static func scrape() -> AudioStreamWAV:
	return synth(0.35, func(t: float, n: float) -> float:
		return 0.45 * n * sin(PI * t / 0.35) * (0.6 + 0.4 * sin(TAU * 37.0 * t)))


static func crack() -> AudioStreamWAV:
	return synth(0.5, func(t: float, n: float) -> float:
		return n * exp(-fmod(t, 0.09) * 60.0) * exp(-t * 4.0))


static func crunch() -> AudioStreamWAV:
	return synth(0.18, func(t: float, n: float) -> float:
		return (0.7 * n + 0.4 * sin(TAU * 70.0 * t)) * exp(-t * 25.0))


func play(name: String, at: Vector3, volume_db := 0.0) -> void:
	var v := voices[next_voice]
	next_voice = (next_voice + 1) % VOICES
	v.stream = sounds[name]
	v.volume_db = volume_db
	v.global_position = at
	v.play()


func burst(at: Vector3, dir: Vector3, amount: int, speed: float, color: Color, size: float) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.emitting = true
	p.amount = amount
	p.lifetime = 0.9
	p.explosiveness = 0.95
	p.direction = dir
	p.spread = 50.0
	p.initial_velocity_min = speed * 0.5
	p.initial_velocity_max = speed
	p.gravity = Vector3(0, -9.8, 0)
	var mesh := BoxMesh.new()
	mesh.size = Vector3.ONE * size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color * 0.4
	mesh.material = mat
	p.mesh = mesh
	add_child(p)
	p.global_position = at
	get_tree().create_timer(1.5).timeout.connect(p.queue_free)


func say(text: String, at: Vector3, color: Color) -> void:
	var l := Label3D.new()
	l.text = text
	l.font_size = 60
	l.pixel_size = 0.0016
	l.outline_size = 0
	l.modulate = color
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	var plate := HowToCard.back(l)
	add_child(l)
	l.global_position = at + SAY_BELOW
	var t := create_tween()
	t.tween_property(l, "position:y", l.position.y + 0.1, SAY_S)
	t.parallel().tween_property(l, "modulate:a", 0.0, SAY_S).set_ease(Tween.EASE_IN)
	t.parallel().tween_property(plate.material_override, "albedo_color:a", 0.0, SAY_S).set_ease(Tween.EASE_IN)
	t.tween_callback(l.queue_free)


func mark(at: Vector3) -> void:
	var disc := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.025
	mesh.bottom_radius = 0.025
	mesh.height = 0.004
	mesh.material = IcefallWorld.flat(MARK)
	disc.mesh = mesh
	add_child(disc)
	disc.global_transform = Transform3D(Basis(Vector3.RIGHT, PI / 2.0), at + Vector3(0, 0, 0.003))
	marks.append(disc)
	if marks.size() > MARKS:
		marks.pop_front().queue_free()


func clear() -> void:
	for m in marks:
		m.queue_free()
	marks.clear()


func event(e: Dictionary) -> void:
	match e.kind:
		"bite":
			play("thunk", e.at)
			burst(e.at, Vector3.BACK, 14, 2.0, CHIP, 0.012)
			mark(e.at)
			if e.brittle:
				say("brittle ice!", e.at, Color(1.0, 0.85, 0.4))
		"skid":
			play("scrape", e.at, -4.0)
			burst(e.at, Vector3(0, -0.5, 1).normalized(), 10, 1.2, CHIP, 0.006)
			say(WHY[e.why], e.at, WARN)
		"crack":
			play("crack", e.at)
			burst(e.at, Vector3.BACK, 24, 2.5, CHIP, 0.02)
			say("cracked out", e.at, WARN)
		"feet":
			play("crunch", e.at)
			burst(e.at, Vector3.BACK, 8, 1.0, CHIP, 0.008)
