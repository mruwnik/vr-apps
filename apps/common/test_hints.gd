extends Testing

const RIG := preload("res://common/rig.tscn")
const SAVE := "user://test_hints.json"


func make() -> Hints:
	var rig: Node3D = RIG.instantiate()
	rig.left = XRController3D.new()
	rig.right = XRController3D.new()
	rig.room = {"floor": []}
	return Hints.new(rig, SAVE)


func dispose(h: Hints) -> void:
	for n in [h.rig.left, h.rig.right, h.rig, h]:
		n.free()


func shown(h: Hints) -> Array:
	return [h.labels.left.visible, h.labels.right.visible]


# The wand labels show for the first sessions, go once menu has been found, and come back after a long idle.
func test_wand_labels_for_the_first_sessions_and_after_idle() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	for i in Hints.SESSIONS:
		var h := make()
		h.step(0.1)
		assert_true(shown(h) == [true, true] and "menu" in h.labels.left.text, "session %d shows: %s" % [i + 1, h.labels.left.text])
		dispose(h)
	var h := make()
	h.step(0.1)
	assert_true(shown(h) == [false, false], "later sessions don't")
	h.step(Hints.IDLE_S)
	assert_true(shown(h) == [true, true], "after a long idle they do")
	h.on_button("trigger_click")
	h.step(0.1)
	assert_true(shown(h) == [true, true], "other buttons leave them up")
	h.on_button("menu")
	h.step(0.1)
	assert_true(shown(h) == [false, false], "menu found: gone")
	dispose(h)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))


# What a long press did is said at that hand for a moment.
func test_flash_names_what_happened_at_the_hand() -> void:
	var h := make()
	h.step(0.1)
	h.on_button("menu")
	h.flash(h.rig.right, "recentered")
	h.step(0.1)
	assert_true(shown(h) == [false, true] and h.labels.right.text == "recentered", "right says it: %s" % h.labels.right.text)
	h.step(Hints.FLASH_S)
	assert_true(shown(h) == [false, false], "then goes")
	dispose(h)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))


# Without a room file the labels point to Room setup, except in Room setup itself.
func test_no_room_nudges_to_room_setup() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	var h := make()
	h.step(0.1)
	assert_true("Room setup" not in h.labels.left.text, "a room: no nudge")
	h.rig.room = {}
	h.step(0.1)
	assert_true("Room setup" in h.labels.left.text, "no room: nudge")
	h.nudge_room = false
	h.step(0.1)
	assert_true("Room setup" not in h.labels.left.text, "room app: no nudge")
	dispose(h)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))


# Games played with fists or paddles press no buttons: a game in play is not idle, and its wands stay clear.
func test_no_hints_over_a_game_in_play() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	var h := make()
	var playing := [true]
	h.busy = func() -> bool: return playing[0]
	h.step(Hints.IDLE_S * 2.0)
	assert_true(shown(h) == [false, false], "first session, mid-round: clear")
	h.flash(h.rig.right, "recentered")
	h.step(0.1)
	assert_true(shown(h) == [false, true], "a long press is still said")
	playing[0] = false
	h.step(Hints.FLASH_S)
	assert_true(shown(h) == [true, true], "between games the first sessions' hints are back")
	h.on_button("menu")
	playing[0] = true
	h.step(Hints.IDLE_S * 2.0)
	playing[0] = false
	h.step(1.0)
	assert_true(shown(h) == [false, false], "a round is not idle time")
	dispose(h)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
