extends Testing

# A stage whose floor is 1.7 m down, turned 40 degrees, the room centred at (2, -1) in it: what an untouched
# lighthouse universe or a fresh runtime hands an app.
const FLOOR := -1.7
const YAW := 0.7
const CENTRE := Vector2(2.0, -1.0)


func assert_vec(a: Vector3, b: Vector3, msg: String) -> void:
	assert_true(a.distance_to(b) < 1e-4, "%s: %s vs %s" % [msg, a, b])


func stage_from_room() -> Transform3D:
	return Transform3D(Basis(Vector3.UP, YAW), Vector3(CENTRE.x, FLOOR, CENTRE.y))


func test_config_maps_the_stage_floor_centre_and_forward_to_the_room() -> void:
	var square := [Vector2(-1.5, -1), Vector2(1.5, -1), Vector2(1.5, 1), Vector2(-1.5, 1)]
	var stage_square := square.map(func(p: Vector2) -> Vector2:
		var s := stage_from_room() * Vector3(p.x, 0, p.y)
		return Vector2(s.x, s.z))
	var forward := Basis(Vector3.UP, YAW) * Vector3(0, -0.4, -1)
	var c := Room.from_capture(FLOOR, forward, stage_square, [])
	var to_room := Room.stage_from_room(c).affine_inverse()
	assert_vec(to_room * Vector3(CENTRE.x, FLOOR, CENTRE.y), Vector3.ZERO, "centre of the boundary on the floor is the origin")
	var turned := to_room.basis * forward
	assert_vec(Vector3(turned.x, 0, turned.z).normalized(), Vector3.FORWARD, "forward is -Z")
	assert_near(Room.area(Room.boundary(c)), 6.0, 1e-4, "boundary kept its size")
	assert_true(Room.boundary(c).all(func(p: Vector2) -> bool: return square.any(func(q: Vector2) -> bool: return p.distance_to(q) < 1e-4)),
			"boundary in room space: %s" % [Room.boundary(c)])


func test_without_a_boundary_the_centre_is_where_the_forward_was_set() -> void:
	var c := Room.from_capture(FLOOR, Vector3.FORWARD, [], [], Vector2(0.5, 0.25))
	assert_vec(Room.stage_from_room(c).origin, Vector3(0.5, FLOOR, 0.25), "centre")
	assert_true(Room.boundary(c).is_empty(), "no boundary")


func test_empty_config_is_the_stage_itself() -> void:
	assert_true(Room.stage_from_room({}) == Transform3D.IDENTITY, "identity")
	assert_true(Room.boundary({}).is_empty(), "no boundary")


func test_obstacles_go_to_room_space_with_their_height_above_the_floor() -> void:
	var desk := [Vector2(2.5, -1), Vector2(3, -1), Vector2(3, -0.2), Vector2(2.5, -0.2)]
	var c := Room.from_capture(FLOOR, Vector3.FORWARD, [], [{"outline": desk, "top": FLOOR + 0.75}], CENTRE)
	var o: Dictionary = Room.obstacles(c)[0]
	assert_near(o.top, 0.75, 1e-5, "top above the floor")
	assert_true(o.outline[0].is_equal_approx(Vector2(0.5, 0)), "outline relative to the centre: %s" % [o.outline])


# A wand on the floor: the lowest point of its shell touches it, whatever way it lies.
func test_lowest_point_of_a_wand() -> void:
	var flat := Transform3D(Basis.IDENTITY, Vector3(0, 0.3, 0))
	assert_near(Room.lowest(flat), 0.3 - 0.076, 0.01, "lying flat, ring down")
	var tip_down := Transform3D(Basis(Vector3.RIGHT, -PI / 2), Vector3(0, 0.3, 0))
	assert_near(Room.lowest(tip_down), 0.3 - 0.046, 0.01, "ring pointed at the floor")


func test_floor_is_the_median_of_the_touches() -> void:
	assert_near(Room.fit_floor([-1.70, -1.71, -1.2]), -1.70, 1e-6, "one bad touch ignored")
	assert_true(is_nan(Room.fit_floor([])), "no touches, no floor")


# Walking the edge with the trigger held: a dense noisy trace becomes a few corners.
func test_trace_simplifies_to_its_corners() -> void:
	var corners := [Vector2(0, 0), Vector2(3, 0), Vector2(3, 2), Vector2(0, 2)]
	var trace: Array = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 4:
		var a: Vector2 = corners[i]
		var b: Vector2 = corners[(i + 1) % 4]
		for k in 60:
			trace.append(a.lerp(b, k / 60.0) + Vector2(rng.randf_range(-0.01, 0.01), rng.randf_range(-0.01, 0.01)))
	var poly := Room.simplify(trace, 0.05)
	assert_true(poly.size() == 4, "4 corners: %s" % [poly])
	assert_near(Room.area(poly), 6.0, 0.1, "area")


func test_crossing_boundary_is_reported() -> void:
	assert_true(Room.crosses([Vector2(0, 0), Vector2(1, 1), Vector2(1, 0), Vector2(0, 1)]), "bow tie crosses")
	assert_true(not Room.crosses([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]), "square does not")


func test_distance_to_the_boundary_is_signed_inside_positive() -> void:
	var square := [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]
	assert_near(Room.edge_distance(square, Vector2(0.5, 0)), 0.5, 1e-6, "inside")
	assert_near(Room.edge_distance(square, Vector2(1.5, 0)), -0.5, 1e-6, "outside")


func test_save_and_load_round_trip() -> void:
	var path := "user://test_room_config.json"
	var c := Room.from_capture(FLOOR, Vector3.LEFT, [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1)], [], Vector2.ZERO)
	Room.save(path, c)
	var back := Room.load_config(path)
	assert_true(Room.stage_from_room(back).is_equal_approx(Room.stage_from_room(c)), "transform")
	assert_true(Room.boundary(back) == Room.boundary(c), "boundary")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func test_missing_or_broken_config_is_empty() -> void:
	var path := "user://test_room_broken.json"
	assert_true(Room.load_config(path).is_empty(), "missing")
	FileAccess.open(path, FileAccess.WRITE).store_string("{not json")
	assert_true(Room.load_config(path).is_empty(), "broken")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func test_home_puts_the_room_centre_at_the_spawn_facing_its_minus_z() -> void:
	var c := Room.from_capture(FLOOR, Basis(Vector3.UP, YAW) * Vector3.FORWARD, [], [], CENTRE)
	var spawn := Transform3D(Basis(Vector3.UP, 1.2), Vector3(5, 0.3, -2))
	var origin := Room.home(spawn, c)
	assert_vec(origin * Vector3(CENTRE.x, FLOOR, CENTRE.y), spawn.origin, "centre on the floor at the spawn")
	assert_vec(origin.basis * (Basis(Vector3.UP, YAW) * Vector3.FORWARD), spawn.basis * Vector3.FORWARD, "room forward along the spawn's")


func test_recenter_puts_the_floor_under_the_head_at_the_spot_facing_its_minus_z() -> void:
	var c := Room.from_capture(FLOOR, Basis(Vector3.UP, YAW) * Vector3.FORWARD, [], [], CENTRE)
	var head := Transform3D(Basis(Vector3.UP, -0.4) * Basis(Vector3.RIGHT, -0.3), Vector3(1, FLOOR + 1.6, 0.5))
	var at := Transform3D(Basis(Vector3.UP, 2.0), Vector3(-3, 1, 4))
	var origin := Room.recenter(at, c, head)
	assert_vec(origin * Vector3(head.origin.x, FLOOR, head.origin.z), at.origin, "floor under the head at the spot")
	var look := origin.basis * (head.basis * Vector3.FORWARD)
	assert_vec(Vector3(look.x, 0, look.z).normalized(), at.basis * Vector3.FORWARD, "facing the spot's -Z")
