extends Testing

const Van := preload("res://van/van.gd")


func walls() -> Walls:
	var s: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Van.SHELL))
	return Walls.new(s, Van.cross_section(s), 1.0)


# In the interior frame, wherever the door currently is.
func vertices(door: Node3D) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for m: MeshInstance3D in door.find_children("*", "MeshInstance3D", true, false):
		if m.get_parent().has_meta("pull"):
			continue
		for v in m.mesh.get_faces():
			out.append(door.transform * m.transform * v)
	return out


# Clear of the body: behind the rear frame or outside the skin at its height.
func outside(w: Walls, p: Vector3) -> bool:
	return p.x >= w.shell.floor_length + w.shell.exterior.end_thickness - 0.001 or absf(p.z) >= Bed.half_width(w.skin, p.y) - 0.001


func test_sliding_door_fills_its_opening_closed_and_runs_back_outside_open() -> void:
	var w := walls()
	var doors := BodyDoors.new(w)
	var door: Dictionary = w.shell.sliding_door
	doors.set_amounts(0.0, 0.0, 0.0, 180)
	for p in vertices(doors.slider):
		assert_true(p.x >= door.x_front and p.x <= door.x_rear and p.z > 0 and p.z <= Bed.half_width(w.skin, p.y) + 0.001, "closed: %s in the opening" % p)
	doors.set_amounts(1.0, 0.0, 0.0, 180)
	for p in vertices(doors.slider):
		assert_true(outside(w, p) and p.x >= door.x_rear - 0.01, "open: %s outside the body, behind the opening" % p)
	doors.free()
	w.free()


func test_rear_doors_open_clear_of_the_body_at_every_swing() -> void:
	var w := walls()
	var doors := BodyDoors.new(w)
	for swing in BodyDoors.SWINGS.values():
		for amount in [0.0, 0.5, 1.0]:
			doors.set_amounts(0.0, amount, amount, swing)
			for leaf in doors.leaves:
				for p in vertices(leaf):
					assert_true(outside(w, p), "%s° at %s: %s clear of the body" % [swing, amount, p])
	doors.set_amounts(0.0, 0.0, 0.0, 180)
	var half: float = w.shell.rear_doors.opening_width / 2
	for leaf in doors.leaves:
		var reach: float = vertices(leaf).reduce(func(m: float, p: Vector3) -> float: return maxf(m, absf(p.z)), 0.0)
		assert_true(reach > half, "closed leaf covers its half of the opening")
	doors.free()
	w.free()


# Fully open, the sliding door overlaps a kerb-side leaf folded along the side, but not one opened flat to 180°.
func test_open_sliding_door_and_folded_rear_door_clash_is_reported() -> void:
	var w := walls()
	var doors := BodyDoors.new(w)
	doors.set_amounts(1.0, 1.0, 1.0, 270)
	assert_true(doors.clash() != "", "270°")
	doors.set_amounts(1.0, 1.0, 1.0, 180)
	assert_true(doors.clash() == "", "180°")
	doors.set_amounts(0.0, 1.0, 1.0, 270)
	assert_true(doors.clash() == "", "sliding door shut")
	doors.free()
	w.free()


# Dragging the sliding door reads its amount back from where the hand has moved it.
func test_slide_amount_inverts_slide_offset() -> void:
	for a in [0.0, 0.05, 0.12, 0.5, 1.0]:
		assert_near(BodyDoors.slide_amount(BodyDoors.slide_offset(a, 1.26), 1.26), a, 1e-6, str(a))


# Each pull sits on its door's face (outside on the skin or the leaf's back, inside T in) and goes where the door goes.
func test_pulls_sit_on_their_door_faces_and_move_with_them() -> void:
	var w := walls()
	var doors := BodyDoors.new(w)
	var back: float = w.shell.floor_length + w.shell.exterior.end_thickness
	var on_face := func(spec: Dictionary) -> float:
		var p: Vector3 = spec.at.origin
		if spec.door == 0:
			var hw := Bed.half_width(w.skin, p.y)
			return absf(p.z) - (hw if spec.outside else hw - BodyDoors.T)
		return p.x - (back + BodyDoors.T if spec.outside else back)
	var specs := doors.pull_specs()
	assert_true(specs.size() == 4, "outside and inside on the sliding door, one on each leaf")
	for spec in specs:
		assert_near(on_face.call(spec), 0.0, 0.003, "%s pull on its face" % spec.name)
	doors.set_amounts(0.8, 0.6, 0.6, 270)
	for spec in specs:
		var node: Node3D = doors.pulls[spec.name]
		var door: Node3D = node.get_parent()
		assert_true((door.transform * node.transform).origin.is_equal_approx(door.transform * spec.at.origin), "%s goes with its door" % spec.name)
	doors.free()
	w.free()
