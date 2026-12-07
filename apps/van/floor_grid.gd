extends RefCounted

# Where a dog's body centre may go on the van floor: a coarse occupancy grid over the floor area (x along the van,
# z across), each cell knowing its distance to the nearest obstacle. Paths are A* over cells with enough clearance,
# then pulled straight where the line stays clear.

const CELL := 0.05
const SQRT2 := 1.41421356

var origin := Vector2.ZERO
var size := Vector2i.ZERO
var y := 0.0
# Metres from the cell centre to the nearest blocked cell (0 for blocked cells).
var clear := PackedFloat32Array()


# area: the floor (x, z) the dogs may use; obstacles: footprints to keep out of; open: footprints carved back out
# of the obstacles (the den under the bed).
func _init(area: Rect2, floor_y: float, obstacles: Array, open: Array) -> void:
	origin = area.position
	size = Vector2i(ceili(area.size.x / CELL), ceili(area.size.y / CELL))
	y = floor_y
	var blocked := PackedByteArray()
	blocked.resize(size.x * size.y)
	for b: AABB in obstacles:
		mark(blocked, b, 1)
	for b: AABB in open:
		mark(blocked, b, 0)
	clear.resize(size.x * size.y)
	for i in clear.size():
		clear[i] = 0.0 if blocked[i] else INF
	# Two-pass chamfer distance; the grid's edge counts as blocked.
	for pass_dir in [1, -1]:
		var js := range(size.y) if pass_dir > 0 else range(size.y - 1, -1, -1)
		var is_ := range(size.x) if pass_dir > 0 else range(size.x - 1, -1, -1)
		for j in js:
			for i in is_:
				var k: int = j * size.x + i
				if clear[k] == 0.0:
					continue
				var edge: float = CELL * (minf(minf(i, j), minf(size.x - 1 - i, size.y - 1 - j)) + 0.5)
				var best := minf(clear[k], edge)
				for d in [Vector2i(-pass_dir, 0), Vector2i(0, -pass_dir), Vector2i(-pass_dir, -pass_dir), Vector2i(pass_dir, -pass_dir)]:
					var n: Vector2i = Vector2i(i, j) + d
					if inside(n):
						best = minf(best, clear[n.y * size.x + n.x] + CELL * (SQRT2 if d.x != 0 and d.y != 0 else 1.0))
				clear[k] = best


func mark(blocked: PackedByteArray, b: AABB, v: int) -> void:
	var lo := cell_of(b.position)
	var hi := cell_of(b.end)
	for j in range(maxi(lo.y, 0), mini(hi.y + 1, size.y)):
		for i in range(maxi(lo.x, 0), mini(hi.x + 1, size.x)):
			var c := point(Vector2i(i, j))
			if c.x >= b.position.x and c.x <= b.end.x and c.z >= b.position.z and c.z <= b.end.z:
				blocked[j * size.x + i] = v


func inside(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < size.x and c.y < size.y


func cell_of(p: Vector3) -> Vector2i:
	return Vector2i(floori((p.x - origin.x) / CELL), floori((p.z - origin.y) / CELL))


func point(c: Vector2i) -> Vector3:
	return Vector3(origin.x + (c.x + 0.5) * CELL, y, origin.y + (c.y + 0.5) * CELL)


func clearance(p: Vector3) -> float:
	var c := cell_of(p)
	return clear[c.y * size.x + c.x] if inside(c) else 0.0


# Cells with at least `room` clearance, outside every `avoid` box.
func free_cells(room: float, avoid: Array) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for j in size.y:
		for i in size.x:
			var c := Vector2i(i, j)
			if clear[j * size.x + i] >= room and not avoided(point(c), avoid):
				out.append(c)
	return out


static func avoided(p: Vector3, avoid: Array) -> bool:
	return avoid.any(func(b: AABB) -> bool: return p.x >= b.position.x and p.x <= b.end.x and p.z >= b.position.z and p.z <= b.end.z)


# Way points from a to b (both included) through cells with `room` clearance; empty if there is no way. The ends
# themselves may be tighter (a dog setting off from its den).
func path(a: Vector3, b: Vector3, room: float, avoid := []) -> Array[Vector3]:
	var start := cell_of(a)
	var goal := cell_of(b)
	if not inside(start) or not inside(goal):
		return []
	var ok := func(c: Vector2i) -> bool:
		return c == goal or c == start or (clear[c.y * size.x + c.x] >= room and not avoided(point(c), avoid))
	var cost := {start: 0.0}
	var came := {}
	var open: Array = [[0.0, start]]
	while not open.is_empty():
		var cur: Vector2i = pop(open)[1]
		if cur == goal:
			break
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]:
			var n: Vector2i = cur + d
			if not inside(n) or not ok.call(n):
				continue
			var g: float = cost[cur] + (SQRT2 if d.x != 0 and d.y != 0 else 1.0)
			if g < cost.get(n, INF):
				cost[n] = g
				came[n] = cur
				push(open, [g + Vector2(n - goal).length(), n])
	if not came.has(goal) and start != goal:
		return []
	var cells: Array[Vector2i] = [goal]
	while cells[-1] != start:
		cells.append(came[cells[-1]])
	cells.reverse()
	var out: Array[Vector3] = [a]
	var i := 0
	while i < cells.size() - 1:
		var j := cells.size() - 1
		while j > i + 1 and not line_clear(cells[i], cells[j], room, ok):
			j -= 1
		out.append(point(cells[j]))
		i = j
	out[-1] = b
	return out


func line_clear(a: Vector2i, b: Vector2i, room: float, ok: Callable) -> bool:
	var steps := maxi(absi(b.x - a.x), absi(b.y - a.y)) * 2
	for s in steps + 1:
		var t := float(s) / maxf(steps, 1)
		var c := Vector2i(roundi(lerpf(a.x, b.x, t)), roundi(lerpf(a.y, b.y, t)))
		if not ok.call(c):
			return false
	return true


static func push(heap: Array, item: Array) -> void:
	heap.append(item)
	var i := heap.size() - 1
	while i > 0:
		var p := (i - 1) / 2
		if heap[p][0] <= heap[i][0]:
			return
		var t: Array = heap[p]
		heap[p] = heap[i]
		heap[i] = t
		i = p


static func pop(heap: Array) -> Array:
	var top: Array = heap[0]
	var last: Array = heap.pop_back()
	if heap.is_empty():
		return top
	heap[0] = last
	var i := 0
	while true:
		var l := 2 * i + 1
		var r := l + 1
		var m := i
		if l < heap.size() and heap[l][0] < heap[m][0]:
			m = l
		if r < heap.size() and heap[r][0] < heap[m][0]:
			m = r
		if m == i:
			break
		var t: Array = heap[m]
		heap[m] = heap[i]
		heap[i] = t
		i = m
	return top
