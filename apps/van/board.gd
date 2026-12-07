class_name Board
extends Node3D

# The loose pull-out board, wall to wall, lying on the slat deck under the mattress. It slides forward onto the
# corridor cabinets, whose tops are level with the deck, lengthening the bed to the sleeping length; its pulled-out
# part carries a cushion flush with the mattress. Lifting the front edge tilts it about its rear end where it rests;
# nothing holds it up (the mattress lying on it is ignored), so it drops back flat when let go. Built flat and stowed,
# then posed.

const MAX_TILT := deg_to_rad(80.0)
const GRAB := 0.15
const PULL_R := 0.1
const BOUNCE := 0.15
# Below this landing speed (rad/s) it stays down rather than bouncing again.
const SETTLE := 0.5
const G := 9.81

var bed: Node3D
var hands: Hands
var on_release: Callable
var moving := Node3D.new()
# What lies on the board's pulled-out part, rebuilt as it slides: lifted with the board.
var carried := Node3D.new()
var resting := Node3D.new()
var shape := {}
var out := 0.0
var angle := 0.0
var speed := 0.0
var held := {}
var dropped_by := ""


func _init(p_bed: Node3D) -> void:
	bed = p_bed
	add_child(moving)
	moving.add_child(carried)
	add_child(resting)


func watch(p_hands: Hands, p_on_release: Callable) -> void:
	hands = p_hands
	on_release = p_on_release


# The board's pose for `out` pulled forward and tilted by `a`, about its rear end's underside on the deck.
static func pose(p_out: float, a: float, x0: float, length: float, top: float) -> Transform3D:
	var rest := Vector3(x0 + length, top, 0)
	var at := rest - Vector3(p_out, 0, 0)
	var turn := Basis(Vector3(0, 0, 1), -a)
	return Transform3D(turn, at - turn * rest)


# Where the hand holds the board relative to its front edge, so the board doesn't jump when gripped off the edge.
static func grip(palm: Vector3, p_out: float, a: float, top: float, x0: float, length: float) -> Dictionary:
	var pivot_x := x0 - p_out + length
	return {"r": length, "dx": pivot_x - palm.x - length * cos(a), "dy": palm.y - top - length * sin(a)}


# Raising the hand tilts the board; moving it along the van slides it, both at once if the hand does both.
static func drag(palm: Vector3, g: Dictionary, top: float, x0: float, length: float, reach: float) -> Dictionary:
	var a := asin(clampf((palm.y - top - g.dy) / g.r, 0.0, sin(MAX_TILT)))
	var pivot_x: float = palm.x + g.r * cos(a) + g.dx
	var pulled: float = x0 + length - pivot_x
	return {"drawer": clampf(pulled / reach, 0.0, 1.0) if reach > 0 else 0.0, "angle": a}


# A plank falling about one end: angular acceleration 3g cos(angle) / 2L.
static func fall(s: Dictionary, delta: float, length: float) -> Dictionary:
	var v: float = s.speed - 1.5 * G / length * cos(s.angle) * delta
	var a: float = s.angle + v * delta
	if a > 0:
		return {"angle": a, "speed": v}
	return {"angle": 0.0, "speed": -v * BOUNCE if -v > SETTLE else 0.0, "landed": -v}


func build(l: Dictionary, s: Dictionary) -> void:
	if not held.is_empty():
		return
	for c in moving.get_children().filter(func(c: Node) -> bool: return c != carried):
		moving.remove_child(c)
		c.free()
	visible = s.bed_on and s.bed_top
	var w := half_width(bed.profile, l.board_y)
	shape = {"x0": l.x0, "length": s.board_length, "y": l.board_y, "t": l.board_t,
			"half": w, "bed_half": l.half, "rear": l.x1, "reach": l.reach, "bedding": s.bed_mattress, "sleep": s.sleep_length}
	out = l.reach * s.bed_drawer
	angle = 0.0
	var y: float = l.board_y
	box(moving, AABB(Vector3(l.x0, y, -w), Vector3(s.board_length, l.board_t, 2 * w)), null)
	if s.handles:
		var pull := Pulls.make(s.board_handle, 0.12)
		pull.transform = Pulls.frame(pull_point(l.x0, y, l.board_t), Vector3.BACK, Vector3.LEFT)
		moving.add_child(pull)
	place()


# Wall to wall at the board's height, inside the lining, with a few mm to slide.
static func half_width(p_profile: Array[Vector2], y: float) -> float:
	return minf(Bed.half_width(p_profile, y), Bed.half_width(p_profile, y + Bed.BOARD)) - 0.005


# The mattress lies on the slats, raised by the board's thickness where the board's inner end is under it; that
# part rides on the board (built in its stowed frame, so it hinges up with it where the board ends). The cushion on the
# pulled-out part is cut to meet a mattress lying on the slats. Pillows at the head.
func build_resting() -> void:
	for n in [resting, carried]:
		for c in n.get_children():
			n.remove_child(c)
			c.free()
	if shape.bedding == "bare":
		return
	var x0: float = shape.x0
	var rear: float = shape.rear
	var half: float = shape.bed_half
	var t: float = shape.t
	var y: float = shape.y
	var under := clampf(shape.length - out, 0.0, rear - x0)
	var made: bool = shape.bedding == "made"
	var lay := func(b: AABB, mat: Material) -> void:
		if b.get_center().x < x0 + under:
			box(carried, AABB(b.position + Vector3(out, 0, 0), b.size), mat)
		else:
			box(resting, b, mat)
	for seg in [[x0, x0 + under, y + t], [x0 + under, rear, y]]:
		if seg[1] - seg[0] < 0.001:
			continue
		lay.call(AABB(Vector3(seg[0], seg[2], -half + 0.01), Vector3(seg[1] - seg[0], Bed.MATTRESS, 2 * half - 0.02)), mattress())
		var end: float = minf(seg[1], rear - 0.5)
		if made and end > seg[0]:
			lay.call(AABB(Vector3(seg[0], seg[2] + Bed.MATTRESS - 0.03, -half), Vector3(end - seg[0], 0.07, 2 * half)), duvet())
	if out > 0:
		box(carried, AABB(Vector3(x0, y + t, -shape.half), Vector3(out, Bed.MATTRESS - t, 2 * shape.half)), mattress())
		if made:
			box(carried, AABB(Vector3(x0 - 0.02, y + Bed.MATTRESS - 0.03, -shape.half), Vector3(out + 0.02, 0.07, 2 * shape.half)), duvet())
	if not made:
		return
	var head: float = y + (t if under >= rear - x0 - 0.45 else 0.0) + Bed.MATTRESS
	for z in [-half / 2, half / 2]:
		lay.call(AABB(Vector3(rear - 0.45, head, z - 0.33), Vector3(0.4, 0.12, 0.66)), Materials.textile("pillow"))


# The steps a sleeper lies on: (within the mattress, where the board's inner end sits on the slats; from the mattress
# down to the cushion on the pulled-out part). None when no board is left under the mattress, or all of it is.
static func steps(box: float, board: float, p_out: float, t: float) -> Vector2:
	var under := clampf(board - p_out, 0.0, box)
	var within := t if under > 0.005 and under < box - 0.005 else 0.0
	var between := t if p_out > 0.005 and under > 0.005 else 0.0
	return Vector2(within, between)


func place() -> void:
	if shape.is_empty():
		return
	moving.transform = pose(out, angle, shape.x0, shape.length, shape.y)
	build_resting()


# The middle of the front edge, in the stowed flat frame.
static func pull_point(x0: float, top: float, t := Bed.BOARD) -> Vector3:
	return Vector3(x0, top + t / 2, 0)


func box(n: Node3D, b: AABB, mat: Material) -> void:
	var m := MeshInstance3D.new()
	m.mesh = Pulls.box(b.size)
	m.position = b.get_center()
	m.material_override = mat
	if mat == null:
		Materials.ply(m)
	n.add_child(m)


static func mattress() -> Material:
	return Materials.fabric(Color(0.86, 0.86, 0.83))


static func duvet() -> Material:
	return Materials.textile("blanket")


func problems() -> Array:
	if shape.is_empty() or not visible:
		return []
	var fitout: Fitout = bed.van.fitout
	var supports: Array = Fitout.CORRIDOR.filter(fitout.on).map(func(n: String) -> AABB: return fitout.transform_of(n) * fitout.pieces[n].bounds)
	return problems_for(shape.x0, shape.rear - shape.x0, shape.length, shape.sleep, shape.rear - shape.sleep, supports, shape.y)


# What a real build would have to answer for, none of it clamped away. Fully out, the board's end (at end_x) has to
# rest on every support (the corridor cabinets), whose tops have to be at the board's underside y.
static func problems_for(x0: float, box: float, board: float, sleep: float, end_x: float, supports: Array, y: float) -> Array:
	var out_list := []
	if sleep < Bed.MIN_SLEEP:
		out_list.append("bed %.2f m, under %.2f" % [sleep, Bed.MIN_SLEEP])
	if box + board < sleep:
		out_list.append("box %.2f + board %.2f m is %.2f short of %.2f" % [box, board, sleep - box - board, sleep])
	if board > box:
		out_list.append("board %.2f m longer than the box %.2f" % [board, box])
	if end_x >= x0 - 0.005:
		return out_list
	if supports.is_empty():
		out_list.append("nothing under the board's end")
	for s: AABB in supports:
		if s.position.x > end_x + 0.005:
			out_list.append("board's end %.2f m past a cabinet" % (s.position.x - end_x))
		if absf(s.end.y - y) > 0.005:
			out_list.append("cabinet tops at %.3f m, board underside at %.3f" % [s.end.y, y])
	return out_list


# --- grabbing (use mode) ---

func palm(side: String) -> Vector3:
	return to_local(hands.state[side].model.global_position)


func grab(side: String) -> bool:
	if not visible or shape.is_empty() or not held.is_empty():
		return false
	var p := palm(side)
	var t := pose(out, angle, shape.x0, shape.length, shape.y)
	var y: float = shape.y + shape.t
	var edge := Geometry3D.get_closest_point_to_segment(p, t * Vector3(shape.x0, y, -shape.half), t * Vector3(shape.x0, y, shape.half))
	if (t * pull_point(shape.x0, shape.y, shape.t)).distance_to(p) > PULL_R and edge.distance_to(p) > GRAB:
		return false
	held[side] = grip(p, out, angle, shape.y, shape.x0, shape.length)
	speed = 0.0
	hands.rig.pulse(hands.state[side].hand, 0.4, 0.04)
	return true


func release(side: String) -> void:
	held.erase(side)
	dropped_by = side
	on_release.call({"bed_drawer": out / shape.reach if shape.reach > 0 else 0.0})


func _process(delta: float) -> void:
	if shape.is_empty():
		return
	for side in held:
		var d := drag(palm(side), held[side], shape.y, shape.x0, shape.length, shape.reach)
		var was := [out, angle]
		out = shape.reach * d.drawer
		angle = d.angle
		var stopped: bool = (out != was[0] and d.drawer in [0.0, 1.0]) or (angle != was[1] and angle >= MAX_TILT - 1e-4)
		if stopped:
			hands.rig.pulse(hands.state[side].hand, 0.25, 0.03)
		place()
		return
	if angle == 0.0 and speed == 0.0:
		return
	var s := fall({"angle": angle, "speed": speed}, delta, shape.length)
	angle = s.angle
	speed = s.speed
	if s.get("landed", 0.0) > SETTLE and hands and hands.state.has(dropped_by):
		hands.rig.pulse(hands.state[dropped_by].hand, clampf(s.landed / 6, 0.1, 0.6), 0.05)
	moving.transform = pose(out, angle, shape.x0, shape.length, shape.y)
	if angle == 0.0 and speed == 0.0:
		build_resting()
