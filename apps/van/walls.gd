class_name Walls
extends Node3D

# The body as closed slabs: the steel from the drawings' cross-section, the outer skin offset out from it to the
# drawings' body width and roof, and the lining `insulation` in from it. Everything inside references the lining.
# Profiles are (y, half_width) pairs, built right-hand drive like the rest of the interior.

const BELT_Y := 0.95
const WINDOW_TOP_Y := 1.45
const SILL_DEPTH := 0.03

var shell: Dictionary
var steel: Array[Vector2]
# Shared by reference with Bed and Fitout, so it is updated in place.
var lined: Array[Vector2]
var skin: Array[Vector2]
var normals: Array[Vector2]
var sliding_side: float
var insulation := -1.0


func _init(p_shell: Dictionary, p_steel: Array[Vector2], p_sliding_side: float) -> void:
	name = "Walls"
	shell = p_shell
	steel = p_steel
	sliding_side = p_sliding_side
	normals = vertex_normals(steel)
	var widest: float = steel.reduce(func(m: float, p: Vector2) -> float: return maxf(m, p.y), 0.0)
	var ex: Dictionary = shell.exterior
	skin = offset(steel, normals, Vector2(ex.roof_above_floor - steel[-1].x, ex.body_width / 2 - widest))
	lined = steel.duplicate()
	set_insulation(0.0)


func set_insulation(t: float) -> void:
	if t == insulation:
		return
	insulation = t
	var l := offset(steel, normals, -Vector2(t, t))
	# Thick lining folds the tightly curved roof shoulder over itself by a fraction of a mm; keep it sorted by y.
	for i in l.size():
		lined[i] = Vector2(maxf(l[i].x, lined[i - 1].x if i > 0 else -INF), l[i].y)
	for c in get_children():
		remove_child(c)
		c.free()
	build()


# Outward unit normals in the (y, half_width) plane, lengthened at bends so offset strips keep their thickness.
# The floor edge only moves sideways and the roof centre only up, so the halves meet and stand on the floor.
static func vertex_normals(p: Array[Vector2]) -> Array[Vector2]:
	var seg: Array[Vector2] = []
	for i in p.size() - 1:
		var d := p[i + 1] - p[i]
		seg.append(Vector2(-d.y, d.x).normalized())
	var out: Array[Vector2] = [Vector2(0, 1)]
	for i in range(1, p.size() - 1):
		var n := (seg[i - 1] + seg[i]).normalized()
		out.append(n / maxf(n.dot(seg[i]), 0.5))
	out.append(Vector2(1, 0))
	return out


# Each vertex moved along its normal, by t.x per unit of its upward part and t.y per unit of its sideways part.
static func offset(p: Array[Vector2], n: Array[Vector2], t: Vector2) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for i in p.size():
		out.append(p[i] + n[i] * t)
	return out


# Where profile `p` is at the height steel has `y` (p and steel share their vertex indices).
func section(p: Array[Vector2], y: float) -> Vector2:
	var i := clampi(steel.find_custom(func(v: Vector2) -> bool: return v.x > y), 1, steel.size() - 1)
	return p[i - 1].lerp(p[i], inverse_lerp(steel[i - 1].x, steel[i].x, y))


func cab_roof() -> float:
	return shell.cab.windscreen.top[1]


func cab_half_width() -> float:
	return steel[roof_from()].y


func roof_from() -> int:
	return steel.find_custom(func(p: Vector2) -> bool: return is_equal_approx(p.x, cab_roof()))


func build() -> void:
	var inner := SurfaceTool.new()
	inner.begin(Mesh.PRIMITIVE_TRIANGLES)
	var outer := SurfaceTool.new()
	outer.begin(Mesh.PRIMITIVE_TRIANGLES)
	slab(body_cells() + cab_cells(), inner, outer)
	nose(outer)
	inner.generate_normals()
	outer.generate_normals()
	add_child(mesh(Materials.shell(inner.commit(), surface)))
	var painted := mesh(outer.commit())
	painted.material_override = Materials.metal()
	add_child(painted)
	for sill in sills():
		var box := BoxMesh.new()
		box.size = sill.size
		var node := mesh(box)
		node.position = sill.get_center()
		node.material_override = Materials.metal()
		add_child(node)


func mesh(m: Mesh) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = m
	return node


# Cargo walls and roof (lined), the high roof over the cab and its windscreen header (bare steel), the rear frame.
func body_cells() -> Array:
	var length: float = shell.floor_length
	var end: float = shell.exterior.end_thickness
	var door: Dictionary = shell.sliding_door
	var rear: Dictionary = shell.rear_doors
	var front: float = shell.cab.windscreen.top[0]
	var top := steel.size() - 1
	var cells := []
	for side in [1.0, -1.0]:
		var at := func(p: Array[Vector2], i: int, x: float) -> Vector3: return Vector3(x, p[i].x, side * p[i].y)
		# Points on an end wall's centre or opening edge stay under its own top so the face doesn't fold over the rim.
		var mid := func(i: int, x: float, z: float, cap: float) -> Vector3: return Vector3(x, minf(steel[i].x, cap), side * z)
		for i in top:
			for span in [[door.x_front, door.x_rear], [door.x_rear, length]]:
				if side == sliding_side and span[0] == door.x_front and steel[i + 1].x <= door.head_height_high_roof:
					continue
				var out_x: float = span[1] + (end if span[1] == length else 0.0)
				cells.append([[at.call(lined, i, span[0]), at.call(lined, i, span[1]), at.call(lined, i + 1, span[1]), at.call(lined, i + 1, span[0])],
						[at.call(skin, i, span[0]), at.call(skin, i, out_x), at.call(skin, i + 1, out_x), at.call(skin, i + 1, span[0])]])
			var open: float = rear.opening_width / 2 if steel[i + 1].x <= rear.opening_height else 0.0
			cells.append([[mid.call(i, length, open, lined[top].x), at.call(lined, i, length), at.call(lined, i + 1, length), mid.call(i + 1, length, open, lined[top].x)],
					[mid.call(i, length + end, open, INF), at.call(skin, i, length + end), at.call(skin, i + 1, length + end), mid.call(i + 1, length + end, open, INF)]])
			if i < roof_from():
				continue
			cells.append([[at.call(steel, i, front), at.call(steel, i, 0.0), at.call(steel, i + 1, 0.0), at.call(steel, i + 1, front)],
					[at.call(skin, i, front - end), at.call(skin, i, 0.0), at.call(skin, i + 1, 0.0), at.call(skin, i + 1, front - end)]])
			cells.append([[mid.call(i, front, 0, INF), at.call(steel, i, front), at.call(steel, i + 1, front), mid.call(i + 1, front, 0, INF)],
					[mid.call(i, front - end, 0, INF), at.call(skin, i, front - end), at.call(skin, i + 1, front - end), mid.call(i + 1, front - end, 0, INF)]])
	return cells


# The cab from the drawings' side view: walls up to the windscreen line and the high roof's foot, door windows and the
# windscreen left open. The footwell is drawn level with the cargo floor (not found in any source).
func cab_cells() -> Array:
	var cab: Dictionary = shell.cab
	var base := Vector2(cab.windscreen.base[0], cab.windscreen.base[1])
	var top := Vector2(cab.windscreen.top[0], cab.windscreen.top[1])
	var door_front: float = cab.front_door.front_edge_x_at_belt
	var door_rear: float = cab.front_door.rear_edge_x
	var wall_top := func(x: float) -> float: return lerpf(base.y, top.y, clampf((x - base.x) / (top.x - base.x), 0, 1))
	var hw := cab_half_width()
	var rim: Vector2 = skin[roof_from()]
	var xs := [base.x, door_front, top.x, door_rear, 0.0]
	var cells := []
	for side in [1.0, -1.0]:
		var wall := func(pts: Array) -> Array:
			var inner := pts.map(func(p: Vector2) -> Vector3: return Vector3(p.x, p.y, side * hw))
			var out := pts.map(func(p: Vector2) -> Vector3: return Vector3(p.x, rim.x if is_equal_approx(p.y, top.y) else p.y, side * rim.y))
			return [inner, out]
		for j in xs.size() - 1:
			var x0: float = xs[j]
			var x1: float = xs[j + 1]
			var window: bool = x0 >= door_front and x1 <= door_rear
			var low0: float = BELT_Y if window else wall_top.call(x0)
			var low1: float = BELT_Y if window else wall_top.call(x1)
			cells.append(wall.call([Vector2(x0, 0), Vector2(x1, 0), Vector2(x1, low1), Vector2(x0, low0)]))
			if window and wall_top.call(x0) > WINDOW_TOP_Y:
				cells.append(wall.call([Vector2(x0, WINDOW_TOP_Y), Vector2(x1, WINDOW_TOP_Y), Vector2(x1, wall_top.call(x1)), Vector2(x0, wall_top.call(x0))]))
	return cells


# The bonnet, as wide as the cab's skin, closed at the sides down to the fascia's foot.
func nose(st: SurfaceTool) -> void:
	var p: Dictionary = shell.cab.profile_side_xy
	var base: Array = shell.cab.windscreen.base
	var pts := [Vector2(base[0], base[1]), Vector2(p.bonnet_leading_edge.x, p.bonnet_leading_edge.y),
			Vector2(p.front_fascia_top_grille.x, p.front_fascia_top_grille.y), Vector2(p.front_fascia_bottom.x, p.front_fascia_bottom.y)]
	var hw: float = skin[roof_from()].y
	for i in pts.size() - 1:
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[i + 1]
		var up := Vector3(b.y - a.y, a.x - b.x, 0)
		face(st, PackedVector3Array([Vector3(a.x, a.y, -hw), Vector3(b.x, b.y, -hw), Vector3(b.x, b.y, hw), Vector3(a.x, a.y, hw)]), up)
	var foot := Vector2(pts[0].x, pts[-1].y)
	for side in [1.0, -1.0]:
		for i in range(1, pts.size()):
			var b: Vector2 = pts[i]
			var c: Vector2 = pts[i + 1] if i + 1 < pts.size() else foot
			var tri := [pts[0], b, c, c].map(func(p: Vector2) -> Vector3: return Vector3(p.x, p.y, side * hw))
			face(st, PackedVector3Array(tri), Vector3(0, 0, side))


# Steel under the sliding door and the rear frame, where the floor build-up stops.
func sills() -> Array[AABB]:
	var door: Dictionary = shell.sliding_door
	var length: float = shell.floor_length
	var z0: float = steel[0].y if sliding_side > 0 else -skin[0].y
	return [AABB(Vector3(door.x_front, -SILL_DEPTH, z0), Vector3(door.x_rear - door.x_front, SILL_DEPTH, skin[0].y - steel[0].y)),
			AABB(Vector3(length, -SILL_DEPTH, -skin[0].y), Vector3(shell.exterior.end_thickness, SILL_DEPTH, 2 * skin[0].y))]


# Painted body where it shows (bonnet, rear door frame, cab above the door cards), cladding overhead, carpet elsewhere.
func surface(centre: Vector3, normal: Vector3) -> Material:
	if centre.x < shell.cab.windscreen.base[0] or absf(normal.x) > 0.7:
		return Materials.metal()
	if normal.y < -0.5:
		return Materials.ceiling()
	if centre.x < 0:
		return Materials.cab_plastic() if centre.y < BELT_Y else Materials.metal()
	return Materials.wall()


# Cells are [inner quad, outer quad]. Each gets its inner face (into `inner`), its outer face and, along every inner
# edge no other cell shares, a face joining inner to outer (into `outer`), each facing away from the cell's material.
static func slab(cells: Array, inner: SurfaceTool, outer: SurfaceTool) -> void:
	var key := func(a: Vector3, b: Vector3) -> String:
		var ka := str(a.snappedf(1e-4))
		var kb := str(b.snappedf(1e-4))
		return ka + kb if ka < kb else kb + ka
	var count := {}
	for c in cells:
		for k in 4:
			var e: String = key.call(c[0][k], c[0][(k + 1) % 4])
			count[e] = count.get(e, 0) + 1
	outer.set_smooth_group(-1)
	for c in cells:
		var a := PackedVector3Array(c[0])
		var b := PackedVector3Array(c[1])
		var ca: Vector3 = Array(a).reduce(func(s: Vector3, p: Vector3) -> Vector3: return s + p / 4, Vector3.ZERO)
		var cb: Vector3 = Array(b).reduce(func(s: Vector3, p: Vector3) -> Vector3: return s + p / 4, Vector3.ZERO)
		face(inner, a, ca - cb)
		face(outer, b, cb - ca)
		for k in 4:
			var n := (k + 1) % 4
			if a[k].is_equal_approx(a[n]) or count[key.call(a[k], a[n])] > 1:
				continue
			face(outer, PackedVector3Array([a[k], a[n], b[n], b[k]]), (a[k] + a[n] + b[k] + b[n]) / 4 - (ca + cb) / 2)


# A quad wound so its front (and generated normal) faces along `toward`.
static func face(st: SurfaceTool, q: PackedVector3Array, toward: Vector3) -> void:
	var n := (q[2] - q[0]).cross(q[3] - q[1])
	for i in ([0, 1, 2, 0, 2, 3] if n.dot(toward) < 0 else [0, 2, 1, 0, 3, 2]):
		st.add_vertex(q[i])
