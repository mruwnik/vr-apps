class_name SongPicker
extends Node

# Between songs a pad click or stick flick left/right changes the song, up/down the difficulty, without the HUD. Its
# line is the start prompt's last (GameFlow.footer), so it shows where the wearer is already looking, on its plate.

var settings: Settings
var flow: GameFlow


func _init(p_settings: Settings, p_flow: GameFlow) -> void:
	settings = p_settings
	flow = p_flow
	settings.changed.connect(show_song)
	show_song()


# In an app's _ready after GameFlow.adopt: the picker under the flow, listening to the rig's flicks.
static func adopt(app: Node3D, p_flow: GameFlow) -> SongPicker:
	var picker := SongPicker.new(app.settings, p_flow)
	p_flow.add_child(picker)
	app.rig.step.connect(picker.flicked)
	return picker


static func next(songs: Array, current: String, dir: int) -> String:
	var i := songs.find(current)
	return songs[0] if i < 0 else songs[posmod(i + dir, songs.size())]


func flicked(_hand: XRController3D, dir: Vector2) -> void:
	if flow.state == "playing":
		return
	if dir.x != 0.0:
		settings.change({"song": next(settings.entry("song").options, settings.values.song, signi(roundi(dir.x)))})
		return
	var levels: Array = settings.entry("difficulty").options
	var at := clampi(levels.find(settings.values.difficulty) + signi(roundi(dir.y)), 0, levels.size() - 1)
	settings.change({"difficulty": levels[at]})


func show_song() -> void:
	flow.footer = "◀ %s ▶   ▲ %s ▼" % [SongMaps.shown(settings), settings.values.difficulty]
	flow.show_prompt()
