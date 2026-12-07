class_name PadSound
extends Node
# The gym's sounds, synthesised at load with the drums' helpers: the round bell (a bronze ding: inharmonic partials
# that ring on) and the trainer's clapper ten seconds before the bell (two dry wooden knocks).

const RATE := DrumsSound.RATE
const BELL_HZ := 880.0
const DING_GAP_S := 0.35

var streams := {}


func _ready() -> void:
	streams.bell = wav(DrumsSound.mix([DrumsSound.partials([[BELL_HZ, 0.6, 1.2], [BELL_HZ * 2.76, 0.3, 0.6],
			[BELL_HZ * 5.4, 0.15, 0.3], [BELL_HZ * 0.5, 0.25, 1.6]], 1.8, 0.0)]))
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var knock := DrumsSound.mix([DrumsSound.noise(rng, 0.06, 0.012, 0.7, 0.8),
			DrumsSound.partials([[1400.0, 0.5, 0.02], [2900.0, 0.25, 0.01]], 0.06, 0.0)])
	var clap := PackedFloat32Array()
	clap.resize(int(0.3 * RATE))
	for i in knock.size():
		clap[i] += knock[i]
		clap[i + int(0.15 * RATE)] += knock[i]
	streams.clapper = wav(clap)


static func wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		bytes.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32767.0))
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = RATE
	s.data = bytes
	return s


# `times` dings: one opens a round, three close it.
func bell(times := 1) -> void:
	for k in times:
		get_tree().create_timer(k * DING_GAP_S).timeout.connect(play.bind("bell"))


func play(what: String) -> void:
	if not is_inside_tree():
		return
	var p := AudioStreamPlayer.new()
	p.stream = streams[what]
	add_child(p)
	p.finished.connect(p.queue_free)
	p.play()
