extends Testing

const Van := preload("res://van/van.gd")


func shell() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(Van.SHELL))


# Godot's front face is clockwise, so an outward-facing closed surface has a negative signed volume by the usual formula.
func volume(tris: PackedVector3Array) -> float:
	var v := 0.0
	for i in range(0, tris.size(), 3):
		v -= tris[i].dot(tris[i + 1].cross(tris[i + 2])) / 6
	return v


# A 3x3 wall of unit cells, 0.1 thick, with the middle one missing: the slab must be closed (every edge has its
# reverse once) and face outward (positive volume of the eight solid cells).
func test_slab_with_a_hole_is_closed_and_faces_out() -> void:
	var cells := []
	for i in 3:
		for j in 3:
			if i == 1 and j == 1:
				continue
			var inner := PackedVector3Array([Vector3(i, j, 0), Vector3(i + 1, j, 0), Vector3(i + 1, j + 1, 0), Vector3(i, j + 1, 0)])
			cells.append([inner, PackedVector3Array(Array(inner).map(func(p: Vector3) -> Vector3: return p + Vector3(0, 0, 0.1)))])
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	Walls.slab(cells, st, st)
	var tris: PackedVector3Array = st.commit_to_arrays()[Mesh.ARRAY_VERTEX]
	var edges := {}
	for i in range(0, tris.size(), 3):
		for k in 3:
			var e := [tris[i + k], tris[i + (k + 1) % 3]]
			edges[e] = edges.get(e, 0) + 1
	var open: Array = edges.keys().filter(func(e: Array) -> bool: return edges[e] != 1 or edges.get([e[1], e[0]], 0) != 1)
	assert_true(open.is_empty(), "unmatched edges %s" % [open.slice(0, 4)])
	assert_near(volume(tris), 0.8, 1e-5, "eight cells of 0.1 m^3, facing out")


# Everything inside references the lining; the skin is the drawings' body. half_width() needs the lining sorted by y.
func test_lining_and_skin_follow_insulation() -> void:
	var s := shell()
	var walls := Walls.new(s, Van.cross_section(s), 1.0)
	var widest := func(p: Array[Vector2]) -> float: return 2 * p.reduce(func(m: float, v: Vector2) -> float: return maxf(m, v.y), 0.0)
	for insulation in [0.0, 0.03, 0.1]:
		walls.set_insulation(insulation)
		for i in range(1, walls.lined.size()):
			assert_true(walls.lined[i].x >= walls.lined[i - 1].x, "%s: lining sorted by y at %d: %s" % [insulation, i, walls.lined])
		assert_near(widest.call(walls.lined), widest.call(walls.steel) - 2 * insulation, 0.002, "%s: lined width" % insulation)
		assert_near(walls.lined[-1].x, walls.steel[-1].x - insulation, 0.001, "%s: lined ceiling" % insulation)
	assert_near(widest.call(walls.skin), s.exterior.body_width, 0.005, "body width")
	assert_near(walls.skin[-1].x, s.exterior.roof_above_floor, 0.001, "outer roof")
	walls.free()
