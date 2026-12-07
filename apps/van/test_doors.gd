extends Testing


# A top-hinged flap on a wall at -z opens toward +z; swinging the palm a quarter turn about the hinge opens it 90 deg.
func test_swing_follows_the_palm_about_the_hinge() -> void:
	var hinge := Vector3(2.0, 1.75, -0.53)
	var axis := Doors.axis(Vector3.DOWN, Vector3.BACK)
	assert_near(Doors.swing(hinge, axis, Vector3.DOWN, hinge + Vector3(0, -0.3, 0)), 0.0, 1e-6, "palm at the closed edge")
	assert_near(Doors.swing(hinge, axis, Vector3.DOWN, hinge + Vector3(0.2, 0, 0.3)), PI / 2, 1e-6, "palm straight out from the hinge")
	assert_true(Doors.swing(hinge, axis, Vector3.DOWN, hinge + Vector3(0, -0.3, -0.05)) < 0, "pushing into the carcass is negative")


# A cupboard door on a wall at +z, its piece resized: the pull stays on the room-side face, near the free edge, as it swings.
func test_pull_sits_on_the_door_face_as_it_swings() -> void:
	var furniture := Node3D.new()
	var piece := Node3D.new()
	piece.transform = Transform3D(Basis.from_scale(Vector3(1.5, 1, 1)), Vector3.ZERO)
	furniture.add_child(piece)
	var door := MeshInstance3D.new()
	door.name = "cab_door"
	door.mesh = Pulls.box(Vector3(0.4, 0.6, 0.02))
	door.position = Vector3(1.0, 0.5, 0.5)
	piece.add_child(door)
	var doors := Doors.new(null, null, null, furniture)
	doors.set_pulls("knob", true)
	var d: Dictionary = doors.list[0]
	for angle in [0.0, 0.7, Doors.DOOR_OPEN]:
		d.angle = angle
		doors.pose(d)
		var local: Vector3 = (piece.transform * door.transform).affine_inverse() * d.pull.position
		assert_near(local.z, -0.01, 1e-4, "%s rad: on the room-side face" % angle)
		assert_true(local.x < -0.1 and absf(local.y) < 0.01, "%s rad: near the free edge, mid height: %s" % [angle, local])
	doors.free()
	furniture.free()


# The back of a hand moving into an open door's face pushes it at the hand's speed over its distance from the hinge;
# moving away, or beside the door, does nothing.
func test_a_hand_pushes_a_door_it_touches() -> void:
	var h := {"at": Vector3(1.0, 0.5, 0.0), "axis": Vector3.UP, "closed": Vector3(-1, 0, 0), "reach": 0.4, "half": 0.3}
	var face := Vector3(1.0, 0.5, 0.0) + Vector3(-1, 0, 0).rotated(Vector3.UP, 1.0) * 0.3
	var opening := Vector3.UP.cross(Vector3(-1, 0, 0).rotated(Vector3.UP, 1.0))
	var cases := [
		[face + opening * 0.02, -opening * 0.6, -2.0, "from outside, shutting it"],
		[face - opening * 0.02, opening * 0.6, 2.0, "from inside, opening it"],
		[face + opening * 0.02, opening * 0.6, 0.0, "moving away"],
		[face + opening * 0.2, -opening * 0.6, 0.0, "not touching"],
		[face + Vector3.UP * 0.5, -opening * 0.6, 0.0, "above the door"],
	]
	for c in cases:
		assert_near(Doors.pushed(h, 1.0, c[0], c[1]), c[2], 1e-4, c[3])


# The CAD's cab shelf faces the living space with its back panel: that becomes two top-hinged flaps opening rearward.
func test_cab_shelf_opens_rearward() -> void:
	var cad := Fitout.read(3.317)
	var doors := Doors.new(null, null, null, cad.scene)
	var flaps := doors.list.filter(func(d: Dictionary) -> bool: return d.mesh.name.begins_with("cab_shelf"))
	assert_true(flaps.size() == 2, "two flaps: %s" % [flaps.map(func(d: Dictionary) -> String: return d.mesh.name)])
	for d: Dictionary in flaps:
		var h := doors.hinge_of(d)
		assert_true(h.out.is_equal_approx(Vector3.RIGHT), "opens rearward: %s" % h.out)
		assert_near(h.at.x, 0.0, 0.002, "hinged on the back face")
		assert_true(d.kind == "flap", d.kind)
	doors.free()
	cad.scene.free()


# The toilet pull-out slides straight out into the aisle by its travel, its pull on its front.
func test_toilet_drawer_slides_into_the_aisle() -> void:
	var cad := Fitout.read(3.317)
	var doors := Doors.new(null, null, null, cad.scene)
	doors.set_pulls("bar", true)
	var drawers := doors.list.filter(func(d: Dictionary) -> bool: return d.kind == "drawer")
	assert_true(drawers.size() == 1, "one drawer: %s" % drawers.size())
	var d: Dictionary = drawers[0]
	var closed: Vector3 = d.mesh.position
	for q in [0.0, 0.3, d.max]:
		d.angle = q
		doors.pose(d)
		assert_true((d.mesh.position - closed).is_equal_approx(Vector3(0, 0, q)), "%s out: moved %s" % [q, d.mesh.position - closed])
		assert_near(d.pull.position.z, -0.228 + q, 0.02, "%s out: pull on the front" % q)
	assert_true(d.max > 0.4 and d.max < 0.6, "travel about the drawer's depth: %s" % d.max)
	doors.free()
	cad.scene.free()
