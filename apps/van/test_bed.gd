extends Testing

const REAR := 3.317


static func values(length: float, drawer: float, dogs := 0.8) -> Dictionary:
	return {"bed_length": length, "bed_depth": 1.7, "bed_height": 0.725, "bed_drawer": drawer, "bed_dogs": dogs, "sleep_length": 2.0, "board_thickness": 0.018}


func test_board_fully_out_makes_the_sleep_length() -> void:
	for length in [0.9, 1.35, 1.8]:
		var out := Bed.layout(values(length, 1.0), REAR, 0.045)
		assert_near(out.surface, 2.0, 1e-6, "box %s, board out" % length)
		assert_near(REAR - out.board_front, 2.0, 1e-6, "board front edge 2 m from the rear, box %s" % length)
		assert_near(Bed.layout(values(length, 0.0), REAR, 0.045).surface, length, 1e-6, "box %s, board in" % length)
	assert_near(Bed.layout(values(2.2, 1.0), REAR, 0.045).surface, 2.2, 1e-6, "a box over the sleep length has nothing to pull out")


# Box, slats, the board on the slats, the mattress on the board: the den runs up to the slats.
func test_board_lies_on_the_slats_over_the_den() -> void:
	var l := Bed.layout(values(1.4, 0.0), REAR, 0.045)
	assert_near(l.board_y, l.top, 1e-6, "board on the slat deck's top")
	assert_near(l.den_top, l.top - Bed.SLAT_T, 1e-6, "den up to the slats")
	assert_near(l.mattress_y, l.top + Bed.BOARD, 1e-6, "mattress on the board")


func test_partition_stays_inside_the_box() -> void:
	for dogs in [-1.0, 0.0, 0.8, 5.0]:
		var out := Bed.layout(values(1.35, 0.0, dogs), REAR, 0.045)
		assert_true(out.partition > out.x0 and out.partition < REAR, "dogs %s: partition %s inside %s..%s" % [dogs, out.partition, out.x0, REAR])


# The den narrows to whatever stands in it: arch boxes overlapping it in x and below its ceiling.
func test_den_is_bounded_by_what_stands_in_it() -> void:
	var lay := Bed.layout(values(1.35, 0.0), REAR, 0.045)
	var beside := AABB(Vector3(2.0, 0.3, 0.5), Vector3(0.9, 0.3, 0.4))
	var behind := AABB(Vector3(3.0, 0.0, -0.9), Vector3(0.3, 0.6, 0.4))
	var den := Bed.find_den(lay, 0.85, [beside, behind])
	assert_near(den.end.z, 0.5, 1e-6, "box beside the den caps it")
	assert_near(den.position.z, -0.85, 1e-6, "box behind the partition doesn't")
	assert_near(den.position.x, lay.x0, 1e-6, "den starts at the box front")


# The walls lean in above the waist, so a shelf must sit against the wall at its own height, wherever the sliders go.
func test_shelves_stay_inside_the_shell() -> void:
	var p := profile()
	for bed_height in [0.3, 1.0]:
		for above in [Bed.SHELF_Y.x, Bed.SHELF_Y.y]:
			for width in [Bed.SHELF_WIDTH.x, Bed.SHELF_WIDTH.y]:
				for side in [1.0, -1.0]:
					for b: AABB in Bed.shelf(p, 1.0, 3.3, 0.045 + bed_height + above, width, side):
						for y in [b.position.y, b.end.y]:
							var hw := Bed.half_width(p, y)
							assert_true(b.end.z <= hw + 1e-6 and b.position.z >= -hw - 1e-6,
									"bed %s, shelf %s up, %s wide: |z| within %s at y %s" % [bed_height, above, width, hw, y])


# Each piece the bed draws besides the box comes from parts(); switching one off leaves nothing of it.
func test_switched_off_pieces_have_no_parts() -> void:
	var s := defaults()
	var all := Bed.parts(s, profile(), 0.045)
	assert_true(all.keys() == ["battery box", "water box", "shelf left", "shelf right"], str(all.keys()))
	for name in all:
		var off := s.merged({Fitout.key(name.trim_suffix(" box"), "on"): false}, true)
		assert_true(not Bed.parts(off, profile(), 0.045).has(name), "%s off" % name)


static func profile() -> Array[Vector2]:
	var shell: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(preload("res://van/van.gd").SHELL))
	return preload("res://van/van.gd").cross_section(shell)


static func defaults() -> Dictionary:
	var s := {}
	for e in Bed.schema():
		s[e.key] = e.default
	return s


# Usable water is the tank's inside: the outside less a wall on every face.
func test_water_litres_from_the_tank_inside() -> void:
	for c in [[Vector3(0.94, 0.26, 0.37), 0.005, 0.93 * 0.25 * 0.36 * 1000], [Vector3(0.5, 0.3, 0.2), 0.0, 30.0], [Vector3(0.01, 0.3, 0.3), 0.005, 0.0]]:
		assert_near(Bed.litres(c[0], c[1]), c[2], 1e-3, "%s, wall %s" % [c[0], c[1]])


# The fewest litres of box that hold the energy, from catalogue units in a row along the arch.
func test_battery_box_holds_the_smallest_set_of_real_units() -> void:
	var cases := [[1.0, ["100 Ah"]], [1.28, ["100 Ah"]], [2.5, ["200 Ah"]], [3.5, ["300 Ah"]], [5.0, ["200 Ah", "200 Ah"]], [0.0, []]]
	for c in cases:
		var units := Batteries.pick(c[0])
		assert_true(units.map(func(u: Dictionary) -> String: return u.name) == c[1], "%s kWh: %s" % [c[0], units])
		assert_true(Batteries.kwh(units) >= c[0], "%s kWh covered" % c[0])
	var box := Batteries.box(Batteries.pick(5.0))
	var unit: Vector3 = Batteries.pick(2.5)[0].size
	assert_near(box.x, 2 * unit.x + 3 * Batteries.GAP, 1e-6, "two units end to end along the van")
	assert_near(box.z, unit.z + 2 * Batteries.GAP, 1e-6, "one unit deep")


# Water away from the kitchen by default (as the CAD had it, balancing the kitchen's weight), the battery on the other arch.
func test_water_side_puts_the_battery_opposite() -> void:
	assert_true(defaults().water_side == "opposite", "default: %s" % defaults().water_side)
	for c in [["kitchen side", Bed.KITCHEN_Z], ["opposite", -Bed.KITCHEN_Z]]:
		var s := defaults().merged({"water_side": c[0]}, true)
		assert_true(Bed.side_of(s, "water") == c[1] and Bed.side_of(s, "battery") == -c[1], "%s" % c[0])
		var parts := Bed.parts(s, profile(), 0.045)
		assert_true(signf(parts["water box"][0].get_center().z) == c[1], "water box on its side: %s" % parts["water box"][0])
