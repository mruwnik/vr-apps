class_name RifleScenery
extends Node3D
# The range around the stand, static: mown lanes in a meadow, a timber firing point, distance boards down the left,
# the trap house, two high houses, the running-target rail between its screens, a reed-fringed pond, the earth
# berm at 150 m and trees beyond. Placed from RifleWorld's constants so what flies matches what is drawn.

const DISTANCES := [25, 50, 75, 100, 125]
const BOARD_X := -17.0
const TREES := 70


func _init() -> void:
	add_child(field())
	add_child(firing_point())
	for d: int in DISTANCES:
		add_child(distance_board(d))
	add_child(trap_house())
	for i in RifleWorld.HIGH_HOUSES.size():
		add_child(high_house(RifleWorld.HIGH_HOUSES[i], 1.0 if i == 0 else -1.0))
	add_child(rail())
	add_child(pond())
	add_child(reeds())
	add_child(berm())
	add_child(trees())


func field() -> Node3D:
	var plane := PlaneMesh.new()
	plane.size = Vector2(900, 900)
	var n := RifleLook.part(plane, RifleLook.ground(), Vector3(0, 0, -150))
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return n


# Planks flush with the floor, a waist-high rail on either side, the range flag behind.
func firing_point() -> Node3D:
	var root := Node3D.new()
	var deck := RifleLook.deck()
	for i in 12:
		root.add_child(RifleLook.box(Vector3(3.4, 0.03, 0.24), deck, Vector3(0, -0.012, -1.3 + i * 0.25)))
	var timber := RifleLook.timber()
	for side in [-1.0, 1.0]:
		for z in [-1.3, 1.4]:
			root.add_child(RifleLook.box(Vector3(0.1, 1.05, 0.1), timber, Vector3(side * 1.75, 0.52, z)))
		root.add_child(RifleLook.box(Vector3(0.08, 0.08, 2.8), timber, Vector3(side * 1.75, 1.02, 0.05)))
	root.add_child(RifleLook.box(Vector3(0.1, 1.0, 0.1), timber, Vector3(-1.1, 0.5, -1.04)))
	root.add_child(RifleLook.cylinder(0.025, 0.03, 5.0, RifleLook.steel_post(), Vector3(2.4, 2.5, 1.6)))
	var flag := RifleLook.box(Vector3(0.9, 0.55, 0.01), RifleLook.paint(Color(0.8, 0.08, 0.05)), Vector3(2.88, 4.6, 1.6))
	flag.material_override.cull_mode = BaseMaterial3D.CULL_DISABLED
	root.add_child(flag)
	return root


func distance_board(d: int) -> Node3D:
	var root := Node3D.new()
	root.position = Vector3(BOARD_X - d * 0.02, 0, -d)
	root.rotation.y = atan2(-root.position.x, root.position.z) + PI
	var size := 0.9 + d * 0.012
	root.add_child(RifleLook.box(Vector3(0.1, 1.2 + size, 0.1), RifleLook.timber(), Vector3(0, (1.2 + size) / 2.0, 0)))
	root.add_child(RifleLook.box(Vector3(size * 1.3, size, 0.05), RifleLook.paint(RifleLook.PAINT), Vector3(0, 1.2 + size / 2.0, 0.06)))
	var label := Label3D.new()
	label.text = str(d)
	label.font_size = 128
	label.pixel_size = size * 0.0055
	label.modulate = Color(0.08, 0.08, 0.08)
	label.outline_size = 0
	label.shaded = false
	label.position = Vector3(0, 1.2 + size / 2.0, 0.09)
	root.add_child(label)
	return root


# A low concrete bunker the going-away clays leave from, its throwing slot dark.
func trap_house() -> Node3D:
	var root := Node3D.new()
	root.position = RifleWorld.TRAP_AT
	root.add_child(RifleLook.box(Vector3(3.2, 0.85, 2.2), RifleLook.concrete(), Vector3(0, 0.42, 0.2)))
	root.add_child(RifleLook.box(Vector3(3.4, 0.1, 2.4), RifleLook.paint(Color(0.36, 0.46, 0.3)), Vector3(0, 0.9, 0.2)))
	root.add_child(RifleLook.box(Vector3(1.2, 0.2, 0.02), RifleLook.paint(Color(0.03, 0.03, 0.03)), Vector3(0, 0.68, -0.91)))
	return root


# A timber tower; its window (towards the other house) is where crossing clays come from.
func high_house(at: Vector3, towards: float) -> Node3D:
	var root := Node3D.new()
	root.position = at
	var h := RifleWorld.HIGH_HOUSE_Y + 1.0
	root.add_child(RifleLook.box(Vector3(2.4, h, 2.4), RifleLook.timber(), Vector3(0, h / 2.0, 0)))
	var roof := PrismMesh.new()
	roof.size = Vector3(2.9, 1.0, 2.9)
	root.add_child(RifleLook.part(roof, RifleLook.paint(Color(0.45, 0.16, 0.1)), Vector3(0, h + 0.5, 0)))
	root.add_child(RifleLook.box(Vector3(0.02, 0.5, 1.0), RifleLook.paint(Color(0.03, 0.03, 0.03)), Vector3(towards * 1.21, RifleWorld.HIGH_HOUSE_Y, 0)))
	root.add_child(RifleLook.box(Vector3(0.02, 0.08, 1.2), RifleLook.paint(RifleLook.PAINT), Vector3(towards * 1.22, RifleWorld.HIGH_HOUSE_Y + 0.32, 0)))
	return root


# The running target's track: a steel rail between two timber screens it appears from and runs behind.
func rail() -> Node3D:
	var root := Node3D.new()
	var z := RifleWorld.RUNNER_Z
	var reach := RifleWorld.RAIL_X + 3.0
	root.add_child(RifleLook.box(Vector3(reach * 2.0, 0.08, 0.12), RifleLook.steel_post(), Vector3(0, 0.12, z)))
	root.add_child(RifleLook.box(Vector3(reach * 2.0, 0.35, 0.9), RifleLook.earth(), Vector3(0, 0.0, z + 0.7)))
	for side in [-1.0, 1.0]:
		var x: float = side * (RifleWorld.RAIL_X + 1.6)
		root.add_child(RifleLook.box(Vector3(3.4, 2.0, 0.12), RifleLook.timber(), Vector3(x, 1.0, z + 0.8)))
		root.add_child(RifleLook.box(Vector3(3.4, 0.12, 0.16), RifleLook.paint(RifleLook.PAINT), Vector3(x, 1.95, z + 0.82)))
	return root


func pond() -> Node3D:
	var disc := CylinderMesh.new()
	disc.top_radius = RifleWorld.POND_R
	disc.bottom_radius = RifleWorld.POND_R
	disc.height = 0.02
	disc.radial_segments = 48
	var water := RifleLook.part(disc, RifleLook.water(), RifleWorld.POND_AT + Vector3(0, 0.012, 0))
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	water.scale = Vector3(1.0, 1.0, RifleWorld.POND_SQUASH)
	return water


# Reed blades in clumps along the bank the teal spring from and around the back of the pond.
func reeds() -> MultiMeshInstance3D:
	var blade := PrismMesh.new()
	blade.size = Vector3(0.05, 1.0, 0.012)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = blade
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var count := 2400
	mm.instance_count = count
	var a: Vector3 = RifleWorld.REEDS[0]
	var b: Vector3 = RifleWorld.REEDS[1]
	for i in count:
		var at: Vector3
		if i < count * 0.7:
			at = a.lerp(b, rng.randf_range(-0.1, 1.1)) + Vector3(rng.randfn() * 1.0, 0, rng.randfn() * 1.6)
		else:
			var ang := rng.randf_range(-PI * 0.95, PI * 0.15)
			var r := RifleWorld.POND_R * rng.randf_range(0.95, 1.2)
			at = RifleWorld.POND_AT + Vector3(cos(ang) * r, 0, sin(ang) * r * RifleWorld.POND_SQUASH)
		var h := rng.randf_range(1.2, 2.3)
		var lean := Basis(Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized(), rng.randf_range(0.0, 0.25))
		var basis := lean * Basis(Vector3.UP, rng.randf() * TAU) * Basis.from_scale(Vector3(1.0, h, 1.0))
		mm.set_instance_transform(i, Transform3D(basis, at + basis * Vector3(0, 0.5, 0)))
		mm.set_instance_color(i, Color(0.72, 0.62, 0.4).lerp(Color(0.42, 0.48, 0.26), rng.randf()))
	var n := MultiMeshInstance3D.new()
	n.multimesh = mm
	n.material_override = RifleLook.reed()
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return n


# A grassed earth bank across the range: flat top, its face sloping to the field at BERM_Z.
func berm() -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var z0 := RifleWorld.BERM_Z
	var h := RifleWorld.BERM_H
	var run := h / 0.8
	var profile := [Vector2(z0 + 0.5, -0.2), Vector2(z0 - run, h), Vector2(z0 - run - 6.0, h), Vector2(z0 - 2.0 * run - 6.0, -0.2)]
	var xs := [-120.0, 120.0]
	for i in profile.size() - 1:
		var p: Vector2 = profile[i]
		var q: Vector2 = profile[i + 1]
		var quad := [Vector3(xs[0], p.y, p.x), Vector3(xs[1], p.y, p.x), Vector3(xs[1], q.y, q.x), Vector3(xs[0], q.y, q.x)]
		for k in [0, 1, 2, 0, 2, 3]:
			st.add_vertex(quad[k])
	st.generate_normals()
	var n := RifleLook.part(st.commit(), RifleLook.earth())
	return n


# Pines in a loose belt beyond the berm and down both sides: three stacked cones on a trunk, one MultiMesh per part.
func trees() -> Node3D:
	var root := Node3D.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var spots: Array[Transform3D] = []
	var tints: Array[Color] = []
	for i in TREES:
		var at: Vector3
		if i < TREES / 2:
			at = Vector3(rng.randf_range(-130, 130), 0, rng.randf_range(-178, -230))
		else:
			var side := 1.0 if i % 2 == 0 else -1.0
			at = Vector3(side * rng.randf_range(55, 95), 0, rng.randf_range(-150, 10))
		var s := rng.randf_range(0.9, 1.7)
		spots.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * rng.randf_range(0.9, 1.25), s)), at))
		tints.append(Color(0.13, 0.22, 0.11).lerp(Color(0.22, 0.3, 0.13), rng.randf()))
	var tiers := [[2.6, 4.0, 3.2], [2.0, 3.4, 5.4], [1.3, 3.0, 7.4]]
	for tier: Array in tiers:
		var cone := CylinderMesh.new()
		cone.top_radius = 0.0
		cone.bottom_radius = tier[0]
		cone.height = tier[1]
		cone.radial_segments = 8
		cone.rings = 1
		root.add_child(multi(cone, spots.map(func(t: Transform3D) -> Transform3D: return t * Transform3D(Basis.IDENTITY, Vector3(0, tier[2], 0))), tints, needles()))
	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.15
	trunk.bottom_radius = 0.25
	trunk.height = 3.0
	trunk.radial_segments = 6
	trunk.rings = 1
	var bark := RifleLook.plain(Color(0.25, 0.18, 0.12), 0.95)
	root.add_child(multi(trunk, spots.map(func(t: Transform3D) -> Transform3D: return t * Transform3D(Basis.IDENTITY, Vector3(0, 1.5, 0))), [], bark))
	return root


func needles() -> Material:
	var m := RifleLook.scanned("aerial_grass_rock", Color.WHITE, true, 0.12)
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness_texture = null
	m.roughness = 0.95
	return m


func multi(mesh: Mesh, at: Array, tints: Array, mat: Material) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = not tints.is_empty()
	mm.mesh = mesh
	mm.instance_count = at.size()
	for i in at.size():
		mm.set_instance_transform(i, at[i])
		if mm.use_colors:
			mm.set_instance_color(i, tints[i])
	var n := MultiMeshInstance3D.new()
	n.multimesh = mm
	n.material_override = mat
	return n
