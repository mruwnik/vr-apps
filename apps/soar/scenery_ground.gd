extends Node3D

# The terrain mesh, sampled from SoarTerrain.height so what you see is what you hit. A 12 km field of 750 m chunks,
# each with three grid spacings picked by distance from the viewer, inside a 36 km ring of coarse tiles that only the
# fog sees. The coarsest spacing is built up front; finer ones on worker threads, nearest first. Chunks overlap by a
# skirt hanging below their edges instead of stitching, so neighbours at different spacings show no cracks. Around the
# ledge a 1 m patch replaces its chunk's finest mesh (which has a hole there); the patch's rim follows that mesh's grid.

const SHADER := preload("res://soar/scenery_terrain.gdshader")
const CHUNK := 750.0
const CHUNKS := 16
# The ledge's chunk; more chunks lie in front of the ridge (-Z), where the valley and most thermals are.
const LEDGE_CHUNK := Vector2i(8, 10)
const SPACINGS := [6.0, 25.0, 75.0]
const RANGES := [700.0, 3000.0]
const FAR_CHUNK := 3000.0
const FAR_CHUNKS := 12
const FAR_SPACING := 150.0
const PATCH_HALF := 60.0
const PATCH_SPACING := 1.0
const MAX_FINE := 36
const MAX_BUILDS := 3

var terrain: SoarTerrain
var corner: Vector2
var chunks: Array[Dictionary] = []
var material := ShaderMaterial.new()
var patch := MeshInstance3D.new()
var patch_rect: Rect2
var ledge_chunk: Dictionary
var range_scale := 1.0
var shadow_m := 400.0
var building := 0
var built := 0
# Index buffers per quads-per-side, shared by every chunk without a hole.
var indices := {}


func build(p_terrain: SoarTerrain, textures: Dictionary) -> void:
	terrain = p_terrain
	material.shader = SHADER
	material.set_shader_parameter("ledge", terrain.ledge)
	for k: String in textures:
		material.set_shader_parameter(k, textures[k])
	corner = Vector2(terrain.ledge.x, terrain.ledge.z) - (Vector2(LEDGE_CHUNK) + Vector2.ONE * 0.5) * CHUNK
	var local := Vector2(terrain.ledge.x, terrain.ledge.z) - PATCH_HALF * Vector2.ONE - corner
	patch_rect = Rect2(corner + (local / SPACINGS[0]).round() * SPACINGS[0], Vector2.ONE * 2.0 * PATCH_HALF)
	for j in CHUNKS:
		for i in CHUNKS:
			var rect := Rect2(corner + Vector2(i, j) * CHUNK, Vector2.ONE * CHUNK)
			var c := {"rect": rect, "meshes": [null, null, null], "pending": [false, false, false], "lod": 2,
					"hole": Rect2() if Vector2i(i, j) != LEDGE_CHUNK else patch_rect, "node": MeshInstance3D.new()}
			var arrays := grid(terrain, rect, SPACINGS[2], Rect2())
			c.lo = arrays.lo
			c.hi = arrays.hi
			c.meshes[2] = mesh_of(arrays)
			c.node.mesh = c.meshes[2]
			c.node.material_override = material
			c.node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(c.node)
			chunks.append(c)
	ledge_chunk = chunks[LEDGE_CHUNK.y * CHUNKS + LEDGE_CHUNK.x]
	# The bird starts on the ledge: its chunk can't wait for a worker.
	var fine := grid(terrain, ledge_chunk.rect, SPACINGS[0], patch_rect)
	ledge_chunk.meshes[0] = surface(fine, index_buffer(fine.n, patch_rect, ledge_chunk.rect.position, SPACINGS[0]))
	var far_corner := corner - Vector2.ONE * FAR_CHUNK * (FAR_CHUNKS - CHUNKS * CHUNK / FAR_CHUNK) / 2.0
	var inner := Rect2(corner, Vector2.ONE * CHUNKS * CHUNK)
	for j in FAR_CHUNKS:
		for i in FAR_CHUNKS:
			var rect := Rect2(far_corner + Vector2(i, j) * FAR_CHUNK, Vector2.ONE * FAR_CHUNK)
			if inner.encloses(rect):
				continue
			var n := MeshInstance3D.new()
			n.mesh = mesh_of(grid(terrain, rect, FAR_SPACING, Rect2()))
			n.material_override = material
			n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(n)
	var pa := patch_arrays()
	patch.mesh = surface(pa, pa.ib)
	patch.material_override = material
	patch.visible = false
	add_child(patch)


# Heights on a grid over `rect` (plus one sample outside for normals), as mesh arrays; quads centred in `hole` left out.
static func grid(t: SoarTerrain, rect: Rect2, spacing: float, hole: Rect2, rim := Rect2()) -> Dictionary:
	var n := int(roundf(rect.size.x / spacing))
	var m := n + 3
	var h := PackedFloat32Array()
	h.resize(m * m)
	for j in m:
		for i in m:
			h[j * m + i] = t.height(rect.position.x + (i - 1) * spacing, rect.position.y + (j - 1) * spacing)
	if rim.has_area():
		stitch(t, h, m, rect, spacing, rim)
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var count := (n + 1) * (n + 1) + 4 * n
	verts.resize(count)
	normals.resize(count)
	var lo := INF
	var hi := -INF
	for j in n + 1:
		for i in n + 1:
			var k := (j + 1) * m + i + 1
			verts[j * (n + 1) + i] = Vector3(rect.position.x + i * spacing, h[k], rect.position.y + j * spacing)
			normals[j * (n + 1) + i] = Vector3(h[k - 1] - h[k + 1], 2.0 * spacing, h[k - m] - h[k + m]).normalized()
			lo = minf(lo, h[k])
			hi = maxf(hi, h[k])
	var skirt := spacing * 0.6 + 4.0
	var ring := perimeter(n)
	for e in ring.size():
		verts[(n + 1) * (n + 1) + e] = verts[ring[e]] - Vector3(0, skirt, 0)
		normals[(n + 1) * (n + 1) + e] = normals[ring[e]]
	return {"verts": verts, "normals": normals, "n": n, "lo": lo - skirt, "hi": hi, "hole": hole, "spacing": spacing}


# The patch's rim samples lie on the finest grid's edges, so they take its straight-line heights there.
static func stitch(t: SoarTerrain, h: PackedFloat32Array, m: int, rect: Rect2, spacing: float, coarse: Rect2) -> void:
	var step := int(roundf(coarse.size.x / spacing))
	var n := m - 3
	var every := int(roundf(SPACINGS[0] / spacing))
	for e in perimeter(n):
		var i := e % (n + 1)
		var j := e / (n + 1)
		var along_x := j == 0 or j == n
		var a := (i if along_x else j) / every * every
		var b := mini(a + every, step)
		var f := float((i if along_x else j) - a) / every
		var p := func(s: int) -> float:
			var x := rect.position.x + (s if along_x else i) * spacing
			var z := rect.position.y + (j if along_x else s) * spacing
			return t.height(x, z)
		h[(j + 1) * m + i + 1] = lerpf(p.call(a), p.call(b), f)


# Border vertex indices of an (n+1)^2 grid, once around.
static func perimeter(n: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	for i in n:
		out.append(i)
	for j in n:
		out.append(j * (n + 1) + n)
	for i in range(n, 0, -1):
		out.append(n * (n + 1) + i)
	for j in range(n, 0, -1):
		out.append(j * (n + 1))
	return out


static func index_buffer(n: int, hole: Rect2, rect_pos: Vector2, spacing: float) -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(n * n * 6 + 4 * n * 12)
	var w := 0
	for j in n:
		for i in n:
			if hole.has_area() and hole.has_point(rect_pos + (Vector2(i, j) + Vector2.ONE * 0.5) * spacing):
				continue
			var a := j * (n + 1) + i
			out[w] = a
			out[w + 1] = a + 1
			out[w + 2] = a + n + 1
			out[w + 3] = a + 1
			out[w + 4] = a + n + 2
			out[w + 5] = a + n + 1
			w += 6
	var ring := perimeter(n)
	var base := (n + 1) * (n + 1)
	for e in ring.size():
		var f := (e + 1) % ring.size()
		var quad := [ring[e], ring[f], base + f, ring[e], base + f, base + e]
		# Both windings: the skirt is seen from whichever side the neighbour leaves open.
		for q in 6:
			out[w + q] = quad[q]
			out[w + 6 + q] = quad[5 - q]
		w += 12
	out.resize(w)
	return out


func mesh_of(g: Dictionary) -> ArrayMesh:
	var hole: Rect2 = g.hole
	var key: int = g.n
	if hole.has_area() or not indices.has(key):
		var first: Vector3 = g.verts[0]
		var ib := index_buffer(g.n, hole, Vector2(first.x, first.z), g.spacing)
		if hole.has_area():
			return surface(g, ib)
		indices[key] = ib
	return surface(g, indices[key])


static func surface(g: Dictionary, ib: PackedInt32Array) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = g.verts
	arrays[Mesh.ARRAY_NORMAL] = g.normals
	arrays[Mesh.ARRAY_INDEX] = ib
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func patch_arrays() -> Dictionary:
	var g := grid(terrain, patch_rect, PATCH_SPACING, Rect2(), patch_rect)
	# The patch's own skirt would poke through the chunk around it.
	g.verts.resize((g.n + 1) * (g.n + 1))
	g.normals.resize(g.verts.size())
	var ib := index_buffer(g.n, Rect2(), Vector2.ZERO, PATCH_SPACING)
	ib.resize(g.n * g.n * 6)
	return {"verts": g.verts, "normals": g.normals, "ib": ib}


func distance(c: Dictionary, p: Vector3) -> float:
	var r: Rect2 = c.rect
	var q := Vector3(clampf(p.x, r.position.x, r.end.x), clampf(p.y, c.lo, c.hi), clampf(p.z, r.position.y, r.end.y))
	return q.distance_to(p)


func wanted(c: Dictionary, d: float) -> int:
	var shown: int = c.lod
	var out := 2
	for lod in [1, 0]:
		# Hysteresis: a chunk keeps its finer mesh a little past the range that brought it in.
		var r: float = RANGES[lod] * range_scale * (1.1 if shown <= lod else 1.0)
		if d < r:
			out = lod
	return out


func update(viewer: Vector3) -> void:
	var order := chunks.map(func(c: Dictionary) -> Array: return [distance(c, viewer), c])
	order.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var fine := 0
	for pair: Array in order:
		var c: Dictionary = pair[1]
		var want := wanted(c, pair[0])
		if c.meshes[want] == null and not c.pending[want] and building < MAX_BUILDS:
			start(c, want)
		var lod := want
		while c.meshes[lod] == null:
			lod += 1
		show_lod(c, lod)
		if c.meshes[0] != null:
			fine += 1
			if fine > MAX_FINE and want > 0:
				c.meshes[0] = null
	patch.visible = ledge_chunk.lod == 0


func show_lod(c: Dictionary, lod: int) -> void:
	if c.lod == lod and c.node.mesh == c.meshes[lod]:
		return
	c.lod = lod
	c.node.mesh = c.meshes[lod]


func start(c: Dictionary, lod: int) -> void:
	c.pending[lod] = true
	building += 1
	var t := terrain
	var rect: Rect2 = c.rect
	var hole: Rect2 = c.hole if lod == 0 else Rect2()
	WorkerThreadPool.add_task(func() -> void:
		var g := grid(t, rect, SPACINGS[lod], hole)
		var ib := index_buffer(g.n, hole, rect.position, g.spacing) if hole.has_area() else PackedInt32Array()
		finish.call_deferred(c, lod, g, ib))


func finish(c: Dictionary, lod: int, g: Dictionary, ib: PackedInt32Array) -> void:
	building -= 1
	built += 1
	c.pending[lod] = false
	c.lo = minf(c.lo, g.lo)
	c.hi = maxf(c.hi, g.hi)
	c.meshes[lod] = surface(g, ib) if not ib.is_empty() else mesh_of(g)


func status() -> Dictionary:
	return {"chunks_fine": chunks.filter(func(c: Dictionary) -> bool: return c.lod == 0).size(),
			"chunk_builds": building, "chunks_built": built}
