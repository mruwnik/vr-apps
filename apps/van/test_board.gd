extends Testing

const X0 := 2.0
const L := 1.0
const TOP := 0.77
const REACH := 0.6


# Gripped at the stowed board's front edge, 5 cm above it.
func grip() -> Dictionary:
	return Board.grip(Vector3(X0, TOP + 0.05, 0), 0.0, 0.0, TOP, X0, L)


func test_pull_maps_to_the_drawer_amount_and_clamps() -> void:
	for c in [[-0.3, 0.5], [-0.6, 1.0], [-2.0, 1.0], [0.4, 0.0], [0.0, 0.0]]:
		var d := Board.drag(Vector3(X0 + c[0], TOP + 0.05, 0), grip(), TOP, X0, L, REACH)
		assert_near(d.drawer, c[1], 1e-6, "hand moved %s m along" % c[0])
		assert_near(d.angle, 0.0, 1e-6, "level hand, level board")


# The board turns about its rear end where it rests on the box, wherever it has been pulled to.
func test_tilt_pivots_on_the_support_edge() -> void:
	for out in [0.0, 0.3, 0.6]:
		for deg in [0.0, 30.0, 80.0]:
			var a := deg_to_rad(deg)
			var t := Board.pose(out, a, X0, L, TOP)
			assert_true((t * Vector3(X0 + L, TOP, 0.3)).is_equal_approx(Vector3(X0 - out + L, TOP, 0.3)), "%s out, %s°: rear end stays on the box" % [out, deg])
			var front := t * Vector3(X0, TOP, 0)
			assert_near(front.y - TOP, L * sin(a), 1e-5, "%s out, %s°: front edge height" % [out, deg])
	var lifted := Board.drag(Vector3(X0 + L - L * cos(0.5), TOP + 0.05 + L * sin(0.5), 0), grip(), TOP, X0, L, REACH)
	assert_near(lifted.angle, 0.5, 1e-5, "raising the hand along the arc tilts the board")
	assert_near(lifted.drawer, 0.0, 1e-5, "without pulling it out")


# Nothing props it: let go and it is lying flat again, within half a second from 45° (a plank let go near upright
# really does hang for most of a second).
func test_released_board_drops_flat() -> void:
	for c in [[20.0, 0.5], [45.0, 0.5], [80.0, 1.0]]:
		var deg: float = c[0]
		var s := {"angle": deg_to_rad(deg), "speed": 0.0}
		var t := 0.0
		while t < c[1]:
			s = Board.fall(s, 1.0 / 90, L)
			t += 1.0 / 90
		assert_true(s.angle == 0.0 and s.speed == 0.0, "from %s°: %s" % [deg, s])


# The pull is on the board's front edge and goes up with it when it tilts.
func test_pull_rides_on_the_front_edge() -> void:
	var p := Board.pull_point(X0, TOP)
	assert_near(p.x, X0, 1e-6, "on the front face")
	assert_true(p.y > TOP and p.y < TOP + Bed.BOARD + Bed.MATTRESS, "within the board and its mattress")
	var t := Board.pose(0.3, 0.6, X0, L, TOP)
	assert_near((t * p).y - TOP, L * sin(0.6) + (p.y - TOP) * cos(0.6), 1e-5, "lifted with the front edge")



# What a real build would have to answer for; reported, never clamped. The defaults: a 1.4 m box ending at the rear
# doors, 0.66 m cabinets either side ending at its front, tops at the board's underside.
func test_length_and_support_problems() -> void:
	var y := 0.70
	var cabinets := [AABB(Vector3(1.257, 0.045, -0.86), Vector3(0.66, y - 0.045, 0.63)), AABB(Vector3(1.257, 0.045, 0.4), Vector3(0.66, y - 0.045, 0.46))]
	var says := func(box: float, board: float, sleep: float, supports: Array, top: float) -> String:
		var x0 := 3.317 - box
		return " | ".join(Board.problems_for(x0, box, board, sleep, 3.317 - sleep, supports, top))
	assert_true(says.call(1.4, 0.66, 2.0, cabinets, y) == "", "the defaults")
	assert_true("1.90" in says.call(1.4, 0.66, 1.85, cabinets, y), "short bed")
	assert_true("short of" in says.call(1.0, 0.8, 2.0, cabinets, y), "box and board can't reach")
	assert_true("longer than the box" in says.call(1.0, 1.2, 2.0, cabinets, y), "board doesn't fit the box")
	assert_true("past" in says.call(1.4, 0.7, 2.1, cabinets, y), "board's end beyond the cabinets")
	assert_true("nothing under" in says.call(1.4, 0.66, 2.0, [], y), "no cabinets")
	assert_true("cabinet tops" in says.call(1.4, 0.66, 2.0, cabinets, y + 0.03), "cabinets lower than the board")
	assert_true(says.call(2.0, 0.66, 2.0, [], y) == "", "a 2 m box needs no support")


class FakeBed extends Node3D:
	var profile: Array[Vector2] = [Vector2(0, 0.85), Vector2(2.0, 0.85)]


# Whatever lies in front of the box when the board is out (board, cushion, bedding) is lifted with it: the wearer saw the
# cushion stay put while the bare board tilted underneath it. And it lifts however much of it is still over the box.
func test_everything_on_the_pulled_out_part_tilts_with_the_board() -> void:
	var bed := FakeBed.new()
	var board := Board.new(bed)
	var s := {"bed_on": true, "bed_top": true, "board_length": 0.66, "bed_mattress": "made", "sleep_length": 2.0,
			"bed_drawer": 1.0, "handles": true, "board_handle": "finger hole"}
	var l := Bed.layout({"bed_length": 1.35, "bed_depth": 1.7, "bed_height": 0.725, "bed_drawer": 1.0, "bed_dogs": 0.8,
			"sleep_length": 2.0, "board_thickness": 0.018}, 3.317, 0.045)
	board.build(l, s)
	var in_front := func() -> Array:
		return board.find_children("*", "MeshInstance3D", true, false).filter(func(m: MeshInstance3D) -> bool:
			var t := Transform3D()
			var n: Node = m
			while n != board:
				t = n.transform * t
				n = n.get_parent()
			return t.origin.x < l.x0 - 0.01)
	var flat: Array = in_front.call()
	assert_true(flat.size() >= 3, "board, cushion and duvet out front: %d" % flat.size())
	for m: MeshInstance3D in flat:
		assert_true(board.moving.is_ancestor_of(m), "%s rides on the board" % m.mesh)
	board.angle = 0.4
	board.place()
	assert_true(in_front.call().all(func(m: MeshInstance3D) -> bool: return board.moving.is_ancestor_of(m)), "still all on the board when tilted")
	var g := Board.grip(Vector3(l.x0 - board.out, l.board_y + 0.05, 0), board.out, 0.0, l.board_y, l.x0, 1.5)
	var lifted := Board.drag(Vector3(l.x0 - board.out + 0.3, l.board_y + 0.05 + 1.2, 0), g, l.board_y, l.x0, 1.5, l.reach)
	assert_true(lifted.angle > deg_to_rad(45), "a long board mostly over the box still lifts: %s" % lifted)
	board.free()
	bed.free()


# What the sleeper feels: the mattress lies on the slats except where the board's inner end is under it (a hump of
# the board's thickness), and the cushion on the pulled-out part is cut for a mattress lying on the slats.
func test_step_under_the_mattress() -> void:
	var t := 0.018
	var cases := [
		[0.65, 0.65, Vector2.ZERO, "board exactly the pull-out, fully out: all on the cabinets"],
		[0.65, 0.0, Vector2(t, 0), "stowed short board: a hump under the front of the mattress"],
		[1.0, 0.65, Vector2(t, t), "0.35 m left on the slats: hump, and the mattress stands proud of the cushion"],
		[1.35, 0.0, Vector2.ZERO, "stowed board as long as the box lifts the whole mattress evenly"],
		[1.6, 0.65, Vector2(t, t), "longer than what pulls out"],
	]
	for c in cases:
		assert_true(Board.steps(1.35, c[0], c[1], t).is_equal_approx(c[2]), "%s: %s" % [c[3], Board.steps(1.35, c[0], c[1], t)])


# The part of the mattress lying on the board's inner end rides on the board, hinged where the board ends; the rest
# of the mattress stays on the slats. Mesh centres in the van frame with the board flat.
func test_the_mattress_over_the_board_lifts_with_it() -> void:
	for c in [[1.0, 0.0], [1.0, 1.0], [0.65, 1.0], [0.65, 0.0]]:
		var bed := FakeBed.new()
		var board := Board.new(bed)
		var s := {"bed_on": true, "bed_top": true, "board_length": c[0], "bed_mattress": "made", "sleep_length": 2.0,
				"bed_drawer": c[1], "handles": true, "board_handle": "finger hole"}
		var l := Bed.layout({"bed_length": 1.35, "bed_depth": 1.7, "bed_height": 0.725, "bed_drawer": c[1], "bed_dogs": 0.8,
				"sleep_length": 2.0, "board_thickness": 0.018}, 3.317, 0.045)
		board.build(l, s)
		var under: float = l.x0 + c[0] - board.out
		for m: MeshInstance3D in board.find_children("*", "MeshInstance3D", true, false):
			var x := centre(board, m).x
			assert_true(board.moving.is_ancestor_of(m) == (x < under), "board %s, drawer %s: %s at x %.2f, board ends %.2f" % [c[0], c[1], m.mesh, x, under])
		board.free()
		bed.free()


static func centre(board: Board, m: MeshInstance3D) -> Vector3:
	var t := Transform3D()
	var n: Node = m
	while n != board:
		t = n.transform * t
		n = n.get_parent()
	return t * m.get_aabb().get_center()
