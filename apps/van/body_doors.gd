class_name BodyDoors
extends Node3D

# The sliding door and the rear barn doors as panels with thickness. The sliding door fills its opening, steps out
# and runs back along the outside; the rear leaves cover the frame and swing out on hinges at the body's rear corners
# to 90, 180 or 270 degrees. Opened by the page's amounts or by closing a hand on a door's free edge and pulling.
# Built right-hand drive in the interior frame like everything else.

const T := 0.05
const GAP := 0.005
# The sliding door's step out before it runs back, and the share of its travel spent stepping.
const POP := 0.07
const POP_SHARE := 0.12
const SWINGS := {"90°": 90, "180°": 180, "270°": 270}
# Guessed from photos: x and y of the sliding door's window, z (from the centre) and y of the rear doors' windows.
const SLIDING_WINDOW := [Vector2(0.12, 1.08), Vector2(0.98, 1.5)]
const REAR_WINDOW := [Vector2(0.08, 0.65), Vector2(1.0, 1.6)]
const REAR_OVERLAP := 0.08
const GRAB := 0.12
# A pull is grabbed from this close; the free edge (GRAB) is the fallback.
const PULL_R := 0.1
const KEYS := ["sliding_door_open", "rear_door_kerb_open", "rear_door_driver_open"]
# Let go, the doors coast (Coast): the heavy slider runs on to its catch at either end, the leaves swing to their
# stop and latch shut. Friction in m/s² along the track or rad/s² about the hinge.
const SLIDE_FRICTION := 0.35
const LEAF_FRICTION := 2.0

var walls: Walls
var shell: Dictionary
var side: float
var slider := Node3D.new()
# Kerb side (the sliding door's), then driver side.
var leaves: Array[Node3D] = [Node3D.new(), Node3D.new()]
var amounts := [0.0, 0.0, 0.0]
var swing := 180.0
var windows := [false, true]
var hands: Hands
var on_release: Callable
var held := {}
var pulls := {}
var show_pulls := true
# Door index -> {"v": speed in amount/s, "by": the hand that let it go}, while coasting.
var coasting := {}


func _init(p_walls: Walls) -> void:
	name = "BodyDoors"
	walls = p_walls
	shell = walls.shell
	side = walls.sliding_side
	for n in [slider] + leaves:
		add_child(n)
	build()


static func schema() -> Array:
	var g := "body doors"
	return [
		{"key": KEYS[0], "group": g, "label": "sliding door open", "type": "float", "min": 0.0, "max": 1.0, "default": 0.0},
		{"key": KEYS[1], "group": g, "label": "rear door open, kerb side", "type": "float", "min": 0.0, "max": 1.0, "default": 0.0},
		{"key": KEYS[2], "group": g, "label": "rear door open, driver side", "type": "float", "min": 0.0, "max": 1.0, "default": 0.0},
		{"key": "rear_door_swing", "group": g, "label": "rear doors open to", "type": "choice", "options": SWINGS.keys(), "default": "270°"},
		{"key": "sliding_door_window", "group": g, "label": "sliding door window", "type": "bool", "default": false},
		{"key": "rear_door_windows", "group": g, "label": "rear door windows", "type": "bool", "default": true},
	]


func apply(s: Dictionary) -> void:
	if windows != [s.sliding_door_window, s.rear_door_windows]:
		windows = [s.sliding_door_window, s.rear_door_windows]
		build()
	show_pulls = s.handles
	for n in pulls.values():
		n.visible = show_pulls
	set_amounts(s[KEYS[0]], s[KEYS[1]], s[KEYS[2]], SWINGS[s.rear_door_swing])


func set_amounts(sliding: float, kerb: float, driver: float, p_swing: float) -> void:
	if [sliding, kerb, driver] != amounts:
		coasting.clear()
	amounts = [sliding, kerb, driver]
	swing = p_swing
	pose()


func pose() -> void:
	slider.position = slide_offset(amounts[0], shell.sliding_door.x_rear - shell.sliding_door.x_front) * Vector3(1, 1, side)
	for i in 2:
		var s: float = side if i == 0 else -side
		var h := hinge(s)
		var turn := Basis(Vector3.UP, -s * deg_to_rad(swing) * amounts[i + 1])
		leaves[i].transform = Transform3D(turn, h - turn * h)


# Whether the fully or partly open sliding door runs into the kerb-side rear leaf, in plan.
func clash() -> String:
	var plan := func(n: Node3D) -> PackedVector2Array:
		var b := AABB()
		for m in n.get_children().filter(func(c: Node) -> bool: return c is MeshInstance3D):
			b = m.get_aabb() if b.size == Vector3.ZERO else b.merge(m.get_aabb())
		var out := PackedVector2Array()
		for k in [0, 1, 5, 4]:
			var c := n.transform * b.get_endpoint(k)
			out.append(Vector2(c.x, c.z))
		return out
	return "sliding door hits the kerb-side rear door" if overlap(plan.call(slider), plan.call(leaves[0])) else ""


# Separating axes of two convex quads.
static func overlap(a: PackedVector2Array, b: PackedVector2Array) -> bool:
	for poly in [a, b]:
		for i in poly.size():
			var e: Vector2 = poly[(i + 1) % poly.size()] - poly[i]
			var n := Vector2(-e.y, e.x)
			var pa := Array(a).map(func(p: Vector2) -> float: return p.dot(n))
			var pb := Array(b).map(func(p: Vector2) -> float: return p.dot(n))
			if pa.max() <= pb.min() + 1e-4 or pb.max() <= pa.min() + 1e-4:
				return false
	return true


# Out of the opening by POP first, then back along the van by up to the opening's width.
static func slide_offset(open: float, width: float) -> Vector3:
	if open < POP_SHARE:
		return Vector3(0, 0, POP * open / POP_SHARE)
	return Vector3(width * (open - POP_SHARE) / (1 - POP_SHARE), 0, POP)


static func slide_amount(offset: Vector3, width: float) -> float:
	if offset.x <= 0:
		return clampf(offset.z / POP, 0, 1) * POP_SHARE
	return clampf(POP_SHARE + offset.x / width * (1 - POP_SHARE), 0, 1)


# On the leaf's outer face at the body's widest, so a leaf swung past 180° lies along the side.
func hinge(s: float) -> Vector3:
	return Vector3(shell.floor_length + shell.exterior.end_thickness + T, 0, s * shell.exterior.body_width / 2)


func build() -> void:
	for n in [slider] + leaves:
		for c in n.get_children():
			n.remove_child(c)
			c.free()
	add_meshes(slider, sliding_cells())
	for i in 2:
		add_meshes(leaves[i], leaf_cells(side if i == 0 else -side))
	pulls.clear()
	for spec in pull_specs():
		var n := Pulls.make(spec.style, spec.length)
		n.transform = spec.at
		n.visible = show_pulls
		([slider] + leaves)[spec.door].add_child(n)
		pulls[spec.name] = n


# Where a Sprinter has them (positions guessed from photos), in each door's closed frame. Inside ones are recessed, so
# they clear the body when the sliding door runs back or a leaf folds against the side.
func pull_specs() -> Array:
	var x: float = shell.sliding_door.x_front + GAP + 0.12
	var outer := walls.section(walls.skin, 0.4)
	var inner := walls.section(walls.skin, 0.9)
	var back: float = shell.floor_length + shell.exterior.end_thickness
	return [
		{"name": "sliding door outside", "door": 0, "outside": true, "style": "bar", "length": 0.2,
				"at": Pulls.frame(Vector3(x, outer.x, side * outer.y), Vector3.RIGHT, Vector3(0, 0, side))},
		{"name": "sliding door inside", "door": 0, "outside": false, "style": "finger hole", "length": 0.14,
				"at": Pulls.frame(Vector3(x, inner.x, side * (inner.y - T)), Vector3.RIGHT, Vector3(0, 0, -side))},
		{"name": "rear door outside", "door": 1, "outside": true, "style": "bar", "length": 0.2,
				"at": Pulls.frame(Vector3(back + T, 0.45, side * 0.16), Vector3.BACK, Vector3.RIGHT)},
		{"name": "rear door release", "door": 2, "outside": false, "style": "finger hole", "length": 0.12,
				"at": Pulls.frame(Vector3(back, 0.9, -side * 0.12), Vector3.BACK, Vector3.LEFT)},
	]


func add_meshes(n: Node3D, cells: Array) -> void:
	var inner := SurfaceTool.new()
	inner.begin(Mesh.PRIMITIVE_TRIANGLES)
	var outer := SurfaceTool.new()
	outer.begin(Mesh.PRIMITIVE_TRIANGLES)
	Walls.slab(cells, inner, outer)
	for pair in [[inner, Materials.wall()], [outer, Materials.metal()]]:
		pair[0].generate_normals()
		var m := MeshInstance3D.new()
		m.mesh = pair[0].commit()
		m.material_override = pair[1]
		n.add_child(m)


# Rows on the skin's own vertices (so the panel matches the hole's edges) plus the window's; the inner face T in.
func sliding_cells() -> Array:
	var door: Dictionary = shell.sliding_door
	var head: float = door.head_height_high_roof
	var win: bool = windows[0]
	var ys: Array = walls.steel.map(func(p: Vector2) -> float: return p.x).filter(func(y: float) -> bool: return y > GAP and y < head)
	ys += [GAP, head] + ([SLIDING_WINDOW[1].x, SLIDING_WINDOW[1].y] if win else [])
	ys.sort()
	var x0: float = door.x_front + GAP
	var xs := [x0, x0 + SLIDING_WINDOW[0].x, x0 + SLIDING_WINDOW[0].y, door.x_rear - GAP] if win else [x0, door.x_rear - GAP]
	var cells := []
	for r in ys.size() - 1:
		var a := walls.section(walls.skin, ys[r])
		var b := walls.section(walls.skin, ys[r + 1])
		for c in xs.size() - 1:
			if win and c == 1 and ys[r] >= SLIDING_WINDOW[1].x and ys[r + 1] <= SLIDING_WINDOW[1].y:
				continue
			var at := func(p: Vector2, x: float, inset: float) -> Vector3: return Vector3(x, p.x, side * (p.y - inset))
			cells.append([[at.call(a, xs[c], T), at.call(a, xs[c + 1], T), at.call(b, xs[c + 1], T), at.call(b, xs[c], T)],
					[at.call(a, xs[c], 0), at.call(a, xs[c + 1], 0), at.call(b, xs[c + 1], 0), at.call(b, xs[c], 0)]])
	return cells


# From the centreline (less half the gap) out to the skin, up past the opening's head; in the rear plane behind the frame.
func leaf_cells(s: float) -> Array:
	var top: float = shell.rear_doors.opening_height + REAR_OVERLAP
	var win: bool = windows[1]
	var ys: Array = walls.skin.map(func(p: Vector2) -> float: return p.x).filter(func(y: float) -> bool: return y > GAP and y < top)
	ys += [GAP, top] + ([REAR_WINDOW[1].x, REAR_WINDOW[1].y] if win else [])
	ys.sort()
	var x: float = shell.floor_length + shell.exterior.end_thickness
	var cells := []
	for r in ys.size() - 1:
		var y0: float = ys[r]
		var y1: float = ys[r + 1]
		var zs := [[GAP / 2, GAP / 2], [REAR_WINDOW[0].x, REAR_WINDOW[0].x], [REAR_WINDOW[0].y, REAR_WINDOW[0].y]] if win else [[GAP / 2, GAP / 2]]
		zs.append([Bed.half_width(walls.skin, y0), Bed.half_width(walls.skin, y1)])
		for c in zs.size() - 1:
			if win and c == 1 and y0 >= REAR_WINDOW[1].x and y1 <= REAR_WINDOW[1].y:
				continue
			var at := func(dx: float, y: float, z: float) -> Vector3: return Vector3(x + dx, y, s * z)
			cells.append([[at.call(0, y0, zs[c][0]), at.call(0, y0, zs[c + 1][0]), at.call(0, y1, zs[c + 1][1]), at.call(0, y1, zs[c][1])],
					[at.call(T, y0, zs[c][0]), at.call(T, y0, zs[c + 1][0]), at.call(T, y1, zs[c + 1][1]), at.call(T, y1, zs[c][1])]])
	return cells


# --- grabbing (use mode); `on_release(values)` saves the amounts ---

func watch(p_hands: Hands, p_on_release: Callable) -> void:
	hands = p_hands
	on_release = p_on_release


func palm(hand: String) -> Vector3:
	return to_local(hands.state[hand].model.global_position)


# The vertical free edge each door is pulled by, where it is now: the sliding door's front edge, a leaf's centre edge.
func edges() -> Array:
	var door: Dictionary = shell.sliding_door
	var z := side * (Bed.half_width(walls.skin, 1.0) - T / 2)
	var out := [[slider.transform * Vector3(door.x_front, 0.4, z), slider.transform * Vector3(door.x_front, 1.6, z)]]
	var x: float = shell.floor_length + shell.exterior.end_thickness + T / 2
	for i in 2:
		out.append([leaves[i].transform * Vector3(x, 0.3, 0), leaves[i].transform * Vector3(x, 1.7, 0)])
	return out


func release(hand: String) -> void:
	if not held.has(hand):
		return
	var g: Dictionary = held[hand]
	held.erase(hand)
	coasting[g.door] = {"v": Coast.velocity(g.samples), "by": hand}
	settle()


func save() -> void:
	on_release.call({KEYS[0]: amounts[0], KEYS[1]: amounts[1], KEYS[2]: amounts[2]})


# In amount units: the slider's travel is its width, a leaf's is its swing.
func coast_spec(door: int) -> Dictionary:
	if door == 0:
		var width: float = shell.sliding_door.x_rear - shell.sliding_door.x_front
		return {"lo": 0.0, "hi": 1.0, "friction": SLIDE_FRICTION / width, "bounce": 0.0, "latch": [true, true], "settle": 0.0}
	var travel := deg_to_rad(swing)
	return {"lo": 0.0, "hi": 1.0, "friction": LEAF_FRICTION / travel, "bounce": 0.2, "latch": [true, false], "settle": 0.4 / travel}


# Saves once nothing is held or coasting.
func settle() -> void:
	if held.is_empty() and coasting.is_empty():
		save()


func grab(hand: String) -> bool:
	var p := palm(hand)
	var free := func(i: int) -> bool: return not held.values().any(func(g: Dictionary) -> bool: return g.door == i)
	var best := -1
	var best_d := PULL_R
	for spec in pull_specs():
		var d: float = (([slider] + leaves)[spec.door].transform * spec.at.origin).distance_to(p)
		if show_pulls and d < best_d and free.call(spec.door):
			best = spec.door
			best_d = d
	var e := edges() if best < 0 else []
	best_d = GRAB
	for i in e.size():
		var d := Geometry3D.get_closest_point_to_segment(p, e[i][0], e[i][1]).distance_to(p)
		if d < best_d and free.call(i):
			best = i
			best_d = d
	if best < 0:
		return false
	coasting.erase(best)
	held[hand] = {"door": best, "palm": p, "amount": amounts[best], "samples": []}
	hands.rig.pulse(hands.state[hand].hand, 0.4, 0.04)
	return true


func dragged(g: Dictionary, p: Vector3) -> float:
	if g.door == 0:
		var width: float = shell.sliding_door.x_rear - shell.sliding_door.x_front
		var moved: Vector3 = (p - g.palm) * Vector3(1, 0, side)
		return slide_amount(slide_offset(g.amount, width) + moved, width)
	var s: float = side if g.door == 1 else -side
	var h := hinge(s)
	var ax := Vector3.UP * -s
	var closed := Vector3(0, 0, -s)
	var start := Doors.swing(h, ax, closed, g.palm)
	return clampf(g.amount + wrapf(Doors.swing(h, ax, closed, p) - start, -PI, PI) / deg_to_rad(swing), 0, 1)


func _process(delta: float) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	for hand in held:
		var g: Dictionary = held[hand]
		var was: float = amounts[g.door]
		amounts[g.door] = dragged(g, palm(hand))
		Coast.record(g.samples, now, amounts[g.door])
		if amounts[g.door] != was and amounts[g.door] in [0.0, 1.0]:
			hands.rig.pulse(hands.state[hand].hand, 0.25, 0.03)
	for door in coasting.keys():
		var c: Dictionary = coasting[door]
		var r := Coast.step(amounts[door], c.v, delta, 0.0, coast_spec(door))
		amounts[door] = r.q
		c.v = r.v
		if r.event and hands.state.has(c.by):
			hands.rig.pulse(hands.state[c.by].hand, 0.6 if r.event == "latch" else 0.35, 0.05)
		if r.rest:
			coasting.erase(door)
			settle()
	if not held.is_empty() or not coasting.is_empty():
		pose()
