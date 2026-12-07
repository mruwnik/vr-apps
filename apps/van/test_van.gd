extends Testing

const Van := preload("res://van/van.gd")


# Door holes are cut per profile strip, so each door head must be a profile vertex on the interpolated wall.
func test_cross_section_has_door_heads() -> void:
	var shell: Dictionary = Vehicles.read(Vehicles.DEFAULT)
	var pts: Array[Vector2] = Van.cross_section(shell)
	for head in [shell.sliding_door.head_height, shell.rear_doors.opening_height]:
		var i := pts.find_custom(func(p: Vector2) -> bool: return is_equal_approx(p.x, head))
		assert_true(i > 0, "door head %s is a profile vertex" % head)
		assert_true(pts[i - 1].y >= pts[i].y and pts[i].y >= pts[i + 1].y, "head %s half width lies between its neighbours" % head)
	assert_true(pts.size() == shell.cross_section.size() + 3, "door heads and cab roof added")


# Built right-hand drive; the layout mirrors the whole interior across the centreline.
func test_layout_puts_the_driver_opposite_the_sliding_door() -> void:
	for layout in Van.LAYOUTS:
		var m: float = Van.LAYOUTS[layout]
		assert_true(Van.side_of(Van.WHEEL_Z * m) != Van.side_of(Van.SLIDING_DOOR_Z * m), "%s: wheel and sliding door on opposite sides" % layout)
	assert_true(Van.side_of(Van.WHEEL_Z * Van.LAYOUTS["left-hand drive"]) == "left", "left-hand drive has the wheel on the left")
	assert_true(Van.side_of(Van.WHEEL_Z * Van.LAYOUTS["right-hand drive"]) == "right", "right-hand drive has the wheel on the right")


# The left pad moves the wearer one step the way its press points, relative to where the head faces, level.
func test_pad_step_follows_the_head() -> void:
	var facing_rear := Basis(Vector3.UP, -PI / 2).rotated(Vector3.RIGHT.rotated(Vector3.UP, -PI / 2), -0.4)
	var cases := [[Vector2(0.1, 0.9), Vector3(0.2, 0, 0)], [Vector2(0.1, -0.9), Vector3(-0.2, 0, 0)],
			[Vector2(0.8, 0.3), Vector3(0, 0, 0.2)], [Vector2(-0.8, 0.3), Vector3(0, 0, -0.2)]]
	for c in cases:
		var d: Vector3 = Van.pad_step(c[0], facing_rear, 0.2)
		assert_true(d.distance_to(c[1]) < 1e-5, "pad %s -> %s, got %s" % [c[0], c[1], d])
	assert_true(Van.pad_step(Vector2(0, 1), Basis(), 0.0).length() == 0.0, "step 0 is glide, no jump")


# The wearer's presses (app.log): all on the wand Monado calls right, pad clicked again and again, up and to the sides.
# Every click must step, whichever wand.
func test_repeated_pad_clicks_keep_stepping() -> void:
	var van: Node3D = Van.new()
	var rig: Node3D = load("res://common/rig.tscn").instantiate()
	rig.origin = XROrigin3D.new()
	rig.camera = XRCamera3D.new()
	rig.camera.transform.basis = Basis(Vector3.UP, -PI / 2)
	rig.origin.add_child(rig.camera)
	van.rig = rig
	van.board = Label3D.new()
	van.shell = Vehicles.read(Vehicles.DEFAULT)
	var profile: Array[Vector2] = [Vector2(0, 0.8), Vector2(1.9, 0.8)]
	van.profile = profile
	van.settings = Settings.new([{"key": "slide_step", "type": "float", "min": 0.0, "max": 1.0, "default": 0.2}], "")
	for pad in [Vector2(0, 0.9), Vector2(0.1, 0.8), Vector2(0, 0.7), Vector2(0.9, 0), Vector2(-0.9, 0.1)]:
		van.press_pad(pad)
	assert_true(rig.origin.position.distance_to(Vector3(0.6, 0, 0)) < 1e-5, "three steps toward the rear, one right and back left: %s" % rig.origin.position)
	van.press_pad(Vector2(0.9, 0))
	assert_true(rig.origin.position.distance_to(Vector3(0.6, 0, 0.2)) < 1e-5, "sideways: %s" % rig.origin.position)
	for n in [van.board, rig.camera, rig.origin, rig, van]:
		n.free()


# The board lists what doesn't fit, biggest first, so the wearer sees it without the page; a long list is cut.
func test_board_lists_problems() -> void:
	assert_true(Van.problem_text([]) == "no clashes", Van.problem_text([]))
	var many := ["a 0.10 m into the roof", "b / c 0.30 m", "sliding door blocked: d by 0.05 m"]
	assert_true(Van.problem_text(many, 2) == "3 clashes:\nb / c 0.30 m\na 0.10 m into the roof\n+1 more", Van.problem_text(many, 2))
