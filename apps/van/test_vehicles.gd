extends Testing

const Van := preload("res://van/van.gd")
const IN := 0.0254


func test_every_vehicle_file_is_valid() -> void:
	assert_true(Vehicles.DEFAULT in Vehicles.ids(), "default %s listed: %s" % [Vehicles.DEFAULT, Vehicles.ids()])
	for id in Vehicles.ids():
		var p := Vehicles.problems(Vehicles.read(id))
		assert_true(p.is_empty(), "%s: %s" % [id, p])


# Each broken copy of the default names what is wrong with it.
func test_problems_name_what_is_wrong() -> void:
	var cases := [
		["floor_length", func(d: Dictionary) -> void: d.erase("floor_length")],
		["cross_section", func(d: Dictionary) -> void: d.cross_section.reverse()],
		["cross_section", func(d: Dictionary) -> void: d.cross_section[-1].half_width = 0.3],
		["sliding_door.head_height", func(d: Dictionary) -> void: d.sliding_door.head_height = 2.5],
		["wheel_arches", func(d: Dictionary) -> void: d.wheel_arches.x_rear = d.floor_length + 0.1],
		["cab.windscreen.top", func(d: Dictionary) -> void: d.cab.windscreen.top = [-0.8]],
		["class", func(d: Dictionary) -> void: d["class"] = "lorry"],
	]
	for c in cases:
		var d := Vehicles.read(Vehicles.DEFAULT).merged({"weights": {"gvw": 3500.0, "kerb": 2000.0, "payload": 1500.0}})
		c[1].call(d)
		var p := Vehicles.problems(d)
		assert_true(p.any(func(t: String) -> bool: return t.begins_with(c[0])), "%s reported: %s" % [c[0], p])


# The walls, the cab and the chassis build from every file.
func test_shell_builds_for_every_vehicle() -> void:
	for id in Vehicles.ids():
		var s := Vehicles.read(id)
		var walls := Walls.new(s, Van.cross_section(s), 1.0)
		var chassis := Chassis.new(s, walls.skin[0].y)
		assert_true(walls.get_child_count() > 0 and chassis.get_child_count() > 0, "%s built" % id)
		assert_near(walls.steel[-1].x, s.cross_section[-1].y, 1e-6, "%s roof" % id)
		walls.free()
		chassis.free()


# Mercedes' drawings: 70.4 in wide inside, 53.1 in between the arches, 130.6 in cargo length.
func test_sprinter_dimensions_round_trip() -> void:
	var s := Vehicles.read("sprinter-l2h2")
	var walls := Walls.new(s, Van.cross_section(s), 1.0)
	var widest: float = walls.steel.reduce(func(m: float, p: Vector2) -> float: return maxf(m, p.y), 0.0)
	assert_near(2 * widest, 70.4 * IN, 0.001, "max width")
	assert_near(2 * (widest - s.wheel_arches.intrusion), 53.1 * IN, 0.001, "between the arches")
	assert_near(s.floor_length, 130.6 * IN, 0.001, "load length")
	walls.free()
