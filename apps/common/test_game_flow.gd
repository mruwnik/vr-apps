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
	assert_true(flow.state == "idle" and flow.prompt.visible and "pull both triggers to play" in flow.prompt.text, "idle prompt: %s" % flow.prompt.text)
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


func test_hud_open_blocks_the_gesture() -> void:
	var flow := make()
	var open := [true]
	flow.blocked = func() -> bool: return open[0]
	hold_both(flow, 0.0, 1.0)
	run(flow, 1.0)
	assert_true(flow.state == "idle", "triggers at the HUD don't start")
	open[0] = false
	hold_both(flow, 0.1, 1.0)
	run(flow, 1.0)
	assert_true(flow.state == "playing", "closed: they do")
	dispose(flow)


# The shared "game" action: start and stop from the page or HUD, reported in status.
func test_game_action_starts_and_stops() -> void:
	var flow := make()
	var events := []
	flow.started.connect(func() -> void: events.append("started"))
	flow.stopped.connect(func() -> void: events.append("stopped"))
	assert_true(flow.act("game", "start") and flow.state == "playing", "start")
	assert_true(flow.act("game", "start") and events == ["started"], "start while playing is a no-op")
	assert_true(flow.act("game", "stop") and flow.state == "idle" and events == ["started", "stopped"], "stop: %s" % [events])
	assert_true(not flow.act("game", "lob") and not flow.act("song", "start"), "other keys and options are the app's")
	assert_true(GameFlow.action().options == ["start", "stop"] and GameFlow.action(["lob"]).options == ["start", "stop", "lob"], "schema entry")
	assert_true(flow.status() == {"game": "idle"}, "status %s" % [flow.status()])
	dispose(flow)
