extends Node3D
# Draws the tree, its cuts, the chopping block and rounds, chips and split pieces. Every kerf is a wedge cut (CSG)
# out of the trunk to exactly the game's depth, along its bearing, in its blade plane; wood.gdshader shows bark,
# bark torn from the mouths, end grain on the cut faces and a flash on a fresh bite. When the tree falls the trunk
# parts at the notch floor, where the fall pivots, into the falling log and the stump.

const FLASH_S := 0.4
const OUTSIDE_M := 0.15
const SIDES := 48
const SHOWN_KERFS := 16
const GUIDE_NEAR_M := 0.12
const GUIDE_FAR_M := 0.55
const GUIDE := Color(1.0, 0.9, 0.7)
const GUIDE_ALIGNED := Color(0.45, 1.0, 0.5)
const PIECE_LIE_S := 6.0
const BLOCK_R := [0.35, 0.38]
const FLOOR_CENTRE := Vector3(0.4, 0.004, -0.6)
const GRASS := Color(0.22, 0.35, 0.15)
const PALE := Color(0.82, 0.74, 0.6)
const CROWN := [[0.0, 9.0, 0.0, 2.0], [1.1, 8.0, 0.4, 1.4], [-0.9, 8.4, -0.6, 1.5], [0.3, 10.6, -0.4, 1.6], [-0.4, 7.4, 0.9, 1.2], [0.8, 11.6, 0.3, 1.1]]

var sim: WoodcutSim
var axe: WoodcutAxe
var guide_on := true
var pivot := Node3D.new()
var trunk: CSGCombiner3D
var stump: CSGCombiner3D
var cuts: Array[CSGMesh3D] = []
var wood: ShaderMaterial
var flag := Node3D.new()
var round_node := MeshInstance3D.new()
var grain := MeshInstance3D.new()
var shown_round := {}
var procedural: Array[Node3D] = []
var fx := WoodcutFx.new()
var flash_t := 0.0
var flash_kerf := -1


static func flat(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	return m


func part(parent: Node3D, mesh: Mesh, material: Material, at: Vector3) -> MeshInstance3D:
	var n := MeshInstance3D.new()
	n.mesh = mesh
	n.material_override = material
	n.position = at
	parent.add_child(n)
	return n


func _ready() -> void:
	var grass := PlaneMesh.new()
	grass.size = Vector2(80, 80)
	procedural.append(part(self, grass, flat(GRASS), Vector3.ZERO))
	var litter := PlaneMesh.new()
	litter.size = Vector2(7, 7)
	part(self, litter, WoodcutLook.forest_floor(), FLOOR_CENTRE)
	add_child(pivot)
	var block := CylinderMesh.new()
	block.top_radius = BLOCK_R[0]
	block.bottom_radius = BLOCK_R[1]
	block.height = WoodcutSim.BLOCK_H
	part(self, block, WoodcutLook.wood(BLOCK_R[0], 0.45), WoodcutSim.BLOCK_CENTRE + Vector3(0, WoodcutSim.BLOCK_H / 2.0, 0))
	var pole := CylinderMesh.new()
	pole.top_radius = 0.03
	pole.bottom_radius = 0.03
	pole.height = 3.0
	part(flag, pole, flat(PALE), Vector3(0, 1.5, 0))
	var cloth := BoxMesh.new()
	cloth.size = Vector3(0.6, 0.4, 0.02)
	part(flag, cloth, WoodcutLook.cloth(), Vector3(0.3, 2.7, 0))
	add_child(flag)
	add_child(round_node)
	var line := BoxMesh.new()
	grain.mesh = line
	grain.material_override = flat(Color(0.08, 0.05, 0.03))
	round_node.add_child(grain)
	fx.floor_at = floor_at
	add_child(fx)


func floor_at(p: Vector3) -> float:
	var b := Vector2(p.x - WoodcutSim.BLOCK_CENTRE.x, p.z - WoodcutSim.BLOCK_CENTRE.z)
	if b.length() < BLOCK_R[0]:
		return WoodcutSim.BLOCK_H + (WoodcutSim.ROUND_H if round_node.visible and b.length() < shown_round.get("r", 0.0) else 0.0)
	return 0.0


# Effects and the axe once each, out of sight under the ground, so their pipelines compile at load.
func warm_up() -> void:
	fx.warm()
	var hidden := Vector3(0.0, -6.0, -3.0)
	pieces({"r": 0.2, "shift": 0.0, "grain_deg": 0.0}, 0.0, true, hidden)
	var axe_look := WoodcutAxeLook.build(WoodcutSim.HANDLE_HATCHET_M)
	axe_look.position = hidden
	add_child(axe_look)
	get_tree().create_timer(1.0).timeout.connect(axe_look.queue_free)


func set_quality(i: int) -> void:
	fx.quality = i


func reset() -> void:
	pivot.transform = Transform3D.IDENTITY
	for c in pivot.get_children():
		c.free()
	if stump:
		stump.free()
		stump = null
	fx.clear()
	wood = WoodcutLook.wood(sim.radius)
	trunk = log_node()
	pivot.add_child(trunk)
	part(trunk, WoodcutLook.fall_arrow(sim.marker_deg, sim.radius), WoodcutLook.paint(), Vector3.ZERO)
	for c: Array in CROWN:
		var ball := SphereMesh.new()
		ball.radius = c[3]
		ball.height = c[3] * 1.5
		ball.radial_segments = 10
		ball.rings = 5
		var leaves := part(pivot, ball, WoodcutLook.leaves(), sim.centre + Vector3(c[0], c[1], c[2]))
		leaves.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	flag.position = sim.marker_pos()
	cuts.clear()
	refresh()


# The trunk's frame: on the ground under the axis, so the stump and the log share it and the kerf uniforms.
func log_node() -> CSGCombiner3D:
	var root := CSGCombiner3D.new()
	root.position = Vector3(sim.centre.x, 0.0, sim.centre.z)
	var cyl := CSGCylinder3D.new()
	cyl.radius = sim.radius
	cyl.height = WoodcutSim.TREE_H
	cyl.sides = SIDES
	cyl.material = wood
	cyl.position.y = WoodcutSim.TREE_H / 2.0
	root.add_child(cyl)
	return root


func refresh() -> void:
	for c in cuts:
		c.free()
	cuts.clear()
	for k: Dictionary in sim.kerfs:
		cuts.append(wedge(k))
		trunk.add_child(cuts[-1])
	if sim.phase != "standing" and not stump:
		part_trunk()
	show_kerfs()
	show_round()


# Parts the trunk at the notch floor: the log keeps what is above, a stump with its own copy of the cuts what is below.
func part_trunk() -> void:
	var floor_y: float = sim.notch().get("floor_y", 0.0)
	stump = log_node()
	for k: Dictionary in sim.kerfs:
		stump.add_child(wedge(k))
	for pair in [[trunk, CSGShape3D.OPERATION_SUBTRACTION], [stump, CSGShape3D.OPERATION_INTERSECTION]]:
		var box := CSGBox3D.new()
		box.size = Vector3(4.0 * sim.radius, floor_y + 1.0, 4.0 * sim.radius)
		box.position.y = (floor_y - 1.0) / 2.0
		box.operation = pair[1]
		box.material = wood
		pair[0].add_child(box)
	add_child(stump)


# A kerf as drawn is exactly the wood the game took (WoodcutSim.in_wood): at every lateral sample a wedge with its
# apex on the floor there, its faces as steep as the axe head, out past the bark; straight between samples. Frame: X
# along the edge, Y the blade plane's normal, Z into the wood.
func wedge(k: Dictionary) -> CSGMesh3D:
	var span := WoodcutSim.cut_span(k)
	var first := maxi(span.x - 1, 0)
	var last := mini(span.y + 1, WoodcutSim.LATERAL_N - 1)
	var outside := WoodcutSim.NO_CUT - OUTSIDE_M
	var sections := []
	for i in range(first, last + 1):
		var u := lateral(i)
		var top: float = k.floor[i]
		var half: float = WoodcutSim.wedge_slope * (top - outside)
		sections.append([Vector3(u, 0, top), Vector3(u, half, outside), Vector3(u, -half, outside)])
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in sections.size() - 1:
		var a: Array = sections[j]
		var b: Array = sections[j + 1]
		var mid: Vector3 = (a[0] + a[1] + a[2] + b[0] + b[1] + b[2]) / 6.0
		for f in 3:
			var g := (f + 1) % 3
			for tri in [[a[f], a[g], b[g]], [a[f], b[g], b[f]]]:
				face(st, tri, (tri[0] + tri[1] + tri[2]) / 3.0 - mid)
	face(st, sections[0], Vector3.LEFT)
	face(st, sections[-1], Vector3.RIGHT)
	st.generate_normals()
	var node := CSGMesh3D.new()
	node.mesh = st.commit()
	node.material = wood
	node.operation = CSGShape3D.OPERATION_SUBTRACTION
	node.transform = Transform3D(Basis(k.side, k.normal, k.in), k.point - trunk.position)
	return node


static func lateral(i: int) -> float:
	return i * WoodcutSim.LATERAL_M - WoodcutSim.LATERAL_HALF_M


# Clockwise seen from `out`, Godot's front face.
static func face(st: SurfaceTool, tri: Array, out: Vector3) -> void:
	var n: Vector3 = (tri[1] - tri[0]).cross(tri[2] - tri[0])
	if n.length_squared() < 1e-14:
		return
	for v in ([tri[0], tri[2], tri[1]] if n.dot(out) > 0.0 else tri):
		st.add_vertex(v)


func show_kerfs() -> void:
	var order := range(sim.kerfs.size())
	order.sort_custom(func(a: int, b: int) -> bool: return sim.kerfs[a].depth > sim.kerfs[b].depth)
	order = order.slice(0, SHOWN_KERFS)
	var points := PackedVector4Array()
	var normals := PackedVector4Array()
	var ins := PackedVector4Array()
	for i: int in order:
		var k: Dictionary = sim.kerfs[i]
		var span := WoodcutSim.cut_span(k)
		var u_mid := (lateral(span.x) + lateral(span.y)) / 2.0
		var p: Vector3 = k.point + k.side * u_mid - trunk.position
		var bite := 0.0
		for j in range(span.x, span.y + 1):
			bite = maxf(bite, k.floor[j] - sim.surface_in(k, lateral(j)))
		points.append(Vector4(p.x, p.y, p.z, WoodcutSim.wedge_slope * bite))
		normals.append(Vector4(k.normal.x, k.normal.y, k.normal.z, (lateral(span.y) - lateral(span.x)) / 2.0))
		ins.append(Vector4(k.in.x, k.in.y, k.in.z, minf(0.008 + 0.15 * k.depth, 0.035)))
	for i in SHOWN_KERFS - order.size():
		points.append(Vector4.ZERO)
		normals.append(Vector4.ZERO)
		ins.append(Vector4.ZERO)
	wood.set_shader_parameter("kerf_count", order.size())
	wood.set_shader_parameter("kerf_point", points)
	wood.set_shader_parameter("kerf_normal", normals)
	wood.set_shader_parameter("kerf_in", ins)
	wood.set_shader_parameter("flash_kerf", order.find(flash_kerf))


# The round on the block in its own frame: X across the grain, Z along it, rings centred on the original log.
func show_round() -> void:
	round_node.visible = not sim.rounds.is_empty()
	if not round_node.visible:
		shown_round = {}
		return
	var r: Dictionary = sim.rounds[0]
	if r == shown_round:
		return
	shown_round = r.duplicate()
	var cyl := CylinderMesh.new()
	cyl.top_radius = r.r
	cyl.bottom_radius = r.r
	cyl.height = WoodcutSim.ROUND_H
	cyl.radial_segments = 32
	var m := WoodcutLook.wood(sim.radius)
	m.set_shader_parameter("ring_centre", Vector2(-r.shift, 0.0))
	round_node.mesh = cyl
	round_node.material_override = m
	round_node.transform = round_frame(r, WoodcutSim.BLOCK_H + WoodcutSim.ROUND_H / 2.0)
	grain.mesh.size = Vector3(0.008, 0.003, 2.0 * r.r)
	grain.position = Vector3(0, WoodcutSim.ROUND_H / 2.0, 0)


static func round_frame(r: Dictionary, y: float) -> Transform3D:
	var g := WoodcutSim.bearing_dir(r.grain_deg)
	var side := Vector3.UP.cross(g)
	return Transform3D(Basis(side, Vector3.UP, g), WoodcutSim.BLOCK_CENTRE + side * r.shift + Vector3(0, y, 0))


func hit(result: Dictionary) -> void:
	var e: float = result.energy
	match result.kind:
		"cut":
			flash_kerf = result.kerf
			flash_t = FLASH_S
			fx.burst(result.pos, result.normal, result.plane, e, clampf(1.0 - result.depth / 0.03, 0.15, 0.9))
		"glance", "jam":
			fx.burst(result.pos, result.normal, result.plane, e * 0.2, 0.9)
		"bounce":
			fx.burst(result.pos, Vector3.UP, Vector3.ZERO, e * 0.1, 0.2)
		"split", "slab":
			fx.burst(result.pos, Vector3.UP, Vector3.ZERO, e, 0.1)
			pieces(shown_round, result.lat, result.kind == "split", Vector3.ZERO)


# What came off the round: both halves for a split, the slab beyond `lat` otherwise. Each tips over its outer
# bottom edge, falls to the ground split face up, lies a while and goes.
func pieces(r: Dictionary, lat: float, split: bool, offset: Vector3) -> void:
	if r.is_empty():
		return
	var spans := [[-r.r, 0.0], [0.0, r.r]] if split else [[lat, r.r] if lat > 0.0 else [-r.r, lat]]
	var m := WoodcutLook.wood(sim.radius)
	m.set_shader_parameter("ring_centre", Vector2(-r.shift, 0.0))
	var frame := round_frame(r, WoodcutSim.BLOCK_H)
	for span: Array in spans:
		var dir := 1.0 if span[0] + span[1] > 0.0 else -1.0
		var edge: float = span[1] if dir > 0.0 else span[0]
		var hinge := Node3D.new()
		hinge.transform = frame.translated_local(Vector3(edge, 0, 0))
		hinge.position += offset
		var tip := Node3D.new()
		hinge.add_child(tip)
		var cyl := CSGCylinder3D.new()
		cyl.radius = r.r
		cyl.height = WoodcutSim.ROUND_H
		cyl.sides = 32
		cyl.material = m
		cyl.position = Vector3(-edge, WoodcutSim.ROUND_H / 2.0, 0)
		var box := CSGBox3D.new()
		box.operation = CSGShape3D.OPERATION_INTERSECTION
		box.size = Vector3(span[1] - span[0], WoodcutSim.ROUND_H + 0.02, 2.0 * r.r + 0.02)
		box.position = Vector3((span[0] + span[1]) / 2.0, 0, 0)
		box.material = m
		cyl.add_child(box)
		tip.add_child(cyl)
		add_child(hinge)
		var t := hinge.create_tween()
		t.tween_property(tip, "rotation:z", -dir * PI / 2.0, 0.45).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
		t.parallel().tween_property(hinge, "position:y", hinge.position.y - WoodcutSim.BLOCK_H, 0.45).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
		t.tween_interval(PIECE_LIE_S)
		t.tween_property(hinge, "scale", Vector3.ONE * 0.01, 0.5)
		t.tween_callback(hinge.queue_free)


# The tree turns about the notch floor toward the fall bearing, slowly first, and keeps lying there.
func fall_pose(t: float) -> Transform3D:
	var hinge := Vector3(sim.centre.x, sim.notch().get("floor_y", 0.0), sim.centre.z)
	var axis := Vector3.UP.cross(WoodcutSim.bearing_dir(sim.fall_deg))
	var rot := Basis(axis, deg_to_rad(90.0) * t * t)
	var drop := Vector3(0.0, -(hinge.y - sim.radius) * t * t, 0.0)
	return Transform3D(rot, hinge - rot * hinge + drop)


func _process(delta: float) -> void:
	if sim.phase == "falling":
		pivot.transform = fall_pose(sim.fall_t / WoodcutSim.FALL_S)
	elif sim.phase in ["splitting", "done"]:
		pivot.transform = fall_pose(1.0)
	flash_t = maxf(flash_t - delta, 0.0)
	wood.set_shader_parameter("flash", flash_t / FLASH_S)
	show_guide()


# Where the blade's plane meets the bark near the bit, while the axe is close: green when a swing in that plane
# continues a kerf (it would bite deeper rather than glance or start a new one).
func show_guide() -> void:
	var strength := 0.0
	if guide_on and axe and axe.mode != "none" and sim.phase == "standing":
		var bit := axe.bit()
		var flat_off := Vector3(bit.x - sim.centre.x, 0.0, bit.z - sim.centre.z)
		strength = 1.0 - smoothstep(GUIDE_NEAR_M, GUIDE_FAR_M, flat_off.length() - sim.radius)
		if strength > 0.0 and flat_off.length() > 1e-3:
			var n := axe.frame.y
			var surface := sim.centre + flat_off.normalized() * sim.radius + Vector3(0, bit.y, 0)
			var k := sim.nearest_kerf(surface, n)
			var aligned := k >= 0 and absf(n.dot(sim.kerfs[k].normal)) >= WoodcutSim.GLANCE_COS
			wood.set_shader_parameter("guide_point", surface - trunk.position)
			wood.set_shader_parameter("guide_normal", n)
			wood.set_shader_parameter("guide_color", GUIDE_ALIGNED if aligned else GUIDE)
	wood.set_shader_parameter("guide", strength * 0.8)
