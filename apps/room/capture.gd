class_name RoomCapture
extends RefCounted

# The room app's measurements, in stage space, in any order: `mode` says what the trigger does, select() picks it
# (the app's floating buttons), and finishing one suggests the next unfinished one. Redoing a finished mode starts it
# afresh at its first new mark. press, release and undo return what happened, for the app's feedback.
#   floor:     touch the floor with a wand; two touches within 2 cm set it. Boundary touches near the floor count too.
#   boundary:  touch the floor at each corner (or hold the trigger and walk the edge); touching the first corner again
#              closes it.
#   forward:   face the way that should be forward and pull the trigger.
#   obstacles: hold the trigger and trace a desk's top edge, once per piece.

const MODES := ["floor", "boundary", "forward", "obstacles"]
const SPACING := 0.03
const TOLERANCE := 0.05
const CLOSE := 0.3
# A boundary touch counts for the floor when the wand's lowest point is this far below the head.
const FLOOR_DROP := 1.0
const AGREE := 0.02

var mode := "floor"
var fresh := false
var floor_touches: Array = []
var corners: Array = []
var closed := false
var desks: Array = []
var forward := Vector3.ZERO
var forward_at := Vector2.ZERO
# side -> the stroke being drawn: {"points": [Vector2], "top": float, "floor": Vector3 or null}
var strokes := {}


func select(m: String) -> void:
	mode = m
	fresh = true
	strokes.clear()


func done(m: String) -> bool:
	match m:
		"floor": return agreeing().size() >= 2
		"boundary": return closed
		"forward": return forward != Vector3.ZERO
		"obstacles": return not desks.is_empty()
	return false


func can_save() -> bool:
	return not is_nan(floor_y())


func suggest() -> void:
	for m in MODES:
		if not done(m):
			select(m)
			fresh = false
			return


static func flat(p: Vector3) -> Vector2:
	return Vector2(p.x, p.z)


static func lowest_point(hand: Transform3D) -> Vector3:
	return Vector3(hand.origin.x, Room.lowest(hand), hand.origin.z)


# A fresh start on a finished mode clears it.
func restart_if_fresh() -> void:
	if not fresh:
		return
	fresh = false
	if not done(mode):
		return
	match mode:
		"floor": floor_touches.clear()
		"boundary":
			corners.clear()
			closed = false


func press(side: String, hand: Transform3D, head: Transform3D) -> String:
	restart_if_fresh()
	match mode:
		"floor":
			floor_touches.append(lowest_point(hand))
			if not done("floor"):
				return "floor 1/2"
			suggest()
			return "floor"
		"boundary":
			if closed:
				return "already closed"
			var low := lowest_point(hand)
			var touch: Variant = low if head.origin.y - low.y >= FLOOR_DROP else null
			if corners.size() >= 3 and flat(hand.origin).distance_to(corners[0].points[0]) < CLOSE:
				if touch != null:
					floor_touches.append(touch)
				return close()
			strokes[side] = {"points": [flat(hand.origin)], "top": hand.origin.y, "floor": touch}
			corners.append(strokes[side])
			return "corner"
		"forward":
			var f := -head.basis.z
			forward = Vector3(f.x, 0, f.z).normalized() if Vector2(f.x, f.z).length() > 0.1 else Vector3.FORWARD
			forward_at = flat(head.origin)
			suggest()
			return "forward"
		"obstacles":
			strokes[side] = {"points": [flat(hand.origin)], "top": hand.origin.y, "floor": null}
	return ""


func hold(side: String, hand: Transform3D) -> void:
	if not strokes.has(side):
		return
	var s: Dictionary = strokes[side]
	s.top = maxf(s.top, hand.origin.y)
	if flat(hand.origin).distance_to(s.points[-1]) >= SPACING:
		s.points.append(flat(hand.origin))


func release(side: String) -> String:
	if not strokes.has(side):
		return ""
	var s: Dictionary = strokes[side]
	strokes.erase(side)
	var length := 0.0
	for i in range(1, s.points.size()):
		length += s.points[i].distance_to(s.points[i - 1])
	match mode:
		"boundary":
			var back_home: bool = s.points[-1].distance_to(corners[0].points[0]) < CLOSE
			if length > 4 * CLOSE and back_home and boundary_stage().size() >= 3:
				return close()
		"obstacles":
			if Room.simplify(s.points, TOLERANCE).size() < 3:
				return "trace an edge"
			desks.append(s)
			return "obstacle"
	return ""


func close() -> String:
	if Room.crosses(boundary_stage()):
		return "crosses"
	closed = true
	suggest()
	return "closed"


func undo() -> String:
	fresh = false
	match mode:
		"floor":
			if not floor_touches.is_empty():
				floor_touches = floor_touches.slice(0, -1)
				return "undo"
		"boundary":
			if closed:
				closed = false
				return "undo"
			if not corners.is_empty():
				corners = corners.slice(0, -1)
				return "undo"
		"forward":
			if forward != Vector3.ZERO:
				forward = Vector3.ZERO
				return "undo"
		"obstacles":
			if not desks.is_empty():
				desks = desks.slice(0, -1)
				return "undo"
	return "nothing"


func touches() -> Array:
	return floor_touches + corners.map(func(s: Dictionary) -> Variant: return s.floor).filter(func(t: Variant) -> bool: return t != null)


# Touches within 5 cm of the lowest (a corner touched from above does not lift the floor), and of those the ones
# within AGREE of their median.
func agreeing() -> Array:
	var ys: Array = touches().map(func(t: Vector3) -> float: return t.y)
	if ys.is_empty():
		return []
	var lowest: float = ys.min()
	var near := ys.filter(func(y: float) -> bool: return y < lowest + 0.05)
	var mid := Room.fit_floor(near)
	return near.filter(func(y: float) -> bool: return absf(y - mid) <= AGREE)


func floor_y() -> float:
	var ys := agreeing()
	return Room.fit_floor(ys) if not ys.is_empty() else NAN


func boundary_stage() -> Array:
	var all: Array = corners.reduce(func(a: Array, s: Dictionary) -> Array: return a + s.points, [])
	return Room.simplify(all, TOLERANCE)


func obstacles_stage() -> Array:
	return desks.map(func(s: Dictionary) -> Dictionary: return {"outline": Room.simplify(s.points, TOLERANCE), "top": s.top})


func config() -> Dictionary:
	var b := boundary_stage() if closed else []
	return Room.from_capture(floor_y(), forward if forward != Vector3.ZERO else Vector3.FORWARD, b, obstacles_stage(),
			forward_at).merged({"source": "room app, %s" % Time.get_datetime_string_from_system()})
