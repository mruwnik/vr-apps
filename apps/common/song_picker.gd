class_name SongPicker
extends Node3D

# Between songs a pad click or stick flick left/right changes the song, without the HUD. It hangs under the start
# prompt (GameFlow) so it shows where the wearer is already looking.

var settings: Settings
var playing: Callable
var label := Label3D.new()


func _init(p_settings: Settings, p_playing: Callable) -> void:
	settings = p_settings
	playing = p_playing
	label.pixel_size = 0.0012
	label.font_size = 48
	label.outline_size = 14
	label.modulate = Color(0.85, 0.92, 1.0)
	label.outline_modulate = Color(0.08, 0.07, 0.2)
	label.no_depth_test = true
	label.render_priority = 10
	label.position = Vector3(0.0, -0.14, 0.0)
	add_child(label)
	settings.changed.connect(show_song)
	show_song()


# In an app's _ready after GameFlow.adopt: the picker under the flow's prompt, listening to the rig's flicks.
static func adopt(app: Node3D, flow: GameFlow) -> SongPicker:
	var picker := SongPicker.new(app.settings, func() -> bool: return flow.state == "playing")
	flow.prompt.add_child(picker)
	app.rig.step.connect(picker.flicked)
	return picker


# The prompt also shows while a song is paused under the HUD; the picker only between songs.
func _process(_delta: float) -> void:
	visible = not playing.call()


static func next(songs: Array, current: String, dir: int) -> String:
	var i := songs.find(current)
	return songs[0] if i < 0 else songs[posmod(i + dir, songs.size())]


func flicked(_hand: XRController3D, dir: Vector2) -> void:
	if playing.call() or dir.x == 0.0:
		return
	var e := settings.entry("song")
	settings.change({"song": next(e.options, settings.values.song, signi(roundi(dir.x)))})


func show_song() -> void:
	var e := settings.entry("song")
	label.text = "◀  %s  ▶\npad or stick left/right: song" % e.get("names", {}).get(settings.values.song, settings.values.song)
