extends Testing

const RIG := preload("res://common/rig.tscn")
const DT := 1.0 / 60.0


func make() -> Dictionary:
	var rig: Node3D = RIG.instantiate()
	# Not in a tree, so the scene's @onready hands are unresolved.
	rig.left = XRController3D.new()
	rig.left.tracker = &"left_hand"
	rig.right = XRController3D.new()
	rig.right.tracker = &"right_hand"
	rig.puppet.mode = Puppet.Mode.PUPPET
	var hands := Hands.new(rig)
	var events := []
	hands.grab.connect(func(side: String, closed: bool) -> void: events.append([side, closed]))
	return {"rig": rig, "hands": hands, "events": events}


func run(c: Dictionary, seconds: float) -> void:
	for i in int(seconds / DT):
		c.rig.puppet.step(DT)
		c.hands.step(DT)


func dispose(c: Dictionary) -> void:
	c.hands.free()
	c.rig.left.free()
	c.rig.right.free()
	c.rig.free()


func test_trigger_press_and_release_emit_grab_once() -> void:
	var c := make()
	c.rig.puppet.press("right", "trigger_click", 0.1, 0.3)
	run(c, 1.0)
	assert_true(c.events == [["right", true], ["right", false]], "events %s" % [c.events])
	assert_true(c.hands.last.side == "right" and not c.hands.last.closed, "last records the release")
	dispose(c)


func test_curl_follows_trigger_axis_smoothed() -> void:
	var c := make()
	run(c, 0.1)
	assert_near(c.hands.curl("right"), 0.0, 0.01, "open at rest")
	c.rig.puppet.press("right", "trigger_click", 0.0, 10.0)
	c.rig.puppet.step(DT)
	c.hands.step(DT)
	var early: float = c.hands.curl("right")
	assert_true(early > 0.0 and early < 0.9, "smoothed, not a jump: %s" % early)
	run(c, 1.0)
	assert_near(c.hands.curl("right"), 1.0, 0.02, "fist")
	assert_near(c.hands.curl("left"), 0.0, 0.01, "other hand open")
	c.hands.held = 0.75
	run(c, 1.0)
	assert_near(c.hands.curl("left"), 0.75, 0.02, "an app's held grip (a paddle shaft) closes the hand at rest")
	assert_near(c.hands.curl("right"), 1.0, 0.02, "the trigger still makes a fist")
	dispose(c)


func test_rig_boxes_hidden() -> void:
	var rig: Node3D = RIG.instantiate()
	rig.left = XRController3D.new()
	rig.right = XRController3D.new()
	var box := MeshInstance3D.new()
	box.name = "Mesh"
	rig.left.add_child(box)
	var hands := Hands.new(rig)
	assert_true(not box.visible, "blue box hidden")
	hands.free()
	rig.left.free()
	rig.right.free()
	rig.free()


# A trigger pulled at the HUD clicks the HUD; the app must not also see a grab, nor its release.
func test_gate_swallows_grab_and_its_release() -> void:
	var c := make()
	c.hands.gate = func(side: String) -> bool: return side == "right"
	c.rig.puppet.press("right", "trigger_click", 0.1, 0.3)
	c.rig.puppet.press("left", "trigger_click", 0.1, 0.3)
	run(c, 1.0)
	assert_true(c.events == [["left", true], ["left", false]], "only the ungated hand grabs: %s" % [c.events])
	dispose(c)


# The thumb is on the inside of the hand holding the wand (+x for a left hand), whichever wand that is.
func test_thumbs_follow_the_hand_a_wand_is_in() -> void:
	var c := make()
	var thumb_x := func(side: String) -> float: return c.hands.state[side].model.get_child(5).position.x
	assert_true(thumb_x.call("left") > 0.0 and thumb_x.call("right") < 0.0, "wands in their named hands")
	c.hands.hold(true)
	assert_true(thumb_x.call("left") < 0.0 and thumb_x.call("right") > 0.0, "left wand in the right hand")
	c.hands.hold(false)
	assert_true(thumb_x.call("left") > 0.0 and thumb_x.call("right") < 0.0, "back again")
	dispose(c)


# While the HUD has a trigger (pointing at the panel), the app doesn't see it; the HUD reads it raw.
func test_a_trigger_at_the_hud_is_not_the_apps() -> void:
	var c := make()
	c.rig.captured = func(side: String) -> bool: return side == "right"
	c.rig.puppet.press("right", "trigger_click", 0.0, 1.0)
	c.rig.puppet.press("left", "trigger_click", 0.0, 1.0)
	run(c, 0.2)
	assert_true(not c.rig.pressed(c.rig.right, "trigger_click") and c.rig.axis(c.rig.right, "trigger") == 0.0, "captured: the app sees nothing")
	assert_true(c.rig.pressed(c.rig.right, "trigger_click", true), "the HUD sees it")
	assert_true(c.rig.pressed(c.rig.left, "trigger_click"), "the other hand is the app's")
	dispose(c)
