extends Testing

const RIG := preload("res://common/rig.tscn")
const DT := 1.0 / 60.0


func make() -> GameFlow:
	var rig: Node3D = RIG.instantiate()
	rig.left = XRController3D.new()
	rig.left.tracker = &"left_hand"
	rig.right = XRController3D.new()
	rig.right.tracker = &"right_hand"
	rig.camera = XRCamera3D.new()
	rig.puppet.mode = Puppet.Mode.PUPPET
	return GameFlow.new(rig, "play")


func run(flow: GameFlow, seconds: float) -> void:
	for i in int(seconds / DT):
		flow.rig.puppet.step(DT)
		flow.step(DT)


func hold_both(flow: GameFlow, at_s: float, hold_s: float) -> void:
	for side in ["left", "right"]:
		flow.rig.puppet.press(side, "trigger_click", flow.rig.puppet.time + at_s, hold_s)


func dispose(flow: GameFlow) -> void:
	for n in [flow.rig.left, flow.rig.right, flow.rig.camera, flow.rig, flow]:
		n.free()


# Both triggers held starts from idle and again after game over; one trigger, a short pull or a pull still held from
# the game that just ended don't.
func test_both_triggers_held_start_a_game() -> void:
	var flow := make()
	var starts := []
	flow.started.connect(func() -> void: starts.append(flow.rig.puppet.time))
	assert_true(flow.state == "idle" and flow.prompt.visible and "hold both triggers to play" in flow.prompt.text, "idle prompt: %s" % flow.prompt.text)
	flow.rig.puppet.press("right", "trigger_click", 0.0, 2.0)
	run(flow, 2.1)
	hold_both(flow, 0.0, GameFlow.HOLD * 0.5)
	run(flow, 1.0)
	assert_true(starts.is_empty(), "one trigger or a short pull of both: no start")
	hold_both(flow, 0.0, 3.0)
	run(flow, 1.0)
	assert_true(starts.size() == 1 and flow.state == "playing" and not flow.prompt.visible, "held both: started %s" % [starts])
	flow.finish("score 120")
	run(flow, 3.0)
	assert_true(starts.size() == 1, "the pull held across game over doesn't restart")
	assert_true(flow.state == "over" and flow.prompt.visible and "score 120" in flow.prompt.text and "again" in flow.prompt.text, "over prompt: %s" % flow.prompt.text)
	hold_both(flow, 0.1, 1.0)
	run(flow, 1.0)
	assert_true(starts.size() == 2, "a fresh pull of both restarts")
	dispose(flow)


# The open HUD blocks the gesture, and pauses a game in play.
func test_hud_open_blocks_the_gesture_and_pauses_a_game() -> void:
	var flow := make()
	var open := [true]
	flow.blocked = func() -> bool: return open[0]
	hold_both(flow, 0.0, 1.0)
	run(flow, 1.0)
	assert_true(flow.state == "idle", "triggers at the HUD don't start")
	assert_true(not flow.pausing(), "nothing to pause while idle")
	open[0] = false
	hold_both(flow, 0.1, 1.0)
	run(flow, 1.0)
	assert_true(flow.state == "playing", "closed: they do")
	assert_true(not flow.pausing(), "playing, menu closed: running")
	open[0] = true
	run(flow, 1.0)
	assert_true(flow.pausing(), "menu open mid-game: paused")
	open[0] = false
	flow.beat_s = 0.5
	var held := {}
	flow.pause = func(reason: String, on: bool) -> bool:
		held[reason] = on
		return on
	run(flow, 0.1)
	assert_true(held.get("count", false), "the count-in holds the app paused after the HUD's own pause ends")
	assert_true(flow.pausing() and flow.prompt.visible and flow.prompt.text == "3", "closed: a count-in (%s)" % flow.prompt.text)
	run(flow, 1.0)
	assert_true(flow.pausing() and flow.prompt.text == "1", "counting (%s)" % flow.prompt.text)
	run(flow, 0.5)
	assert_true(not flow.pausing() and not flow.prompt.visible and not held.count, "three beats on: playing")
	dispose(flow)


# The shared "game" action: start, restart and stop (quit) from the page or HUD, reported in status; a start closes the
# HUD so play isn't behind it.
func test_game_action_starts_restarts_and_stops() -> void:
	var flow := make()
	var events := []
	flow.started.connect(func() -> void: events.append("started"))
	flow.stopped.connect(func() -> void: events.append("stopped"))
	flow.close_hud = func() -> void: events.append("closed")
	assert_true(not flow.played, "not played yet")
	assert_true(flow.act("game", "start") and flow.state == "playing" and events == ["started", "closed"], "start: %s" % [events])
	assert_true(flow.act("game", "start") and events.size() == 2, "start while playing is a no-op")
	assert_true(flow.act("game", "restart") and flow.state == "playing" and events.slice(2) == ["stopped", "started", "closed"], "restart: %s" % [events])
	assert_true(flow.act("game", "stop") and flow.state == "idle" and events.back() == "stopped", "stop: %s" % [events])
	assert_true(flow.played, "played this session: the wands stay clear of hints")
	assert_true(not flow.act("game", "lob") and not flow.act("song", "start"), "other keys and options are the app's")
	assert_true(GameFlow.action(["lob"]).options == GameFlow.ACTION.options + ["lob"], "schema entry")
	assert_true(flow.status() == {"game": "idle"}, "status %s" % [flow.status()])
	dispose(flow)


# A circuit step starts (or restarts) the game itself, after the same three-beat count-in as the HUD's, held paused.
func test_count_in_start_restarts_after_three_beats() -> void:
	var flow := make()
	flow.beat_s = 0.5
	var events := []
	var held := {}
	flow.started.connect(func() -> void: events.append("started"))
	flow.stopped.connect(func() -> void: events.append("stopped"))
	flow.pause = func(reason: String, on: bool) -> bool:
		held[reason] = on
		return on
	flow.start()
	assert_true(flow.count_in_start() == 1.5, "three beats")
	assert_true(events == ["started", "stopped", "started"], "a game in play restarts: %s" % [events])
	run(flow, 0.1)
	assert_true(held.get("count", false) and flow.prompt.visible and flow.prompt.text == "3", "counting: %s" % flow.prompt.text)
	run(flow, 1.5)
	assert_true(flow.state == "playing" and not held.count and not flow.prompt.visible, "then playing")
	dispose(flow)


# A rhythm game counts its start in like a resume, at the tempo of the song it starts, already paused when it starts it.
func test_count_start_counts_in_before_play() -> void:
	var flow := make()
	flow.count_start = true
	var held := {}
	var paused_at_start := []
	flow.pause = func(reason: String, on: bool) -> bool:
		held[reason] = on
		return on
	flow.started.connect(func() -> void:
		paused_at_start.append(held.get("count", false))
		flow.beat_s = 0.5)
	var ask_size := flow.prompt.font_size
	flow.start()
	run(flow, 0.1)
	assert_true(paused_at_start == [true] and flow.pausing() and flow.prompt.text == "3", "%s %s" % [paused_at_start, flow.prompt.text])
	assert_true(flow.prompt.font_size >= 3 * ask_size, "a digit to see while watching the targets: %d" % flow.prompt.font_size)
	run(flow, 1.5)
	assert_true(flow.state == "playing" and not held.count and not flow.prompt.visible, "then playing")
	flow.stop()
	assert_true(flow.prompt.font_size == ask_size, "the ask at its size again")
	dispose(flow)


# Quiet (a circuit's break, its end card): no prompt, and both triggers start nothing.
func test_quiet_hides_the_prompt_and_the_gesture() -> void:
	var flow := make()
	flow.quiet = true
	assert_true(not flow.prompt.visible, "no prompt")
	hold_both(flow, 0.1, 1.0)
	run(flow, 1.0)
	assert_true(flow.state == "idle", "triggers start nothing")
	flow.quiet = false
	assert_true(flow.prompt.visible, "back")
	dispose(flow)


# Pauses have reasons (the HUD, a circuit's rest): the game waits while any is on, so closing the HUD keeps a rest.
func test_pause_lasts_while_any_reason_holds() -> void:
	var app := App.new()
	assert_true(app.pause_for("rest", true) and app.pause_for("hud", true), "paused")
	assert_true(app.pause_for("hud", false), "HUD closed mid-rest: still paused")
	assert_true(not app.pause_for("rest", false), "rest over: running")
	assert_true(app.hud_shown(true) and not app.hud_shown(false), "any app waits under the HUD")
	app.pause_with_hud = false
	assert_true(not app.hud_shown(true), "one that opts out (a layout tool) runs on")
	app.free()


# The prompt comes to eye height and faces the wearer: a head first tracked at the floor then stood up, or a turn.
func test_prompt_follows_height_and_turns_to_face() -> void:
	var low := GameFlow.placed(Transform3D(Basis(), Vector3.ZERO), Transform3D(), true, false)
	var stood := GameFlow.placed(Transform3D(Basis(), Vector3(0, 1.7, 0)), low, false, false)
	assert_near(stood.origin.y, 1.7 - GameFlow.BELOW_EYE, 0.01, "re-placed at the new eye height")
	assert_true(GameFlow.placed(Transform3D(Basis(), Vector3(0, 1.75, 0)), stood, false, false) == stood, "a small bob leaves it")
	var turned := GameFlow.placed(Transform3D(Basis(Vector3.UP, PI / 2), Vector3(0, 1.7, 0)), stood, false, false)
	assert_near(turned.origin.x, -GameFlow.DISTANCE, 0.01, "moved in front after a turn")
	assert_near(turned.basis.z.dot(Vector3(0, 1.7, 0) - turned.origin), GameFlow.DISTANCE, 0.01, "faces the wearer")


func test_prompt_has_a_plate_behind_its_text() -> void:
	var flow := make()
	flow.finish("score 120")
	assert_true(flow.plate.visible and (flow.plate.mesh as QuadMesh).size.x > 0.5, "plate %s" % (flow.plate.mesh as QuadMesh).size)
	dispose(flow)


# An app whose play needs both triggers (climbing) starts its own way, a swing at a sign, and says so on the prompt.
func test_an_app_can_start_its_own_way() -> void:
	var flow := make()
	flow.by_triggers = false
	flow.how = "swing an axe into the ice to"
	flow.verb = "climb"
	flow.show_prompt()
	hold_both(flow, 0.0, 2.0)
	run(flow, 2.0)
	assert_true(flow.state == "idle" and flow.prompt.text == "swing an axe into the ice to climb", "%s: %s" % [flow.state, flow.prompt.text])
	dispose(flow)


# The rig can carry the wearer off (a boat reset 50 m back, a top-out walk of 1.2 m): the prompt comes along rather
# than staying a speck far off or filling the face.
func test_prompt_follows_the_wearer_moved_by_the_rig() -> void:
	var here := Transform3D(Basis(), Vector3(0, 1.6, 0))
	var at := GameFlow.placed(here, Transform3D(), true, false)
	for moved: Vector3 in [Vector3(0, 0, 50), Vector3(0, 0, -1.2), Vector3(30, 0, -40)]:
		var head := here.translated(moved)
		var to := GameFlow.placed(head, at, false, false).origin - head.origin
		assert_near(Vector2(to.x, to.z).length(), GameFlow.DISTANCE, 0.01, "moved %s: re-placed in front" % moved)
	assert_true(GameFlow.placed(here.translated(Vector3(0.1, 0, 0.1)), at, false, false) == at, "a step leaves it")


# A circuit's break or end card quiets the game: the prompt goes, and apps hear it to hide their own start cues.
func test_quiet_hides_the_prompt_and_tells_the_app() -> void:
	var flow := make()
	var heard := []
	flow.quiet_changed.connect(heard.append)
	flow.quiet = true
	assert_true(not flow.prompt.visible and heard == [true], "quiet: %s" % [heard])
	hold_both(flow, 0.0, 2.0)
	run(flow, 2.0)
	assert_true(flow.state == "idle", "the triggers start nothing")
	flow.quiet = false
	assert_true(flow.prompt.visible and heard == [true, false], "back: %s" % [heard])
	dispose(flow)


# Mid-move the wearer hears the game: go at a start, ticks on the count-in's beats then go, a falling chime at the end.
func test_starts_count_ins_and_ends_are_heard() -> void:
	var flow := make()
	var heard := []
	flow.cue = func(c: String) -> bool:
		heard.append(c)
		return true
	flow.start()
	run(flow, 0.1)
	assert_true(heard == ["go"], "start: %s" % [heard])
	var open := [true]
	flow.blocked = func() -> bool: return open[0]
	run(flow, 0.5)
	open[0] = false
	flow.beat_s = 0.5
	run(flow, 2.0)
	assert_true(heard == ["go", "tick", "tick", "tick", "go"], "HUD closed: %s" % [heard])
	flow.finish("score 3")
	assert_true(heard.back() == "down", "over: %s" % [heard])
	dispose(flow)
