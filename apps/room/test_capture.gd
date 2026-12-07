extends Testing

# Stage floor at -1.6, the wearer's head 1.6 m above it.
const FLOOR := -1.6
const LYING := 0.076
const SQUARE := [Vector2(-1, -1), Vector2(2, -1), Vector2(2, 1), Vector2(-1, 1)]


func at(x: float, y: float, z: float) -> Transform3D:
	return Transform3D(Basis.IDENTITY, Vector3(x, y, z))


func head(yaw := 0.0) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, yaw), Vector3(0.3, 0.0, 0.2))


func click(c: RoomCapture, hand: Transform3D, h := head()) -> String:
	var e := c.press("right", hand, h)
	var r := c.release("right")
	return r if r != "" else e


func touch(c: RoomCapture, x: float, z: float, dy := 0.0) -> String:
	return click(c, at(x, FLOOR + LYING + dy, z))


func boundary(c: RoomCapture, pts: Array) -> Array:
	c.select("boundary")
	return pts.map(func(p: Vector2) -> String: return touch(c, p.x, p.y))


func test_two_consistent_floor_touches_set_the_floor_and_suggest_the_next_thing() -> void:
	var c := RoomCapture.new()
	assert_true(touch(c, 0, 0) == "floor 1/2", "one touch is not enough")
	assert_true(not c.done("floor"), "not done yet")
	assert_true(touch(c, 0.5, 0.3, 0.01) == "floor", "second touch within 2 cm")
	assert_near(c.floor_y(), FLOOR + 0.005, 0.012, "floor")
	assert_true(c.mode == "boundary", "boundary suggested next: %s" % c.mode)


func test_touching_the_first_corner_again_closes_the_boundary() -> void:
	var c := RoomCapture.new()
	var events := boundary(c, SQUARE + [Vector2(-0.9, -0.95)])
	assert_true(events[-1] == "closed", "events: %s" % [events])
	assert_true(c.done("boundary") and c.boundary_stage().size() == 4, "corners: %s" % [c.boundary_stage()])


func test_walking_the_edge_with_the_trigger_held_closes_when_back_at_the_start() -> void:
	var c := RoomCapture.new()
	c.select("boundary")
	var path := SQUARE + [Vector2(-1, -0.9)]
	c.press("right", at(-1, FLOOR + 0.9, -1), head())
	for i in range(1, path.size()):
		for k in 40:
			var p: Vector2 = path[i - 1].lerp(path[i], (k + 1) / 40.0)
			c.hold("right", at(p.x, FLOOR + 0.9, p.y))
	assert_true(c.release("right") == "closed", "closed")
	assert_true(c.boundary_stage().size() == 4, "corners: %s" % [c.boundary_stage()])


func test_a_crossing_boundary_does_not_close() -> void:
	var c := RoomCapture.new()
	var events := boundary(c, [Vector2(0, 0), Vector2(1, 1), Vector2(1, 0), Vector2(0, 1), Vector2(0, 0.05)])
	assert_true(events[-1] == "crosses" and not c.done("boundary"), "events: %s" % [events])


# The wearer could not redo the forward direction.
func test_forward_can_be_redone_any_time() -> void:
	var c := RoomCapture.new()
	c.select("forward")
	assert_true(click(c, at(0, -0.6, 0), head(-PI / 2)) == "forward", "set")
	touch(c, 0, 0)
	touch(c, 0, 0)
	c.select("forward")
	click(c, at(0, -0.6, 0), head(PI))
	assert_true(c.forward.is_equal_approx(Vector3.BACK), "the latest wins: %s" % c.forward)
	assert_true((Room.stage_from_room(c.config()).basis * Vector3.FORWARD).is_equal_approx(Vector3.BACK), "in the room")


func test_any_order_makes_the_same_room() -> void:
	var c := RoomCapture.new()
	boundary(c, SQUARE + [Vector2(-1, -1)])
	c.select("forward")
	click(c, at(0, -0.6, 0), head(-PI / 2))
	c.select("floor")
	touch(c, 0, 0)
	touch(c, 0.2, 0)
	var room := c.config()
	assert_near(room.floor, FLOOR, 0.01, "floor")
	assert_near(Room.area(Room.boundary(room)), 6.0, 1e-3, "boundary")
	assert_true(Room.stage_from_room(room).origin.is_equal_approx(Vector3(0.5, room.floor, 0)), "centred on the boundary")
	assert_true(c.can_save(), "everything needed")


func test_redoing_a_finished_boundary_starts_it_afresh() -> void:
	var c := RoomCapture.new()
	boundary(c, SQUARE + [Vector2(-1, -1)])
	boundary(c, [Vector2(0, 0)])
	assert_true(c.corners.size() == 1 and not c.done("boundary"), "restarted: %d corners" % c.corners.size())


func test_undo_takes_back_the_current_modes_last_mark() -> void:
	var c := RoomCapture.new()
	boundary(c, SQUARE + [Vector2(-1, -1)])
	c.select("boundary")
	assert_true(c.undo() == "undo" and not c.done("boundary") and c.corners.size() == 4, "reopened, corners kept")
	assert_true(c.undo() == "undo" and c.corners.size() == 3, "then the last corner")
	c.select("forward")
	assert_true(c.undo() == "nothing", "nothing to undo")


func test_obstacles_are_traced_outlines_with_the_highest_point_as_top() -> void:
	var c := RoomCapture.new()
	touch(c, 0, 0)
	touch(c, 0, 0)
	c.select("obstacles")
	c.press("right", at(1.2, FLOOR + 0.75, 0.2), head())
	for p in [Vector2(1.8, 0.2), Vector2(1.8, 0.8), Vector2(1.2, 0.8), Vector2(1.2, 0.25)]:
		c.hold("right", at(p.x, FLOOR + 0.75, p.y))
	assert_true(c.release("right") == "obstacle", "a traced desk")
	assert_near(Room.obstacles(c.config())[0].top, 0.75, 0.01, "desk top above the floor")
