extends Testing

const Van := preload("res://van/van.gd")


func profile() -> Array[Vector2]:
	return Van.cross_section(Vehicles.read(Vehicles.DEFAULT))


# A piece's anchored end goes to its x, its bottom to its mount height, its wall face stays on the wall.
func test_place_moves_the_anchored_end_and_bottom() -> void:
	var b := AABB(Vector3(2.0, 1.4, -0.83), Vector3(1.3, 0.35, 0.3))
	var anchor := Vector3(3.3, 0, -0.83)
	var t := Fitout.place(b, anchor, 1.0, 0.4, 0.5, 3.1, 1.5)
	var moved := t * b
	assert_near(moved.end.x, 3.1, 1e-5, "anchored rear end at x")
	assert_near(moved.size.x, 1.0, 1e-5, "length")
	assert_near(moved.position.y, 1.5, 1e-5, "bottom at the mount height")
	assert_near(moved.size.y, 0.5, 1e-5, "height")
	assert_near(moved.position.z, -0.83, 1e-5, "still against the wall")
	assert_near(moved.size.z, 0.4, 1e-5, "depth")


func test_overlaps_are_reported_by_their_shallowest_depth() -> void:
	var boxes := {
		"shelf": AABB(Vector3(2.0, 1.3, -0.85), Vector3(1.3, 0.06, 0.15)),
		"locker": AABB(Vector3(2.0, 1.34, -0.85), Vector3(1.3, 0.35, 0.3)),
		"touching": AABB(Vector3(0.0, 0.0, -0.85), Vector3(2.0, 0.5, 0.3)),
		"bed": AABB(Vector3(2.0, 0.0, -0.85), Vector3(1.3, 0.77, 1.7)),
		"water": AABB(Vector3(2.0, 0.3, 0.5), Vector3(0.9, 0.3, 0.35)),
	}
	assert_true(Fitout.overlaps(boxes, [["bed", "water"]]) == ["shelf / locker 0.02 m"], str(Fitout.overlaps(boxes, [["bed", "water"]])))


func test_wall_clash_is_reported_and_a_fitting_piece_is_not() -> void:
	var p := profile()
	var hw := Bed.half_width(p, 1.75)
	var clash := func(box: AABB) -> Array: return Fitout.wall_clashes({"it": box}, p, 3.317)
	assert_true(clash.call(AABB(Vector3(2.0, 1.0, -hw + 0.01), Vector3(1.0, 0.75, 0.3))).is_empty(), "inside the wall")
	assert_true(clash.call(AABB(Vector3(2.0, 1.0, -hw - 0.01), Vector3(1.0, 0.75, 0.3))).is_empty(), "within the shell's slack")
	assert_true(clash.call(AABB(Vector3(2.0, 1.0, -hw - 0.04), Vector3(1.0, 0.75, 0.3))) == ["it 0.04 m through the wall"], str(clash.call(AABB(Vector3(2.0, 1.0, -hw - 0.04), Vector3(1.0, 0.75, 0.3)))))
	assert_true(clash.call(AABB(Vector3(2.5, 0.0, -0.5), Vector3(1.0, 0.5, 0.5))) == ["it 0.18 m out of the rear doors"], "past the rear sill")
	var roof: float = p[-1].x
	assert_true(clash.call(AABB(Vector3(2.0, roof - 0.3, -0.1), Vector3(1.0, 0.4, 0.2))) == ["it 0.10 m into the roof"], "above the roof centre")


# A box's top corner in the rounded roof shoulder is as deep in as the shallower way out: down, here, not sideways
# across the whole shoulder.
func test_shoulder_clash_is_the_shallower_way_out() -> void:
	var p := profile()
	var z := 0.6
	var top := Bed.roof_at(p, z) + 0.03
	var box := AABB(Vector3(2.0, top - 0.4, -z), Vector3(1.0, 0.4, 0.3))
	var got := Fitout.wall_clashes({"locker": box}, p, 3.317)
	assert_true(got == ["locker 0.03 m into the roof"], str(got))
	assert_near(Bed.half_width(p, Bed.roof_at(p, z)), z, 1e-4, "roof_at inverts half_width on the upper wall")


# Pieces are checked by their cross-section outline, not their bounding box: a locker whose back follows the roof
# shoulder fits, though its box's top outer corner is in the shoulder. The CAD lockers are shaped like that.
func test_a_piece_shaped_to_the_shoulder_fits() -> void:
	var p := profile()
	var z := 0.6
	var top := Bed.roof_at(p, z) - 0.01
	var bottom := 1.4
	var wall := Bed.half_width(p, bottom) - 0.01
	var box := AABB(Vector3(2.0, bottom, -wall), Vector3(1.0, top - bottom, wall - 0.3))
	var mid := (bottom + top) / 2
	var shaped := PackedVector2Array([Vector2(-wall, bottom), Vector2(-0.3, bottom), Vector2(-0.3, top), Vector2(-z, top),
			Vector2(-Bed.half_width(p, mid) + 0.01, mid)])
	assert_true(not Fitout.wall_clashes({"locker": box}, p, 3.317).is_empty(), "its box is in the shoulder")
	var got := Fitout.wall_clashes({"locker": box}, p, 3.317, [], {"locker": shaped})
	assert_true(got.is_empty(), str(got))
	var cad := Fitout.read(3.317)
	for name in ["locker left", "locker right", "kitchen locker", "kitchen"]:
		assert_true(cad.pieces[name].outline.size() >= 4, "%s has an outline" % name)
	cad.scene.free()


# Everything that stands on the floor stands on the floor build-up's top, whatever its thickness.
func test_floor_standing_pieces_and_dogs_are_on_the_floor_top() -> void:
	var cad := Fitout.read(3.317)
	var standing: Array = cad.pieces.keys().filter(func(n: String) -> bool: return cad.pieces[n].bounds.position.y < 0.01)
	assert_true(standing == ["bed", "kitchen", "cabinet left", "cabinet right"], str(standing))
	var settings := Settings.new(Fitout.entries(cad.pieces) + Bed.schema(), "")
	for floor_y in [0.0, 0.045, 0.12]:
		var v := settings.values
		for name in standing:
			var p: Dictionary = cad.pieces[name]
			var box: AABB = Fitout.placement(p, name, v, v[Fitout.key(name, "length")], v[Fitout.key(name, "depth")], floor_y) * p.bounds
			assert_near(box.position.y, floor_y, 0.001, "%s bottom on a %s m floor" % [name, floor_y])
		assert_near(Bed.find_den(Bed.layout(v, 3.317, floor_y), 0.8, []).position.y, floor_y, 0.001, "den floor on a %s m floor" % floor_y)
	for pose in ["sit", "lie"]:
		assert_near(Dogs.bounds(pose).position.y, 0.0, 0.001, "%s paws at the dog's origin, which the den puts on its floor" % pose)
	cad.scene.free()


# The corridor cabinets stay where they are put whatever the bed does; only their tops follow the board's underside,
# and only while that's switched on. The defaults put them against the box front, carrying the pulled-out board clear
# of the kitchen and the sliding door.
func test_corridor_cabinets_stay_put_and_carry_the_board() -> void:
	var cad := Fitout.read(3.317)
	var settings := Settings.new(Fitout.entries(cad.pieces) + Bed.schema(), "")
	var box := func(v: Dictionary, name: String) -> AABB:
		var p: Dictionary = cad.pieces[name]
		return Fitout.placement(p, name, v, v[Fitout.key(name, "length")], v[Fitout.key(name, "depth")], 0.045) * p.bounds
	var v0 := settings.values
	for c in [[0.6, 1.3, 3.317, true], [0.745, 1.5, 3.0, true], [0.745, 1.5, 3.0, false]]:
		var v := v0.merged({"bed_height": c[0], "bed_length": c[1], "bed_x": c[2], "corridor_follow": c[3]}, true)
		var lay := Bed.layout(v, v.bed_x, 0.045)
		for name in Fitout.CORRIDOR:
			var b: AABB = box.call(v, name)
			var was: AABB = box.call(v0, name)
			assert_near(b.position.x, was.position.x, 1e-6, "%s stays put, bed %s" % [name, c])
			assert_near(b.size.x, was.size.x, 1e-6, "%s keeps its length, bed %s" % [name, c])
			assert_near(b.end.y, lay.board_y if c[3] else 0.045 + v[Fitout.key(name, "height")], 0.001, "%s top, bed %s" % [name, c])
	var lay := Bed.layout(v0, v0.bed_x, 0.045)
	var supports: Array = Fitout.CORRIDOR.map(func(n: String) -> AABB: return box.call(v0, n))
	var trouble := Board.problems_for(lay.x0, lay.x1 - lay.x0, v0.board_length, v0.sleep_length, lay.x1 - v0.sleep_length, supports, lay.board_y)
	assert_true(trouble.is_empty(), "defaults: %s" % [trouble])
	var kitchen: AABB = box.call(v0, "kitchen")
	for b: AABB in supports:
		assert_true(b.position.x >= kitchen.end.x and b.position.x >= 1.26 and b.end.x <= lay.x0 + Fitout.TOUCH, "clear of the kitchen, the sliding door and the bed: %s" % b)
	cad.scene.free()


# A cabinet over a wheel arch is notched around it, exactly as far as it overlaps; moved off the arch it is whole.
func test_cabinet_notch_is_the_arch_overlap() -> void:
	var cab := AABB(Vector3(1.3, 0.045, 0.4), Vector3(0.66, 0.68, 0.46))
	var whole := Fitout.carcass(cab, AABB())
	for c in [[AABB(Vector3(1.735, 0.0, 0.64), Vector3(0.92, 0.323, 0.22)), true], [AABB(Vector3(2.0, 0.0, 0.64), Vector3(0.92, 0.323, 0.22)), false]]:
		var arch: AABB = c[0]
		var panels := Fitout.carcass(cab, arch)
		assert_true(panels.all(func(b: AABB) -> bool: return not b.intersects(arch.grow(-1e-4))), "nothing inside the arch: %s" % [panels])
		assert_true((panels == whole) != c[1], "notched only when over the arch: %s" % arch)


# Mount heights used to be one `_y` key above the raw steel floor (0.045 under the floor top) or above the bed top.
func test_old_mount_heights_migrate_to_their_reference() -> void:
	var old := {"kitchen_y": 0.0, "kitchen_locker_y": 1.4, "locker_left_y": 0.63, "shelf_left_y": 0.57, "battery_y": 0.323, "bed_height": 0.7}
	var new := Fitout.migrate(old)
	var want := {"kitchen_above_floor": 0.0, "kitchen_locker_above_floor": 1.355, "locker_left_above_bed": 0.63,
			"shelf_left_above_bed": 0.57, "battery_above_floor": 0.278, "bed_height": 0.7}
	assert_true(new.keys().size() == want.size(), str(new))
	for k in want:
		assert_near(new.get(k, -1.0), want[k], 1e-6, k)
	assert_true(Fitout.migrate(new) == new, "migrating twice changes nothing")


# The kitchen-side cabinet can take the CAD's toilet layout (pull-out, divider, small door) instead of its single door.
func test_toilet_layout_swaps_the_cabinet_front() -> void:
	var cad := Fitout.read(3.317)
	var group: Node3D = cad.pieces["cabinet left"].nodes[0]
	for toilet in [false, true]:
		Fitout.show_layout(group, toilet)
		var shown := group.get_children().filter(func(n: Node3D) -> bool: return n.visible).map(func(n: Node) -> String: return n.name)
		assert_true(("cabinet_left_door" in shown) != toilet, "single door: %s" % [shown])
		for part in ["cabinet_left_toilet_drawer", "cabinet_left_divider", "cabinet_left_cupboard_door"]:
			assert_true((part in shown) == toilet, "%s, toilet %s: %s" % [part, toilet, shown])
	cad.scene.free()


# Switching vehicle keeps the layout and reports what no longer fits: in a shorter, narrower van with its arches
# further forward, the default layout's boxes stick out of the rear, into an arch and through more of the wall.
func test_default_layout_reports_what_a_smaller_vehicle_cannot_take() -> void:
	var cad := Fitout.read(3.317)
	var v := Settings.new(Fitout.entries(cad.pieces) + Bed.schema(), "").values
	var boxes := {}
	for name in cad.pieces:
		var p: Dictionary = cad.pieces[name]
		boxes[name] = Fitout.placement(p, name, v, v[Fitout.key(name, "length")], v[Fitout.key(name, "depth")], 0.045) * p.bounds
	var clashes := func(s: Dictionary) -> Array:
		var steel := Van.cross_section(s)
		return Fitout.wall_clashes(boxes, steel, s.floor_length, Bed.arch_boxes(s.wheel_arches, steel[1].y))
	var count := func(got: Array, kind: String) -> int: return got.filter(func(t: String) -> bool: return t.contains(kind)).size()
	var big := Vehicles.read(Vehicles.DEFAULT)
	var small := big.duplicate(true)
	small.floor_length = 2.6
	for c in small.cross_section:
		c.half_width = maxf(c.half_width - 0.1, 0.0)
	small.wheel_arches.x_front = 0.5
	small.wheel_arches.x_rear = 1.4
	var was: Array = clashes.call(big)
	var got: Array = clashes.call(small)
	for kind in ["out of the rear doors", "into the wheel arch", "through the wall"]:
		assert_true(count.call(got, kind) > count.call(was, kind), "more '%s' in the small van: %s, was %s" % [kind, got, was])
	cad.scene.free()


# The pieces a clash list names, for marking them in the van; a name that only starts another's ("locker" in
# "locker left") doesn't count.
func test_clashing_pieces_are_picked_out_of_the_list() -> void:
	var names := ["bed", "cabinet left", "locker", "locker left", "kitchen"]
	var got := Fitout.clashing(["cabinet left / bed 0.10 m", "locker left 0.30 m into the roof"], names)
	assert_true(got == ["bed", "cabinet left", "locker left"], str(got))
	assert_true(Fitout.clashing([], names).is_empty(), "none")
