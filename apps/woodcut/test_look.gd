extends Testing

const VIEW := preload("res://woodcut/view.gd")


func test_every_scan_is_fetched() -> void:
	for e: Dictionary in WoodcutLook.scans():
		for kind in ["albedo", "normal", "rough"]:
			assert_true(FileAccess.file_exists(Materials.scan_path(e, kind)), "%s %s fetched (tools/fetch_textures.py)" % [e.id, kind])


static func vertices(root: Node3D, material: Material) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for n: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if n.material_override != material:
			continue
		for v: Vector3 in n.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
			out.append(n.transform * v)
	return out


# The drawn edge is the segment the game cuts with, end to end, and no steel reaches past it.
func test_drawn_edge_is_the_gameplay_edge() -> void:
	for mode in ["hatchet", "felling"]:
		var length := WoodcutAxe.handle_m(mode)
		var bit := WoodcutAxe.bit_local(length)
		var axe := WoodcutAxeLook.build(length)
		var steel := vertices(axe, WoodcutLook.bevel()) + vertices(axe, WoodcutLook.steel())
		var reach: float = steel.map(func(v: Vector3) -> float: return v.x).min()
		assert_near(reach, bit.x, 1e-6, "%s: steel reaches x %s" % [mode, reach])
		var edge := steel.filter(func(v: Vector3) -> bool: return v.x < bit.x + 1e-6)
		var off: float = edge.map(func(v: Vector3) -> float: return Vector2(v.x - bit.x, v.y - bit.y).length()).max()
		assert_near(off, 0.0, 1e-6, "%s: edge off the line by %s" % [mode, off])
		var ends: Array = edge.map(func(v: Vector3) -> float: return v.z - bit.z)
		assert_near(ends.min(), -WoodcutSim.EDGE_HALF_M, 1e-6, "%s: edge top" % mode)
		assert_near(ends.max(), WoodcutSim.EDGE_HALF_M, 1e-6, "%s: edge heel" % mode)
		var line := vertices(axe, WoodcutLook.edge())
		var line_off: float = line.filter(func(v: Vector3) -> bool: return v.x < bit.x + 1e-6) \
				.map(func(v: Vector3) -> float: return absf(v.y)).max()
		assert_true(line_off <= WoodcutAxeLook.LINE_PROUD_M + 1e-6, "%s: highlight %s off the edge" % [mode, line_off])
		axe.free()


func cut(s: WoodcutSim, y: float, bearing: float, pitch: float, lateral: float) -> Dictionary:
	var out := WoodcutSim.bearing_dir(bearing)
	var along := Vector3.UP.cross(out)
	var p := s.centre + along * lateral + out * sqrt(s.radius * s.radius - lateral * lateral) + Vector3(0, y, 0)
	var dir := (-out * cos(deg_to_rad(pitch)) + Vector3.DOWN * sin(deg_to_rad(pitch))).normalized()
	return s.strike(p - dir * 0.1, p + dir * 0.5, dir * 15.0, along, 1.5)


# What is drawn cut away is the wood the game took: every vertex of a kerf's drawn wedge lies on the boundary of
# WoodcutSim.in_wood (apex on the floor, faces as steep as the axe head), with a section at every cut sample.
func test_drawn_notches_are_the_kerfs() -> void:
	var sim := WoodcutSim.new()
	sim.new_tree(90.0)
	for c in [[0.85, 90.0, 0.0, 0.0], [0.85, 90.0, 0.0, -0.1], [1.0, 90.0, 45.0, 0.05], [1.0, 90.0, 45.0, 0.0],
			[0.85, 100.0, 0.0, 0.1], [0.9, 270.0, 0.0, 0.0], [0.9, 270.0, 0.0, 0.08], [0.6, 200.0, 30.0, 0.0]]:
		for i in 3:
			cut(sim, c[0], c[1], c[2], c[3])
	var view := VIEW.new()
	view.sim = sim
	view.reset()
	view.refresh()
	assert_true(sim.kerfs.size() >= 4 and view.cuts.size() == sim.kerfs.size(), "%d kerfs, %d drawn" % [sim.kerfs.size(), view.cuts.size()])
	for i in sim.kerfs.size():
		var k: Dictionary = sim.kerfs[i]
		var node: CSGMesh3D = view.cuts[i]
		var worst := 0.0
		var sections := {}
		for v: Vector3 in node.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
			var d: Vector3 = node.transform * v + view.trunk.position - k.point
			var u := d.dot(k.side)
			var top := WoodcutSim.floor_at(k, u)
			worst = maxf(worst, absf(absf(d.dot(k.normal)) - WoodcutSim.wedge_slope * (top - d.dot(k.in))))
			sections[roundi((u + WoodcutSim.LATERAL_HALF_M) / WoodcutSim.LATERAL_M)] = true
		var span := WoodcutSim.cut_span(k)
		var missing := range(span.x, span.y + 1).filter(func(j: int) -> bool: return not sections.has(j))
		assert_true(worst < 1e-5 and missing.is_empty(), "kerf %d: drawn %.6f off the cut, samples without a section %s" % [i, worst, missing])
	view.free()


# A wand held as an axe handle with the trigger side forward (Controls.VIVE_GRIP: the handle runs along its -Z, the
# trigger on its -Y): the haft follows the handle, the bit leads toward the trigger side, and the drawn edge lies in
# the plane the game cuts in for a chop that way (handle x swing). Wand frame, uncalibrated grip.
func test_axe_held_by_the_wand_handle_chops_trigger_side_first() -> void:
	var up_handle := Controls.VIVE_GRIP.basis * Vector3.FORWARD
	var trigger := Controls.VIVE_GRIP.basis * Vector3.DOWN
	for mode in ["hatchet", "felling"]:
		var length := WoodcutAxe.handle_m(mode)
		var frame := WoodcutAxe.hatchet_frame(Basis.IDENTITY, WoodcutAxe.DEFAULT_GRIP) if mode == "hatchet" \
				else WoodcutAxe.felling_frame(up_handle, Basis.IDENTITY, WoodcutAxe.DEFAULT_GRIP)
		assert_near((-frame.z).distance_to(up_handle), 0.0, 1e-5, "%s: haft along the wand handle" % mode)
		var edge := vertices(WoodcutAxeLook.build(length), WoodcutLook.bevel()).filter(
				func(v: Vector3) -> bool: return v.x < WoodcutAxe.bit_local(length).x + 1e-6).map(func(v: Vector3) -> Vector3: return frame * v)
		var mid: Vector3 = frame * WoodcutAxe.bit_local(length)
		var head: Vector3 = frame * Vector3(0, 0, -length)
		assert_near((mid - head).normalized().distance_to(trigger), 0.0, 1e-5, "%s: bit leads toward the trigger side" % mode)
		var plane := (-frame.z).cross(trigger).normalized()
		var off: float = edge.map(func(v: Vector3) -> float: return absf((v - mid).dot(plane))).max()
		assert_near(off, 0.0, 1e-6, "%s: edge %s off the swing plane" % [mode, off])


# The painted arrow starts on the bark facing the wearer (bearing 180 from the trunk) and its tip is on the flag's
# side, so the fall direction is in view while the flag itself is off to the side.
func test_arrow_on_the_bark_points_from_the_wearer_to_the_flag() -> void:
	for marker in [55.0, 130.0, 230.0, 305.0]:
		var r := WoodcutSim.SIZES.medium
		var pts: PackedVector3Array = WoodcutLook.fall_arrow(marker, r).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var bearings := Array(pts).map(func(p: Vector3) -> float: return WoodcutSim.diff_deg(WoodcutSim.bearing_of(Vector3(p.x, 0, p.z)), 180.0))
		var to_flag := WoodcutSim.diff_deg(marker, 180.0)
		var reach: float = bearings.reduce(func(a: float, b: float) -> float: return b if absf(b) > absf(a) else a, 0.0)
		assert_near(reach, to_flag, 1.0, "tip at the flag's bearing for %s" % marker)
		assert_true(bearings.all(func(b: float) -> bool: return b * to_flag >= -1.0), "arrow stays on the flag's side for %s" % marker)
		assert_true(bearings.any(func(b: float) -> bool: return absf(b) < 5.0), "arrow starts facing the wearer for %s" % marker)
		assert_true(Array(pts).all(func(p: Vector3) -> bool: return Vector2(p.x, p.z).length() > r and Vector2(p.x, p.z).length() < r + 0.01), "on the bark for %s" % marker)
