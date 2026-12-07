class_name Sfx
extends Node3D

# A few short cues made in code (no sound files), heard when text can't be read mid-move: a count-in tick, go, the
# rest chimes (down: a break starts, up: it ends), success, fail, and a positional threat ping. Plays on the master
# bus beside an app's music, which keeps its own player and clock. App.sfx; volume from SETTING (0 = off).

const RATE := 22050
# The cue's notes in Hz, played one after another, and each note's length in seconds.
const PITCHES := {"tick": [1760.0], "go": [880.0, 1320.0], "up": [523.0, 659.0, 784.0], "down": [784.0, 659.0, 523.0],
		"success": [523.0, 659.0, 784.0, 1047.0], "fail": [311.0, 233.0], "threat": [110.0], "thud": [140.0, 90.0],
		"knock": [700.0]}
const NOTE_S := {"tick": 0.035, "go": 0.09, "up": 0.12, "down": 0.12, "success": 0.1, "fail": 0.2, "threat": 0.3, "thud": 0.05,
		"knock": 0.05}
# thud: a chop or a bat's hit; knock: an arrow in a target (both positional, played quieter with `gain`).
const CUES := ["tick", "go", "up", "down", "success", "fail", "threat", "thud", "knock"]
const PEAK := 0.6
const SETTING := {"key": "cue_volume", "type": "float", "min": 0.0, "max": 1.0, "step": 0.05, "default": 0.6,
		"label": "cue sounds (count-in, breaks; 0 = off)", "shared": true, "hidden": true}

var volume := 0.6
var streams := {}
var players: Array[AudioStreamPlayer] = []
var spots: Array[AudioStreamPlayer3D] = []
var next := 0


func _init() -> void:
	name = "Sfx"
	process_mode = Node.PROCESS_MODE_ALWAYS
	for i in 4:
		var p := AudioStreamPlayer.new()
		players.append(p)
		add_child(p)
	for i in 3:
		var s := AudioStreamPlayer3D.new()
		s.top_level = true
		spots.append(s)
		add_child(s)


# Each note a sine with a little second harmonic, a 5 ms attack and an exponential decay to silence.
static func samples(cue: String) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var n := int(NOTE_S[cue] * RATE)
	for hz: float in PITCHES[cue]:
		for i in n:
			var t := float(i) / RATE
			var env := minf(t / 0.005, 1.0) * exp(-5.0 * t / NOTE_S[cue]) * (1.0 - float(i) / n)
			out.append(PEAK * env * (0.85 * sin(TAU * hz * t) + 0.15 * sin(2.0 * TAU * hz * t)))
	return out


static func stream(cue: String) -> AudioStreamWAV:
	var a := samples(cue)
	var pcm := PackedByteArray()
	pcm.resize(a.size() * 2)
	for i in a.size():
		pcm.encode_s16(i * 2, int(a[i] * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.data = pcm
	return w


# Plays `cue` (at `at` in the world for a positional one) at `gain` times the volume; false when off or unknown.
func play(cue: String, at: Variant = null, gain := 1.0) -> bool:
	if volume * gain <= 0.0 or cue not in CUES:
		return false
	if not streams.has(cue):
		streams[cue] = stream(cue)
	if not is_inside_tree():
		return true
	next += 1
	var p: Node = spots[next % spots.size()] if at is Vector3 else players[next % players.size()]
	if at is Vector3:
		p.global_position = at
	p.stream = streams[cue]
	p.volume_db = linear_to_db(volume * gain)
	p.play()
	return true
