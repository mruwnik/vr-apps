extends Testing


class Taker:
	var took := []
	var released := []

	func grab(side: String) -> bool:
		took.append(side)
		return true

	func release(side: String) -> void:
		released.append(side)


# A grab goes only to the current mode's grabbers, and its release to the one that took it, even after a mode switch.
func test_grab_goes_to_the_current_modes_grabbers() -> void:
	var knobs := Taker.new()
	var door := Taker.new()
	var g := Grabbers.new()
	g.add("edit", knobs)
	g.add("use", door)
	for mode in ["edit", "use"]:
		g.mode = mode
		g.on_grab(mode, true)
		g.on_grab(mode, false)
	assert_true(knobs.took == ["edit"] and door.took == ["use"], "%s %s" % [knobs.took, door.took])
	g.on_grab("left", true)
	g.mode = "edit"
	g.on_grab("left", false)
	assert_true(door.released == ["use", "left"], "release follows the grab: %s" % [door.released])
