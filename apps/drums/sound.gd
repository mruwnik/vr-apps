class_name DrumsSound
extends Node3D
# The drums' sounds, synthesised at load: a big drum's boom (a low partial whose pitch drops as the skin settles, two
# inharmonic partials over it and the slap of the stick) and the rim's dry click. Harder strikes play a layer with
# more pitch drop and slap, and louder; each plays from where the stick hit. A miss is a dull, short thud.

const RATE := 22050
const LAYERS := 3
const BOOM_HZ := 68.0
const UNIT_SIZE := 3.0

static var streams := {}

var volume := 0.8


# strength 0..1 picks the layer: soft, medium, hard.
static func make(kind: String, layer: int) -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(kind) + layer
	var hard := float(layer) / (LAYERS - 1)
	if kind == "miss":
		return mix([partials([[48.0, 0.5, 0.06]], 0.2, 0.0), noise(rng, 0.12, 0.03, 0.05, 0.5)])
	if kind == "rim":
		return mix([noise(rng, 0.05, 0.004, lerpf(0.6, 1.0, hard), 0.6),
				partials([[920.0, 0.5, 0.045], [2350.0, 0.3, 0.025], [3900.0, 0.15, 0.012]], 0.15, 0.0)])
	return mix([partials([[BOOM_HZ, 1.0, 0.55], [BOOM_HZ * 1.59, 0.35, 0.28], [BOOM_HZ * 2.31, 0.15, 0.12]], 1.3, lerpf(0.25, 0.8, hard)),
			noise(rng, 0.08, 0.018, lerpf(0.15, 0.5, hard), lerpf(0.08, 0.35, hard))])


# [hz, level, decay s] each; `drop` is how far above itself each partial starts, falling within 40 ms.
static func partials(list: Array, length: float, drop: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(int(length * RATE))
	for m: Array in list:
		var phase := 0.0
		for i in out.size():
			var t := float(i) / RATE
			phase += TAU * m[0] * (1.0 + drop * exp(-t / 0.04)) / RATE
			out[i] += sin(phase) * m[1] * minf(t / 0.002, 1.0) * exp(-t / m[2])
	return out


# Noise with a decay, through a one-pole low-pass: `bright` 0 dull .. 1 open.
static func noise(rng: RandomNumberGenerator, length: float, decay: float, bright: float, level: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(int(length * RATE))
	var lp := 0.0
	var k := lerpf(0.04, 1.0, bright * bright)
	for i in out.size():
		lp += k * (rng.randf_range(-1.0, 1.0) - lp)
		out[i] = lp * level * exp(-float(i) / RATE / decay)
	return out


# Sum, then scale down only if it would clip.
static func mix(parts: Array) -> PackedFloat32Array:
	var n := 0
	for p: PackedFloat32Array in parts:
		n = maxi(n, p.size())
	var out := PackedFloat32Array()
	out.resize(n)
	for p: PackedFloat32Array in parts:
		for i in p.size():
			out[i] += p[i]
	var peak := 0.0
	for v in out:
		peak = maxf(peak, absf(v))
	if peak > 0.95:
		for i in n:
			out[i] *= 0.95 / peak
	return out


static func stream(kind: String, layer: int) -> AudioStreamWAV:
	var key := "%s%d" % [kind, layer]
	if streams.has(key):
		return streams[key]
	var samples := make(kind, layer)
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		bytes.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32767.0))
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = RATE
	s.data = bytes
	streams[key] = s
	return s


func _ready() -> void:
	for kind in ["don", "rim", "miss"]:
		for layer in LAYERS:
			stream(kind, layer)


func play(kind: String, strength: float, at: Vector3) -> void:
	if volume <= 0.0 or not is_inside_tree():
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = stream(kind, mini(int(strength * LAYERS), LAYERS - 1))
	p.volume_db = linear_to_db(volume * lerpf(0.3, 1.0, strength))
	p.unit_size = UNIT_SIZE
	p.position = at
	add_child(p)
	p.finished.connect(p.queue_free)
	p.play()
