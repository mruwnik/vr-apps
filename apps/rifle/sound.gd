class_name RifleSound
extends Node3D
# The range's sounds, synthesised at load (no samples to license or fetch): noise bursts through one-pole filters for
# the crack, clack, dust and splash, decaying inharmonic modes for steel and the gong. Each plays from where it
# happens through an AudioStreamPlayer3D. Sounds from downrange start when the bullet lands plus the time sound
# takes to come back (distance / 343 m/s), as at a real range.

const RATE := 22050
const SPEED_OF_SOUND := 343.0
# Per sound: level (dB) and how far it carries (unit_size m).
const MIX := {
	"shot": [-3.0, 6.0], "dry": [-14.0, 0.5], "clack": [-10.0, 0.6], "steel": [-2.0, 40.0], "gong": [-2.0, 25.0],
	"clay": [-4.0, 25.0], "dust": [-10.0, 12.0], "splash": [-8.0, 12.0], "runner": [-6.0, 25.0],
}

static var streams := {}

var listener: Node3D
var volume := 0.7


static func make(kind: String) -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(kind)
	match kind:
		"shot":
			# A sharp crack, the muzzle's thump, a short rolling tail.
			return mix([burst(rng, 0.09, 0.0008, 0.018, 0.9, 1.0), tone(110.0, 0.12, 0.03, 0.5), burst(rng, 0.45, 0.004, 0.14, 0.08, 0.35)])
		"dry":
			return burst(rng, 0.03, 0.0003, 0.004, 0.6, 0.8)
		"clack":
			return mix([burst(rng, 0.09, 0.0003, 0.007, 0.5, 0.9), tone(1800.0, 0.04, 0.006, 0.15)])
		"steel":
			return mix([modes([[820.0, 0.5, 0.55], [1975.0, 0.35, 0.3], [3370.0, 0.2, 0.18], [5120.0, 0.1, 0.1]], 0.7), burst(rng, 0.02, 0.0002, 0.004, 0.9, 0.5)])
		"gong":
			return mix([modes([[212.0, 0.5, 2.2], [523.0, 0.35, 1.6], [871.0, 0.25, 1.1], [1430.0, 0.12, 0.6]], 2.4)])
		"clay":
			var crack := burst(rng, 0.03, 0.0003, 0.008, 0.85, 0.9)
			var chips := burst(rng, 0.2, 0.003, 0.06, 0.6, 0.45)
			return mix([crack, chips])
		"dust":
			return burst(rng, 0.25, 0.004, 0.07, 0.05, 0.6)
		"splash":
			return mix([burst(rng, 0.4, 0.01, 0.12, 0.25, 0.6), tone(380.0, 0.15, 0.04, 0.15)])
		"runner":
			return mix([burst(rng, 0.06, 0.0005, 0.012, 0.3, 0.8), tone(160.0, 0.18, 0.05, 0.5)])
	return PackedFloat32Array()


# Noise with attack/decay (s), through a one-pole low-pass: `bright` 0 dull .. 1 open.
static func burst(rng: RandomNumberGenerator, length: float, attack: float, decay: float, bright: float, level: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(int(length * RATE))
	var lp := 0.0
	var k := lerpf(0.04, 1.0, bright * bright)
	for i in out.size():
		var t := float(i) / RATE
		lp += k * (rng.randf_range(-1.0, 1.0) - lp)
		out[i] = lp * level * envelope(t, attack, decay)
	return out


static func tone(hz: float, length: float, decay: float, level: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(int(length * RATE))
	for i in out.size():
		var t := float(i) / RATE
		out[i] = sin(TAU * hz * t) * level * envelope(t, 0.001, decay)
	return out


# Struck metal: [hz, level, decay s] per mode.
static func modes(list: Array, length: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(int(length * RATE))
	for m: Array in list:
		for i in out.size():
			var t := float(i) / RATE
			out[i] += sin(TAU * m[0] * t) * m[1] * envelope(t, 0.0005, m[2])
	return out


static func envelope(t: float, attack: float, decay: float) -> float:
	return minf(t / attack, 1.0) * exp(-maxf(t - attack, 0.0) / decay)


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


static func stream(kind: String) -> AudioStreamWAV:
	if streams.has(kind):
		return streams[kind]
	var samples := make(kind)
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		bytes.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32767.0))
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = RATE
	s.stereo = false
	s.data = bytes
	streams[kind] = s
	return s


func _ready() -> void:
	for kind: String in MIX:
		stream(kind)


# Plays `kind` at `at`; `far` sounds wait for the sound to travel from there to the listener.
func play(kind: String, at: Vector3, far := false) -> void:
	if volume <= 0.0 or not is_inside_tree():
		return
	var wait := at.distance_to(listener.global_position) / SPEED_OF_SOUND if far and listener else 0.0
	if wait > 0.01:
		get_tree().create_timer(wait).timeout.connect(start.bind(kind, at))
	else:
		start(kind, at)


func start(kind: String, at: Vector3) -> void:
	var p := AudioStreamPlayer3D.new()
	p.stream = stream(kind)
	p.volume_db = MIX[kind][0] + linear_to_db(volume)
	p.unit_size = MIX[kind][1]
	p.max_db = 3.0
	p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	p.position = at
	add_child(p)
	p.finished.connect(p.queue_free)
	p.play()
