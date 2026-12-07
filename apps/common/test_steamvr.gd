extends Testing

const STANDING := {"translation": [0.5, 1.5, 2.0], "yaw": 0.7}


func assert_vec(a: Vector3, b: Vector3, msg: String) -> void:
	assert_true(a.distance_to(b) < 1e-5, "%s: %s vs %s" % [msg, a, b])


func chaperone(universe: Dictionary) -> Dictionary:
	return {"jsonid": "chaperone_info", "version": 5, "universes": [
		{"universeID": "1", "play_area": [9.0, 9.0], "standing": STANDING},
		universe.merged({"universeID": "2", "standing": STANDING}),
	]}


# Monado applies p' = R(yaw) (p + t), R rotating by yaw about -Y (steamvr_lh device.cpp init_chaperone).
func test_standing_matches_monado() -> void:
	var t := SteamVR.universe_to_stage({"translation": [1.0, 2.0, 3.0], "yaw": PI / 2})
	assert_vec(t * Vector3.ZERO, Vector3(-3, 2, 1), "translate then turn about -Y")


func test_universe_is_the_first_known_one_the_chaperone_describes() -> void:
	assert_true(SteamVR.universe(chaperone({}), ["9", "2", "1"]).universeID == "2", "known order wins")
	assert_true(SteamVR.universe(chaperone({}), ["9"]).is_empty(), "none known")


# The runtime already applies `standing`, so the stage is SteamVR's room: the import only carries the boundary.
func test_import_ignores_the_play_area_rectangle() -> void:
	var c := SteamVR.import_room(chaperone({"play_area": [3.0, 2.0]}), ["2"])
	assert_true(Room.stage_from_room(c) == Transform3D.IDENTITY, "stage is the room")
	assert_true(Room.boundary(c).is_empty(), "no boundary: %s" % [Room.boundary(c)])


func test_import_takes_the_drawn_walls() -> void:
	var wall := func(a: Vector2, b: Vector2) -> Array:
		return [[a.x, 0.0, a.y], [a.x, 2.4, a.y], [b.x, 2.4, b.y], [b.x, 0.0, b.y]]
	var corners := [Vector2(-1, -1), Vector2(2, -1), Vector2(2, 1), Vector2(-1, 1)]
	var walls := range(4).map(func(i: int) -> Array: return wall.call(corners[i], corners[(i + 1) % 4]))
	var c := SteamVR.import_room(chaperone({"play_area": [3.0, 2.0], "collision_bounds": walls}), ["2"])
	assert_near(Room.area(Room.boundary(c)), 6.0, 1e-6, "area of the walls")
	assert_true(Room.boundary(c).has(Vector2(2, 1)), "walls' corners: %s" % [Room.boundary(c)])


func test_import_without_a_known_universe_is_empty() -> void:
	assert_true(SteamVR.import_room(chaperone({}), ["7"]).is_empty(), "nothing")
