class_name Music
extends Node

signal beat(index: int)

var beats := PackedFloat64Array()
var downbeats := PackedFloat64Array()
var onsets := PackedFloat64Array()
var energy: Array = []
var bpm := 0.0
var offset := 0.0
var duration := 0.0
var title := ""
# Seconds added to time(): positive makes the song clock run ahead of what the player hears.
var latency_offset := 0.0
static var default_songs_dir := ProjectSettings.globalize_path("res://").path_join("../songs").simplify_path()
var songs_dir := default_songs_dir

var player := AudioStreamPlayer.new()
var emitted := -1
var started_ms := 0
var started_from := 0.0
var playing := false
# While the app is paused: when it paused, so the wall clock skips the pause.
var paused_ms := -1
# Without an audio device the player never advances; the wall clock stands in after this long.
const DEVICE_GRACE_S := 0.5


func _ready() -> void:
	add_child(player)


func load_song(slug: String) -> bool:
	var base := songs_dir.path_join(slug)
	if not FileAccess.file_exists(base + ".beats.json"):
		return false
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(base + ".beats.json"))
	if not data is Dictionary:
		return false
	var stream := AudioStreamOggVorbis.load_from_file(base + ".ogg")
	if stream == null:
		return false
	player.stream = stream
	load_data(data)
	return true


func load_data(data: Dictionary) -> void:
	beats = PackedFloat64Array(data.beats)
	downbeats = PackedFloat64Array(data.downbeats)
	onsets = PackedFloat64Array(data.onsets)
	energy = data.energy
	bpm = data.bpm
	offset = data.offset
	duration = data.duration
	title = data.get("title", "")
	emitted = -1


func play(from := 0.0) -> void:
	player.play(from)
	started_ms = Time.get_ticks_msec()
	# The player pauses itself only when the tree pauses, not when it starts already paused.
	player.stream_paused = paused_ms >= 0
	paused_ms = started_ms if paused_ms >= 0 else -1
	started_from = from
	playing = true
	emitted = beats.bsearch(from, true) - 1


func stop() -> void:
	player.stop()
	playing = false


func _process(_delta: float) -> void:
	if playing:
		emit_until(time())


func _notification(what: int) -> void:
	if what == NOTIFICATION_PAUSED:
		paused_ms = Time.get_ticks_msec()
	elif what == NOTIFICATION_UNPAUSED and paused_ms >= 0:
		started_ms += Time.get_ticks_msec() - paused_ms
		paused_ms = -1


func wall() -> float:
	return ((paused_ms if paused_ms >= 0 else Time.get_ticks_msec()) - started_ms) / 1000.0


func clock_stalled() -> bool:
	return wall() > DEVICE_GRACE_S and player.get_playback_position() == started_from


func time() -> float:
	if not playing:
		return started_from + latency_offset
	if clock_stalled():
		return started_from + wall() + latency_offset
	var mixing := AudioServer.get_time_since_last_mix() if paused_ms < 0 else 0.0
	var heard := player.get_playback_position() + mixing - AudioServer.get_output_latency()
	return heard + latency_offset


func emit_until(t: float) -> void:
	while emitted + 1 < beats.size() and beats[emitted + 1] <= t:
		emitted += 1
		beat.emit(emitted)


# -1.0 when the song has no beat after `after`.
func next_beat(after: float) -> float:
	var i := beats.bsearch(after, false)
	return beats[i] if i < beats.size() else -1.0


func phase_at(t: float) -> float:
	var i := beats.bsearch(t, false)
	if i == 0 or i >= beats.size():
		return 0.0
	return (t - beats[i - 1]) / (beats[i] - beats[i - 1])


func beat_phase() -> float:
	return phase_at(time())
