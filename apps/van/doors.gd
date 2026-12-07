class_name Doors
extends Node3D

# The CAD's locker flaps (hinged at their top edge), cupboard doors (hinged at their rear edge) and cabinet lids
# (hinged at the wall, lifting the aisle edge) open, by the page's
# doors_open toggle or by closing a hand near a door's free edge and swinging it. Each door turns rigidly in the van
# frame after its piece's resize scale, so resized pieces keep undistorted doors.

const GRAB := 0.1
const FLAP_OPEN := deg_to_rad(95.0)
const DOOR_OPEN := deg_to_rad(100.0)
const LID_OPEN := deg_to_rad(100.0)
const SPEED := 4.0
# Let go, a door coasts (Coast) and latches shut on its magnet; a lid's weight closes it unless it's past vertical.
const SPEC := {
	"door": {"lo": 0.0, "friction": 4.0, "bounce": 0.25, "latch": [true, false], "settle": 0.4},
	"flap": {"lo": 0.0, "friction": 4.0, "bounce": 0.25, "latch": [true, false], "settle": 0.4},
	"lid": {"lo": 0.0, "friction": 0.5, "bounce": 0.15, "latch": [false, false], "settle": 0.5},
	"drawer": {"lo": 0.0, "friction": 1.5, "bounce": 0.1, "latch": [true, false], "settle": 0.2},
}
# A hand this close to a door's face, moving into it, pushes it.
const PUSH := 0.04
# The pull's centre, in from the free edge.
const PULL_INSET := 0.04

var van: Node3D
var hands: Hands
var handles: Handles
var list: Array[Dictionary] = []
var held := {}
# Each palm's last position, for pushing.
var palms := {}


func _init(p_van: Node3D, p_hands: Hands, p_handles: Handles, furniture: Node3D) -> void:
	van = p_van
	hands = p_hands
	handles = p_handles
	for m: Node3D in furniture.find_children("*", "Node3D", true, false):
		if m.name.ends_with("_drawer"):
			list.append({"mesh": m, "rest": m.transform, "kind": "drawer", "angle": 0.0, "target": 0.0, "max": m.get_meta("travel"),
					"box": m.transform * Fitout.group_bounds(m)})
			continue
		if not m is MeshInstance3D:
			continue
		var kind := "flap" if "_flap_" in m.name else "door" if m.name.ends_with("_door") else "lid" if m.name.ends_with("_lid") else ""
		if kind:
			list.append({"mesh": m, "rest": m.transform, "kind": kind, "angle": 0.0, "target": 0.0, "max": {"flap": FLAP_OPEN, "door": DOOR_OPEN, "lid": LID_OPEN}[kind]})


# The rotation axis that swings a door's free edge from `closed` (hinge to free edge) toward `out` (into the room).
static func axis(closed: Vector3, out: Vector3) -> Vector3:
	return closed.cross(out).normalized()


# Angle of the palm about the hinge, measured from the closed direction; positive is opening.
static func swing(hinge: Vector3, ax: Vector3, closed: Vector3, palm: Vector3) -> float:
	var v := palm - hinge
	v -= ax * v.dot(ax)
	return atan2(closed.cross(v).dot(ax), closed.dot(v))


# Doors on wall-mounted pieces face the centreline; a door's "room" meta says otherwise. A drawer's "hinge" is its
# front face's centre, closed, and `out` the way it pulls.
func hinge_of(d: Dictionary) -> Dictionary:
	var scale: Transform3D = d.mesh.get_parent().transform
	var b: AABB = scale * (d.box if d.kind == "drawer" else d.rest * d.mesh.get_aabb())
	var c := b.get_center()
	var room: Vector3 = d.mesh.get_meta("room", Vector3(0, 0, -signf(c.z)))
	var i := room.abs().max_axis_index()
	var on_face := func(p: Vector3) -> Vector3:
		p[i] = b.end[i] if room[i] > 0 else b.position[i]
		return p
	var out := room
	var closed := Vector3(-1, 0, 0)
	var at: Vector3 = on_face.call(Vector3(b.end.x, c.y, c.z))
	var reach := b.size.x
	if d.kind == "drawer":
		return {"at": on_face.call(c), "axis": Vector3.RIGHT, "closed": room, "out": room, "reach": 0.0, "half": b.size.x / 2, "scale": scale}
	if d.kind == "flap":
		closed = Vector3.DOWN
		at = on_face.call(Vector3(c.x, b.end.y, c.z))
		reach = b.size.y
	elif d.kind == "lid":
		out = Vector3.UP
		closed = room
		at = Vector3(c.x, b.end.y, b.end.z if room.z < 0 else b.position.z)
		reach = b.size.z
	var ax := axis(closed, out)
	return {"at": at, "axis": ax, "closed": closed, "out": out, "reach": reach, "half": absf(b.size.dot(ax)) / 2, "scale": scale}


# Each door gets a pull of `style` near its free edge, along the hinge, on the room side.
func set_pulls(style: String, on: bool) -> void:
	for d in list:
		if d.has("pull"):
			remove_child(d.pull)
			d.pull.free()
		d.pull = Pulls.make(style, 0.12)
		d.pull.set_meta("on", on)
		add_child(d.pull)
		pose(d)


func set_open(open: bool) -> void:
	for d in list:
		d.target = d.max if open else 0.0
		d.coasting = false


func open_count() -> int:
	return list.filter(func(d: Dictionary) -> bool: return d.angle > 0.05).size()


func release(side: String) -> void:
	if held.has(side):
		var d: Dictionary = held[side].door
		d.v = Coast.velocity(held[side].samples)
		d.coasting = true
		d.by = side
	held.erase(side)


func grab(side: String) -> bool:
	var p := handles.palm(side)
	var best := {}
	var best_d := GRAB
	for d in list:
		if not d.mesh.is_visible_in_tree():
			continue
		var h := hinge_of(d)
		var edge: Vector3 = h.at + h.out * d.angle if d.kind == "drawer" else h.at + h.closed.rotated(h.axis, d.angle) * h.reach
		var dist := Geometry3D.get_closest_point_to_segment(p, edge - h.axis * h.half, edge + h.axis * h.half).distance_to(p)
		if dist < best_d and not held.values().any(func(g: Dictionary) -> bool: return is_same(g.door, d)):
			best = d
			best_d = dist
	if best.is_empty():
		return false
	var h := hinge_of(best)
	held[side] = {"door": best, "offset": 0.0 if best.kind == "drawer" else best.angle - swing(h.at, h.axis, h.closed, p), "samples": [],
			"start": p, "q0": best.angle}
	best.coasting = false
	hands.rig.pulse(hands.state[side].hand, 0.4, 0.04)
	return true


func _process(delta: float) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	for side in held:
		var g: Dictionary = held[side]
		var h := hinge_of(g.door)
		var p := handles.palm(side)
		var was: float = g.door.angle
		if g.door.kind == "drawer":
			g.door.angle = clampf(g.q0 + (p - g.start).dot(h.out), 0.0, g.door.max)
		else:
			g.door.angle = clampf(wrapf(swing(h.at, h.axis, h.closed, p) + g.offset, -PI, PI), 0.0, g.door.max)
		Coast.record(g.samples, now, g.door.angle)
		if g.door.angle != was and g.door.angle in [0.0, g.door.max]:
			hands.rig.pulse(hands.state[side].hand, 0.25, 0.03)
	push(delta)
	for d in list:
		if held.values().any(func(g: Dictionary) -> bool: return is_same(g.door, d)):
			pose(d)
			continue
		if not d.get("coasting", false):
			d.angle = move_toward(d.angle, d.target, SPEED * delta)
			pose(d)
			continue
		var r := Coast.step(d.angle, d.v, delta, weight(d), coast_spec(d))
		d.angle = r.q
		d.v = r.v
		if r.event and hands.state.has(d.by):
			hands.rig.pulse(hands.state[d.by].hand, 0.5 if r.event == "latch" else 0.3, 0.04)
		if r.rest:
			d.coasting = false
			d.target = d.angle
		pose(d)


func coast_spec(d: Dictionary) -> Dictionary:
	return SPEC[d.kind].merged({"hi": d.max})


func weight(d: Dictionary) -> float:
	return Coast.lid_weight(d.angle, hinge_of(d).reach) if d.kind == "lid" else 0.0


# A free hand touching a door's face and moving into it sets the door going at least as fast as the hand.
func push(delta: float) -> void:
	for side in ["left", "right"]:
		if not hands.state.has(side) or held.has(side):
			palms.erase(side)
			continue
		var p := handles.palm(side)
		var last: Vector3 = palms.get(side, p)
		palms[side] = p
		if delta <= 0:
			continue
		for d in list:
			if d.kind == "drawer" or not d.mesh.is_visible_in_tree() or held.values().any(func(g: Dictionary) -> bool: return is_same(g.door, d)):
				continue
			var w := pushed(hinge_of(d), d.angle, p, (p - last) / delta)
			if w == 0.0 or (w > 0 and d.angle >= d.max) or (w < 0 and d.angle <= 0.0):
				continue
			var v: float = d.v if d.get("coasting", false) else 0.0
			if absf(w) > absf(v) or signf(w) != signf(v):
				d.v = w
				d.coasting = true
				d.by = side


# The door's angular speed a palm at p moving at `vel` gives it, if it's touching the face and moving into it.
static func pushed(h: Dictionary, angle: float, p: Vector3, vel: Vector3) -> float:
	var edge: Vector3 = h.closed.rotated(h.axis, angle)
	var opening: Vector3 = h.axis.cross(edge)
	var r: Vector3 = p - h.at
	var along := r.dot(edge)
	var off := r.dot(opening)
	if along < 0.05 or along > h.reach or absf(r.dot(h.axis)) > h.half or absf(off) > PUSH:
		return 0.0
	var into := vel.dot(opening)
	if signf(into) == signf(off) or into == 0.0:
		return 0.0
	return into / along


func pose(d: Dictionary) -> void:
	var h := hinge_of(d)
	if d.kind == "drawer":
		d.mesh.transform = d.rest.translated(h.scale.basis.inverse() * (h.out * d.angle))
		if d.has("pull"):
			d.pull.visible = d.pull.get_meta("on") and d.mesh.is_visible_in_tree()
			d.pull.transform = Pulls.frame(h.at + h.out * d.angle, h.axis, h.out)
		return
	var turn := Basis(h.axis, d.angle)
	var r := Transform3D(turn, h.at - turn * h.at)
	d.mesh.transform = h.scale.affine_inverse() * r * h.scale * d.rest
	if not d.has("pull"):
		return
	d.pull.visible = d.pull.get_meta("on") and d.mesh.is_visible_in_tree()
	var edge: Vector3 = h.at + h.closed.rotated(h.axis, d.angle) * (h.reach - PULL_INSET)
	d.pull.transform = Pulls.frame(edge, h.axis, turn * h.out)
