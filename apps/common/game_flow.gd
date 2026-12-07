class_name GameFlow
extends Node3D

# The start convention every game shares (README "Start and restart"): idle -> playing -> over -> playing, idle again
# on stop. While not playing a prompt floats in front of the wearer and both triggers held HOLD seconds start; the page
# and HUD start and stop through the "game" action. The app connects `started`/`stopped` and calls finish() at game over.
# While the HUD is open the app is paused (App.pause_for "hud"); closing it mid-game counts in (reason "count").
signal started
signal stopped
# `quiet` changed: an app hides its own start cues (siege's practice bomb) while on.
signal quiet_changed(on: bool)

const HOLD := 0.6
const DISTANCE := 1.6
const FONT := 64
const COUNT_SCALE := 3
const BELOW_EYE := 0.1
# Paused, the prompt sits above the HUD panel (which is below the eyes) instead of behind it.
const PAUSED_ABOVE_EYE := 0.5
# The prompt stays put until it is this far off the head's heading, so it doesn't swim with every glance.
const FOLLOW_DEG := 35.0
# ...or this far above or below eye height (the head is often tracked at the floor for the first frames), or nearer or
# further than DISTANCE (the rig carries the wearer: a boat reset, a top-out walk).
const FOLLOW_M := 0.3
# Play resumes from the HUD after this many beats, counted down on the prompt.
const COUNT_BEATS := 3

var rig: Node3D
var verb: String
# False where both triggers are the play itself (icefall's axes): the app calls start() on its own gesture and sets
# `how` to name it.
var by_triggers := true
var how := "hold both triggers to"
var state := "idle"
var result := ""
var held := 0.0
# A pull still held from the game that just ended starts nothing: both triggers must be let go first.
var armed := false
# True while the triggers belong to something else (App sets it to "the HUD is open").
var blocked: Callable = func() -> bool: return false
# App.pause_for: the count-in after the HUD closes is a reason to stay paused (App pauses for the HUD itself).
var pause: Callable = func(_reason: String, _on: bool) -> bool: return false
var shown_paused := false
var count_paused := false
var played := false
# App sets it to close the HUD: play starts in front of the wearer, not behind the panel.
var close_hud: Callable = func() -> void: pass
# Rhythm games set it from the song's tempo so the count-in lands on the beat.
var beat_s := 0.6
# Rhythm games count the start in too, so the first target doesn't land while the hands are still on the triggers.
var count_start := false
var count_in := 0.0
# Sfx.play from App: heard cues for starts, count-ins and ends.
var cue: Callable = func(_c: String) -> bool: return false
var counted := 0
var go_pending := false
var was_blocked := false
# A circuit's break or end card: no prompt, and the triggers start nothing.
var quiet := false:
	set(on):
		if on == quiet:
			return
		quiet = on
		show_prompt()
		quiet_changed.emit(on)
# Dark, so the prompt reads over a bright drum skin or sky.
var plate := HowToCard.plate()
var prompt := Label3D.new()
# A last line under the ask between games (SongPicker's song).
var footer := ""


# `verb` finishes "hold both triggers to ...": "play", "start the round".
func _init(p_rig: Node3D, p_verb := "play") -> void:
	rig = p_rig
	verb = p_verb
	prompt.pixel_size = 0.002
	prompt.font_size = FONT
	prompt.outline_size = 12
	prompt.modulate = Color(1.0, 0.95, 0.8)
	prompt.outline_modulate = Color(0.04, 0.05, 0.06)
	prompt.no_depth_test = true
	prompt.render_priority = 10
	# Grows upward from its spot, so a line hung under it stays clear of the plate.
	prompt.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	add_child(prompt)
	var m := plate.material_override as StandardMaterial3D
	m.no_depth_test = true
	m.render_priority = 9
	plate.position.z = -0.01
	prompt.add_child(plate)
	show_prompt()


# In an app's _ready after declare: the flow under the app, the gesture off while the HUD is open.
static func adopt(app: Node3D, p_verb := "play") -> GameFlow:
	var flow := GameFlow.new(app.rig, p_verb)
	flow.blocked = func() -> bool: return app.hud.visible
	flow.pause = app.pause_for
	flow.close_hud = app.hud.close
	flow.cue = app.sfx.play
	# Once a game has started, the wands are for playing it: results are chosen with chops and punches too.
	app.rig.hints.busy = func() -> bool: return flow.played
	flow.process_mode = Node.PROCESS_MODE_ALWAYS
	app.add_child(flow)
	if app.workout:
		app.workout.game = flow
	return flow


# The schema entry; action() adds the app's own options after start, restart and stop.
const ACTION := {"key": "game", "type": "action", "options": ["start", "restart", "stop"], "names": {"stop": "stop game"},
		"label": "game"}


static func action(extra: Array = []) -> Dictionary:
	return ACTION.merged({"options": ACTION.options + extra}, true)


# For App.act: true when it was one of ACTION's.
func act(key: String, value: String) -> bool:
	if key != "game" or value not in ACTION.options:
		return false
	if value != "start":
		stop()
	if value != "stop":
		start()
	return true


func start() -> void:
	if state == "playing":
		return
	state = "playing"
	played = true
	go_pending = true
	result = ""
	count_paused = count_start
	pause.call("count", count_paused)
	started.emit()
	# After started: the app sets beat_s from the song it starts.
	count_in = COUNT_BEATS * beat_s if count_start else 0.0
	show_prompt()
	close_hud.call()


# Game over: `text` (a score, "you fell") heads the prompt; `sound` is the cue heard ("success" for a new best).
func finish(text := "", sound := "down") -> void:
	state = "over"
	result = text
	cue.call(sound)
	armed = false
	show_prompt()


# A circuit step's start: the game (re)starts held for the count-in; the seconds until play.
func count_in_start() -> float:
	if state == "playing":
		stop()
	start()
	count_in = COUNT_BEATS * beat_s
	return count_in


func stop() -> void:
	state = "idle"
	result = ""
	armed = false
	show_prompt()
	stopped.emit()


func status() -> Dictionary:
	return {"game": state}


# A game in play with the HUD open waits for it, and for the count-in after it closes.
func pausing() -> bool:
	return state == "playing" and (blocked.call() or count_in > 0.0)


func show_prompt() -> void:
	prompt.visible = (state != "playing" or pausing()) and not quiet
	# The count-in's digit is seen at the edge of the eye, which is on the targets.
	prompt.font_size = FONT * COUNT_SCALE if pausing() and count_in > 0.0 else FONT
	if pausing():
		prompt.text = str(ceili(count_in / beat_s)) if count_in > 0.0 else "paused: menu closes the panel and plays on"
		plate.position.y = HowToCard.fit(plate, prompt).y / 2.0 - HowToCard.MARGIN
		return
	var ask := "%s %s%s" % [how, verb, " again" if state == "over" else ""]
	prompt.text = "\n".join([result, ask, footer].filter(func(l: String) -> bool: return l != ""))
	plate.position.y = HowToCard.fit(plate, prompt).y / 2.0 - HowToCard.MARGIN


func _process(delta: float) -> void:
	var was := shown_paused
	step(delta)
	if shown_paused != was:
		follow(rig.camera.global_transform, true)
	if prompt.visible:
		follow(rig.camera.global_transform)


func step(delta: float) -> void:
	var b: bool = state == "playing" and blocked.call()
	if was_blocked and not b and state == "playing":
		count_in = COUNT_BEATS * beat_s
	was_blocked = b
	var counting := count_in > 0.0
	count_in = maxf(count_in - delta, 0.0) if state == "playing" and not b else 0.0
	var beat := ceili(count_in / beat_s) if count_in > 0.0 else 0
	if beat != counted and beat > 0:
		cue.call("tick")
		go_pending = go_pending or state == "playing"
	counted = beat
	if go_pending and count_in <= 0.0 and state == "playing":
		go_pending = false
		cue.call("go")
	if count_paused != (count_in > 0.0):
		count_paused = count_in > 0.0
		pause.call("count", count_paused)
	if shown_paused != pausing():
		shown_paused = pausing()
		show_prompt()
	elif counting:
		show_prompt()
	if state == "playing" or not by_triggers or quiet:
		return
	var both: bool = rig.pressed(rig.left, "trigger_click") and rig.pressed(rig.right, "trigger_click") and not blocked.call()
	armed = armed or not (rig.pressed(rig.left, "trigger_click") or rig.pressed(rig.right, "trigger_click"))
	held = held + delta if both and armed else 0.0
	if held >= HOLD:
		held = 0.0
		start()


func follow(head: Transform3D, now := false) -> void:
	prompt.global_transform = placed(head, prompt.global_transform, now, state == "playing" and blocked.call())


# Where the prompt goes for this head: DISTANCE ahead at eye height facing it, unless `at` is still close to that.
static func placed(head: Transform3D, at: Transform3D, now: bool, paused: bool) -> Transform3D:
	var forward := -head.basis.z
	forward.y = 0.0
	if forward.length() < 0.01:
		return at
	forward = forward.normalized()
	var y := head.origin.y + (PAUSED_ABOVE_EYE if paused else -BELOW_EYE)
	var to := at.origin - head.origin
	to.y = 0.0
	var off_deg := rad_to_deg(forward.angle_to(to.normalized())) if to.length() > 0.1 else 180.0
	if not now and off_deg < FOLLOW_DEG and absf(at.origin.y - y) < FOLLOW_M and absf(to.length() - DISTANCE) < FOLLOW_M:
		return at
	return Transform3D(Basis.looking_at(forward), head.origin + forward * DISTANCE + Vector3.UP * (y - head.origin.y))
