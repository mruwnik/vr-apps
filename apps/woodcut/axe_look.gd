class_name WoodcutAxeLook
# The axe as drawn, in the axe frame (-Z along the handle toward the head, bit toward -X, blade in the XZ plane):
# a dark forged head lofted from poll to bit, a polished bevel, and a bright line on the cutting edge, which is
# exactly the edge the game cuts with: WoodcutAxe.bit_local(length) +- EDGE_HALF_M along the handle.

# Loft stations from poll to bit: x, reach toward the head's top (-Z), reach toward the beard (+Z), half thickness.
const STATIONS := [
	[0.032, 0.026, 0.026, 0.017],
	[0.027, 0.031, 0.031, 0.021],
	[0.012, 0.033, 0.033, 0.022],
	[-0.012, 0.032, 0.030, 0.021],
	[-0.022, 0.030, 0.026, 0.015],
	[-0.035, 0.036, 0.030, 0.010],
	[-0.048, 0.044, 0.040, 0.0075],
	[-0.056, 0.051, 0.048, 0.0065],
]
const LINE_M := 0.0025
const LINE_PROUD_M := 0.0003
const HANDLE_BACK_M := 0.1
const HANDLE_SIDES := 12
const SAMPLE_M := 0.02


static func stations() -> Array:
	return STATIONS + [[-WoodcutSim.BIT_M, WoodcutSim.EDGE_HALF_M, WoodcutSim.EDGE_HALF_M, 0.0]]


static func build(length: float) -> Node3D:
	var root := Node3D.new()
	var s := stations()
	var bevel_from := STATIONS.size() - 1
	root.add_child(part(loft(s.slice(0, bevel_from + 1), length, true), WoodcutLook.steel()))
	root.add_child(part(loft(s.slice(bevel_from), length, false), WoodcutLook.bevel()))
	root.add_child(part(edge_line(s[bevel_from], length), WoodcutLook.edge()))
	var handle := MeshInstance3D.new()
	handle.mesh = WoodcutLook.lathe(haft_profile(length), HANDLE_SIDES)
	handle.material_override = WoodcutLook.handle()
	handle.transform = Transform3D(Basis(Vector3.RIGHT, -PI / 2.0), Vector3(0, 0, HANDLE_BACK_M))
	root.add_child(handle)
	return root


# The haft's lathe profile: radius against distance from the knob, which sits HANDLE_BACK_M behind the axe origin.
static func haft_profile(length: float) -> PackedVector2Array:
	var top := length + HANDLE_BACK_M + 0.04
	return PackedVector2Array([Vector2(0.002, 0.0), Vector2(0.02, 0.004), Vector2(0.021, 0.03), Vector2(0.015, 0.06),
			Vector2(0.0145, top * 0.5), Vector2(0.0165, top - 0.07), Vector2(0.015, top - 0.02), Vector2(0.013, top), Vector2(0.002, top + 0.002)])


# The steepest the head thickens behind the edge (half thickness per metre back): the narrowest V it fits in.
static func wedge_slope() -> float:
	return STATIONS.map(func(st: Array) -> float: return st[3] / (st[0] + WoodcutSim.BIT_M)).max()


# Points on the drawn head and haft, in the axe frame, for the game's collision test: every loft corner behind the
# edge (the edge itself is what cuts), and the haft's surface every SAMPLE_M along its length toward the bit and to
# either side of the blade plane. Its back (+X) never meets wood before the rest of the haft does.
static func body_points(length: float) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for st in STATIONS:
		out.append_array(corners(st, length))
	var prof := haft_profile(length)
	var reach := prof[prof.size() - 1].y
	for i in int(reach / SAMPLE_M) + 1:
		var y := i * SAMPLE_M
		var j := 1
		while j < prof.size() - 1 and prof[j].y < y:
			j += 1
		var r := lerpf(prof[j - 1].x, prof[j].x, clampf((y - prof[j - 1].y) / maxf(prof[j].y - prof[j - 1].y, 1e-6), 0.0, 1.0))
		var z := HANDLE_BACK_M - y
		for d: Vector3 in [Vector3.LEFT, Vector3.UP, Vector3.DOWN]:
			out.append(Vector3(0, 0, z) + d * r)
	return out


static func part(mesh: Mesh, material: Material) -> MeshInstance3D:
	var n := MeshInstance3D.new()
	n.mesh = mesh
	n.material_override = material
	return n


static func corners(st: Array, length: float) -> Array:
	var x: float = st[0]
	var t: float = st[3]
	return [Vector3(x, t, -length - st[1]), Vector3(x, t, -length + st[2]), Vector3(x, -t, -length + st[2]), Vector3(x, -t, -length - st[1])]


# Quads between consecutive stations, each side facing out along its own axis; `cap` closes the poll.
static func loft(st: Array, length: float, cap: bool) -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_smooth_group(-1)
	var outs := [Vector3.UP, Vector3.BACK, Vector3.DOWN, Vector3.FORWARD]
	for i in st.size() - 1:
		var a := corners(st[i], length)
		var b := corners(st[i + 1], length)
		for f in 4:
			var g := (f + 1) % 4
			quad(tool, [a[f], a[g], b[g], b[f]], outs[f])
	if cap:
		quad(tool, corners(st[0], length), Vector3.RIGHT)
	tool.generate_normals()
	return tool.commit()


# Clockwise seen from `out`, Godot's front face; degenerate triangles (where the bit's sides meet) dropped.
static func quad(tool: SurfaceTool, q: Array, out: Vector3) -> void:
	for tri in [[q[0], q[1], q[2]], [q[0], q[2], q[3]]]:
		var n: Vector3 = (tri[1] - tri[0]).cross(tri[2] - tri[0])
		if n.length() < 1e-10:
			continue
		for v in ([tri[0], tri[2], tri[1]] if n.dot(out) > 0.0 else tri):
			tool.add_vertex(v)


# A thin bright band on both bevels along the edge itself.
static func edge_line(from: Array, length: float) -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_smooth_group(-1)
	var x := -WoodcutSim.BIT_M
	var f: float = LINE_M / (from[0] - x)
	var top: float = lerpf(WoodcutSim.EDGE_HALF_M, from[1], f)
	var beard: float = lerpf(WoodcutSim.EDGE_HALF_M, from[2], f)
	var t: float = from[3] * f
	for side: float in [1.0, -1.0]:
		var y: float = LINE_PROUD_M * side
		quad(tool, [Vector3(x, y, -length - WoodcutSim.EDGE_HALF_M), Vector3(x, y, -length + WoodcutSim.EDGE_HALF_M),
				Vector3(x + LINE_M, (t + LINE_PROUD_M) * side, -length + beard), Vector3(x + LINE_M, (t + LINE_PROUD_M) * side, -length - top)],
				Vector3(0, side, 0))
	tool.generate_normals()
	return tool.commit()
