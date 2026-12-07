class_name SoarVario
extends AudioStreamPlayer

# A glider pilot's variometer: beeps in rising air, faster and higher the stronger the climb; a low tone in strong sink.

const RATE := 11025.0
const LIFT_FROM := 0.2
const SINK_FROM := -2.5

var climb := 0.0
var on := true
var phase := 0.0
var clock := 0.0
var playback: AudioStreamGeneratorPlayback


func _ready() -> void:
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = RATE
	gen.buffer_length = 0.1
	stream = gen
	volume_db = -14.0
	play()
	playback = get_stream_playback()


func _process(_delta: float) -> void:
	if playback == null:
		return
	for i in playback.get_frames_available():
		playback.push_frame(Vector2.ONE * sample())


func sample() -> float:
	clock += 1.0 / RATE
	if not on:
		return 0.0
	var hz := 0.0
	var gate := true
	if climb > LIFT_FROM:
		hz = 600.0 + 180.0 * minf(climb, 6.0)
		var beeps := 2.0 + 1.5 * minf(climb, 6.0)
		gate = fmod(clock * beeps, 1.0) < 0.5
	elif climb < SINK_FROM:
		hz = 220.0
	if hz == 0.0 or not gate:
		return 0.0
	phase = fmod(phase + hz / RATE, 1.0)
	return 0.25 * sin(TAU * phase)
