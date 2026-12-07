class_name GameFlow
extends Node3D

# The start convention every game shares (README "Start and restart"): idle -> playing -> over -> playing, idle again
# on stop. While not playing a prompt floats in front of the wearer and both triggers held HOLD seconds start; the page
# and HUD start and stop through the "game" action. The app connects `started`/`stopped` and calls finish() at game over.
signal started
signal stopped

const HOLD := 0.6
const DISTANCE := 1.6
const BELOW_EYE := 0.25
# The prompt stays put until it is this far off the head's heading, so it doesn't swim with every glance.
const FOLLOW_DEG := 35.0

var rig: Node3D
var verb: String
var state := "idle"
var result := ""
var held := 0.0
# A pull still held from the game that just ended starts nothing: both triggers must be let go first.
var armed := false
# True while the triggers belong to something else (App sets it to "the HUD is open").
var blocked: Callable = func() -> bool: return false
var prompt := Label3D.new()


# `verb` finishes "pull both triggers to ...": "play", "start the round".
func _init(p_rig: Node3D, p_verb := "play") -> void:
	rig = p_rig
	verb = p_verb
	prompt.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	prompt.pixel_size = 0.0015
	prompt.font_size = 64
	prompt.outline_size = 20
	prompt.modulate = Color(1.0, 0.95, 0.8)
	prompt.outline_modulate = Color(0.08, 0.07, 0.2)
	prompt.no_depth_test = true
	prompt.render_priority = 10
	add_child(prompt)
	show_prompt()


# In an app's _ready after declare: the flow under the app, the gesture off while the HUD is open.
static func adopt(app: Node3D, p_verb := "play") -> GameFlow:
	var flow := GameFlow.new(app.rig, p_verb)
	flow.blocked = func() -> bool: return app.hud.visible
	app.add_child(flow)
	return flow


# The schema entry; action() adds the app's own options after start and stop.
const ACTION := {"key": "game", "type": "action", "options": ["start", "stop"], "label": "game"}


static func action(extra: Array = []) -> Dictionary:
	return ACTION.merged({"options": ACTION.options + extra}, true)


# For App.act: true when it was a start or stop.
func act(key: String, value: String) -> bool:
	if key != "game" or value not in ["start", "stop"]:
		return false
	if value == "start":
		start()
	else:
		stop()
	return true


func start() -> void:
	if state == "playing":
		return
	state = "playing"
	result = ""
	show_prompt()
	started.emit()


# Game over: `text` (a score, "you fell") heads the prompt.
func finish(text := "") -> void:
	state = "over"
	result = text
	armed = false
	show_prompt()


func stop() -> void:
	state = "idle"
	result = ""
	armed = false
	show_prompt()
	stopped.emit()


func status() -> Dictionary:
	return {"game": state}


func show_prompt() -> void:
	prompt.visible = state != "playing"
	var ask := "pull both triggers to %s%s" % [verb, " again" if state == "over" else ""]
	prompt.text = ask if result == "" else "%s\n%s" % [result, ask]


func _process(delta: float) -> void:
	step(delta)
	if prompt.visible and is_inside_tree():
		follow(rig.camera.global_transform)


func step(delta: float) -> void:
	if state == "playing":
		return
	var both: bool = rig.pressed(rig.left, "trigger_click") and rig.pressed(rig.right, "trigger_click") and not blocked.call()
	armed = armed or not (rig.pressed(rig.left, "trigger_click") or rig.pressed(rig.right, "trigger_click"))
	held = held + delta if both and armed else 0.0
	if held >= HOLD:
		held = 0.0
		start()


func follow(head: Transform3D) -> void:
	var forward := -head.basis.z
	forward.y = 0.0
	if forward.length() < 0.01:
		return
	forward = forward.normalized()
	var to := prompt.global_position - head.origin
	to.y = 0.0
	if to.length() > 0.1 and rad_to_deg(forward.angle_to(to.normalized())) < FOLLOW_DEG:
		return
	prompt.global_position = head.origin + forward * DISTANCE + Vector3.DOWN * BELOW_EYE
