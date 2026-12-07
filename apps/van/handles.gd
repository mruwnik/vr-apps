class_name Handles
extends Node3D

# Knobs on each furniture piece's free faces; grabbing one and pulling resizes the piece along that axis.

const RANGE := 0.08
const KNOB := 0.02
const IDLE := Color(0.1, 0.55, 0.95)
const NEAR := Color(1.0, 0.85, 0.1)
const LENGTH_LIMITS := Vector2(0.1, Vehicles.LONGEST)
const DEPTH_LIMITS := Vector2(0.05, 1.8)

var fitout: Fitout
var hands: Hands
var list: Array[Dictionary] = []
var drags := {}
# Knobs only show and take grabs in edit mode.
var active := true
# One per hand, by the knob it holds.
var labels := {}


func _init(p_fitout: Fitout, p_hands: Hands) -> void:
	fitout = p_fitout
	hands = p_hands
	for name in fitout.pieces:
		for h in specs(fitout.pieces[name].bounds, fitout.pieces[name].anchor, name):
			h.node = knob()
			add_child(h.node)
			list.append(h)
	fitout.van.http.route("/handles", func(_q: Dictionary) -> Dictionary:
		return {"handles": list.map(func(h: Dictionary) -> Dictionary:
			var p := to_global(position_of(h))
			return {"piece": h.piece, "kind": h.kind, "position": [p.x, p.y, p.z], "hand": drags.keys().filter(func(s: String) -> bool: return drags[s].handle == h)}),
			"range": RANGE})


# Free faces of a piece: along x opposite the anchor, depth opposite the wall (both z faces for a centreline piece).
static func specs(b: AABB, anchor: Vector3, piece: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = [{"piece": piece, "kind": "along", "outward": signf(b.get_center().x - anchor.x), "mult": 1.0, "bounds": b, "anchor": anchor}]
	var outwards := [signf(b.get_center().z - anchor.z)] if anchor.z != 0 else [1.0, -1.0]
	for o in outwards:
		out.append({"piece": piece, "kind": "depth", "outward": o, "mult": 1.0 if anchor.z != 0 else 2.0, "bounds": b, "anchor": anchor})
	return out


# The middle of a free face on the CAD bounds; the piece's placement carries it along.
static func face_point(b: AABB, kind: String, outward: float) -> Vector3:
	var p := b.get_center()
	if kind == "along":
		p.x = b.end.x if outward > 0 else b.position.x
	else:
		p.z = b.end.z if outward > 0 else b.position.z
	return p


static func label(h: Dictionary, size: Dictionary) -> String:
	if h.kind == "along":
		return "%s along %.2f m" % [h.piece, size.length]
	return "%s %s %.2f m" % [h.piece, "across" if h.mult > 1 else "out from the wall", size.depth]


static func dragged(start: float, moved: float, outward: float, mult: float, limits: Vector2) -> float:
	return clampf(start + outward * mult * moved, limits.x, limits.y)


func position_of(h: Dictionary) -> Vector3:
	return fitout.transform_of(h.piece) * face_point(h.bounds, h.kind, h.outward)


# In the interior's frame (mirrored in one layout), where the pieces and their faces are defined.
func palm(side: String) -> Vector3:
	return to_local(hands.state[side].model.global_position)


func nearest(p: Vector3, taken: Array) -> Dictionary:
	var best := {}
	var best_d := RANGE
	for h in list:
		var d := position_of(h).distance_to(p)
		if d < best_d and not taken.has(h) and fitout.on(h.piece):
			best = h
			best_d = d
	return best


func axis_of(h: Dictionary) -> int:
	return Vector3.AXIS_X if h.kind == "along" else Vector3.AXIS_Z


func release(side: String) -> void:
	if drags.erase(side):
		fitout.save_settings()


func grab(side: String) -> bool:
	var taken := drags.values().map(func(d: Dictionary) -> Dictionary: return d.handle)
	var p := palm(side)
	var h := nearest(p, taken)
	if h.is_empty():
		return false
	drags[side] = {"handle": h, "start": p[axis_of(h)], "size": fitout.size_of(h.piece)}
	hands.rig.pulse(hands.state[side].hand, 0.4, 0.04)
	return true


func _process(_delta: float) -> void:
	for side in drags:
		var d: Dictionary = drags[side]
		var h: Dictionary = d.handle
		var moved: float = palm(side)[axis_of(h)] - d.start
		var length: float = d.size.length
		var depth: float = d.size.depth
		if h.kind == "along":
			length = dragged(length, moved, h.outward, h.mult, LENGTH_LIMITS)
		else:
			depth = dragged(depth, moved, h.outward, h.mult, DEPTH_LIMITS)
		fitout.resize(h.piece, length, depth)
		var tag: Label3D = labels.get(side) if labels.has(side) else tag_label()
		labels[side] = tag
		tag.text = label(h, {"length": length, "depth": depth})
		tag.position = position_of(h) + Vector3.UP * 0.06
	for side in labels:
		labels[side].visible = drags.has(side)
	var held := drags.values().map(func(d: Dictionary) -> Dictionary: return d.handle)
	var palms := hands.state.keys().map(palm)
	for h in list:
		h.node.visible = active and fitout.on(h.piece)
		h.node.position = position_of(h)
		var lit: bool = held.has(h) or palms.any(func(p: Vector3) -> bool: return p.distance_to(h.node.position) < RANGE)
		h.node.material_override.albedo_color = NEAR if lit else IDLE


func tag_label() -> Label3D:
	var l := Label3D.new()
	l.pixel_size = 0.0006
	l.font_size = 48
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.outline_size = 8
	add_child(l)
	return l


func knob() -> MeshInstance3D:
	var s := SphereMesh.new()
	s.radius = KNOB
	s.height = 2 * KNOB
	var m := MeshInstance3D.new()
	m.mesh = s
	var mat := StandardMaterial3D.new()
	mat.albedo_color = IDLE
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.material_override = mat
	return m
