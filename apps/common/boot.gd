extends Node3D

# What the headset shows while an app loads: run.sh starts XR apps here with the app's scene after `++`. The session
# starts on this light scene, a "loading <app>" card fades in, and the app's scene loads in the background; while the
# app's _ready blocks, the runtime keeps showing the card's last frame.

const FADE_S := 0.15
# Frames with the card fully shown before the app's scene replaces this one, so the runtime has it to hold.
const SHOWN_FRAMES := 2

var path := ""
var card := Label3D.new()
var xr: XRInterface
var shown := 0


static func app_name(scene_path: String) -> String:
	var id := scene_path.get_file().get_basename()
	var info = JSON.parse_string(FileAccess.get_file_as_string(scene_path.get_base_dir().path_join("app.json")))
	return info.get("name", id) if info is Dictionary else id


func _ready() -> void:
	path = OS.get_cmdline_user_args()[0]
	ResourceLoader.load_threaded_request(path)
	xr = XRServer.find_interface("OpenXR")
	if xr != null and xr.initialize():
		get_viewport().use_xr = true
		for state in ["session_begun", "session_synchronized", "session_visible", "session_focussed"]:
			xr.connect(state, func() -> void: Engine.set_meta("openxr_session", state.trim_prefix("session_")))
	else:
		xr = null
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.BLACK
	var world := WorldEnvironment.new()
	world.environment = env
	add_child(world)
	var origin := XROrigin3D.new()
	var camera := XRCamera3D.new()
	origin.add_child(camera)
	add_child(origin)
	card.text = "loading %s" % app_name(path)
	card.font_size = 64
	card.pixel_size = 0.002
	card.modulate.a = 0.0
	card.position = Vector3(0, 0, -1.5)
	camera.add_child(card)
	create_tween().tween_property(card, "modulate:a", 1.0, FADE_S)


func _process(_delta: float) -> void:
	if xr != null and (Engine.get_meta("openxr_session", "") != "focussed" or card.modulate.a < 1.0):
		return
	shown += 1
	if shown < SHOWN_FRAMES or ResourceLoader.load_threaded_get_status(path) != ResourceLoader.THREAD_LOAD_LOADED:
		return
	set_process(false)
	get_tree().change_scene_to_packed(ResourceLoader.load_threaded_get(path))
