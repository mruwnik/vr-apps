class_name SiegeScenery
extends Node3D
# Where the game happens: a castle wall-walk the player stands on (floor y = 0), its parapet in front holding the
# world's wall segments, round towers at either end, and the field below running out to hills, under a photographed
# sky (common/backgrounds.json) whose sun lights the scene.

const TOWER_UP_M := 3.2
const MERLON_W := 0.3
const TERRAIN_HALF := Vector2(220.0, 220.0)
const TERRAIN_CELLS := 150
const BANNER := Color(0.55, 0.08, 0.07)
const ENEMY := Color(0.12, 0.2, 0.45)
const CANVAS := Color(0.78, 0.74, 0.64)
const TREES := 220

var field_y := 0.0
var ditch := 0.0


func _init(p_field_y: float) -> void:
	field_y = p_field_y
	ditch = SiegeWorld.ditch_m(field_y)
	walk()
	for side in [-1.0, 1.0]:
		tower(Vector3(side * SiegeWorld.TOWER_X, 0.0, SiegeWorld.TOWER_Z))
	var lo: float = SiegeWorld.BATTLEMENT_X[0]
	for i in roundi(SiegeWorld.BATTLEMENT_X[1] - lo):
		for side in [-1.0, 1.0]:
			add_child(parapet(Vector3(side * (lo + 0.5 + i), 0.0, SiegeWorld.WALL_Z)))
	terrain()
	moat()
	trees()
	camp()


# The walk and the wall under it, down into the field.
func walk() -> void:
	var depth := SiegeWorld.WALK_BACK - SiegeWorld.WALK_FRONT
	var foot := field_y - ditch
	var mid := (SiegeWorld.WALK_FRONT + SiegeWorld.WALK_BACK) / 2.0
	SiegeLook.block(self, Vector3(2.0 * SiegeWorld.WALK_HALF_M, 0.1 - foot + 1.0, depth), Vector3(0, (foot - 1.0 - 0.1) / 2.0, mid), SiegeLook.stone())
	SiegeLook.block(self, Vector3(2.0 * SiegeWorld.WALK_HALF_M, 0.12, depth - 0.1), Vector3(0, -0.06, mid + 0.05), SiegeLook.flags())
	# A battered plinth along the foot and a string course under the parapet break up the face.
	var plinth := SiegeLook.block(self, Vector3(2.0 * SiegeWorld.WALK_HALF_M, 2.0, 0.8), Vector3(0, foot, SiegeWorld.WALK_FRONT - 0.15), SiegeLook.stone())
	plinth.rotation.x = -0.25
	SiegeLook.block(self, Vector3(2.0 * SiegeWorld.WALK_HALF_M, 0.18, 0.12), Vector3(0, -0.25, SiegeWorld.WALK_FRONT - 0.05), SiegeLook.stone())
	# Low wall on the courtyard side.
	SiegeLook.block(self, Vector3(2.0 * SiegeWorld.WALK_HALF_M, SiegeWorld.REAR_H, SiegeWorld.REAR_T), Vector3(0, SiegeWorld.REAR_H / 2.0, SiegeWorld.WALK_BACK - SiegeWorld.REAR_T / 2.0), SiegeLook.stone())


# One parapet unit: breastwork and two merlons with copings, the same shape as the world's wall segments.
static func parapet(at: Vector3) -> Node3D:
	var s := Node3D.new()
	s.position = at
	var t := SiegeWorld.WALL_T
	var low := 0.9
	SiegeLook.block(s, Vector3(SiegeWorld.SEGMENT_W, low, t), Vector3(0, low / 2.0, 0), SiegeLook.stone())
	SiegeLook.block(s, Vector3(SiegeWorld.SEGMENT_W, 0.06, t + 0.06), Vector3(0, low + 0.03, 0), SiegeLook.coping())
	for dx in [-0.3, 0.3]:
		var h := SiegeWorld.WALL_H - low
		SiegeLook.block(s, Vector3(MERLON_W, h, t), Vector3(dx, low + h / 2.0, 0), SiegeLook.stone())
		SiegeLook.block(s, Vector3(MERLON_W + 0.06, 0.06, t + 0.06), Vector3(dx, SiegeWorld.WALL_H + 0.03, 0), SiegeLook.coping())
	return s


# What a parapet segment leaves when a blast takes it: a ragged stump and fallen blocks on the walk.
static func rubble(at: Vector3, seed: int) -> Node3D:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var s := Node3D.new()
	s.position = at
	for i in 5:
		var w := rng.randf_range(0.18, 0.32)
		var h := rng.randf_range(0.15, 0.45)
		SiegeLook.block(s, Vector3(w, h, SiegeWorld.WALL_T), Vector3(-0.4 + 0.2 * i, h / 2.0, 0), SiegeLook.stone())
	for i in 4:
		var b := SiegeLook.block(s, Vector3.ONE * rng.randf_range(0.12, 0.22), Vector3(rng.randf_range(-0.5, 0.5), 0.08, rng.randf_range(0.25, 0.8)), SiegeLook.stone())
		b.rotation = Vector3(rng.randf() * 0.4, rng.randf() * TAU, rng.randf() * 0.4)
	return s


func tower(at: Vector3) -> void:
	var t := Node3D.new()
	t.position = at
	add_child(t)
	var body := MeshInstance3D.new()
	body.mesh = SiegeLook.lathe(SiegeWorld.tower_body(field_y).slice(1, 6)
		+ PackedVector2Array([Vector2(SiegeWorld.TOWER_R, TOWER_UP_M), Vector2(0.01, TOWER_UP_M)]), 28)
	body.material_override = SiegeLook.stone()
	t.add_child(body)
	var merlons := 14
	for i in merlons:
		var a := TAU * i / merlons
		var m := SiegeLook.block(t, Vector3(0.6, 0.8, 0.35), Vector3(sin(a), 0, cos(a)) * (SiegeWorld.TOWER_R - 0.175) + Vector3(0, SiegeWorld.MERLON_TOP_Y - 0.4, 0), SiegeLook.stone())
		m.rotation.y = a
	var roof := MeshInstance3D.new()
	roof.mesh = SiegeLook.lathe(PackedVector2Array([Vector2(SiegeWorld.ROOF_R, SiegeWorld.EAVE_Y), Vector2(0.02, SiegeWorld.ROOF_TOP_Y)]), 24)
	roof.material_override = SiegeLook.roof()
	t.add_child(roof)
	for i in 4:
		var a := TAU * (i + 0.5) / 4
		SiegeLook.beam(t, Vector3(sin(a), 0, cos(a)) * SiegeWorld.DRUM_R * 0.85 + Vector3(0, TOWER_UP_M, 0), Vector3(sin(a), 0, cos(a)) * SiegeWorld.DRUM_R * 0.85 + Vector3(0, SiegeWorld.EAVE_Y, 0), 0.18, 0.18, SiegeLook.dark_timber())
	SiegeLook.beam(t, Vector3(0, SiegeWorld.ROOF_TOP_Y - 0.5, 0), Vector3(0, SiegeWorld.ROOF_TOP_Y + 2.5, 0), 0.06, 0.06, SiegeLook.dark_timber())
	var flag := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(1.4, 0.8)
	flag.mesh = q
	flag.material_override = SiegeLook.cloth(BANNER)
	flag.position = Vector3(0.72, SiegeWorld.ROOF_TOP_Y + 2.05, 0)
	flag.rotation.y = 0.4
	t.add_child(flag)


# The world's terrain (without the walk or the moat's surface, which are drawn as stone and water).
func height(x: float, z: float) -> float:
	return SiegeWorld.terrain_y(x, z, field_y)


# Grid lines bunch up near the wall, where the ditch is and where the player looks down.
static func spread(near: float, far: float, n: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for i in n + 1:
		out.append(lerpf(near, far, pow(float(i) / n, 1.8)))
	return out


func terrain() -> void:
	var xs := spread(0.0, -TERRAIN_HALF.x, TERRAIN_CELLS / 2)
	xs.reverse()
	xs.append_array(spread(0.0, TERRAIN_HALF.x, TERRAIN_CELLS / 2).slice(1))
	var zs := spread(SiegeWorld.WALK_BACK - 0.01, -1.6 * TERRAIN_HALF.y, TERRAIN_CELLS)
	zs.reverse()
	zs.append_array(spread(SiegeWorld.WALK_BACK - 0.01, 0.5 * TERRAIN_HALF.y, TERRAIN_CELLS / 3).slice(1))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for z in zs:
		for x in xs:
			var e := 0.5
			st.set_normal(Vector3(height(x - e, z) - height(x + e, z), 2.0 * e, height(x, z - e) - height(x, z + e)).normalized())
			st.add_vertex(Vector3(x, height(x, z), z))
	var w := xs.size()
	for j in zs.size() - 1:
		for i in w - 1:
			var a := j * w + i
			var b := a + w
			st.add_index(a)
			st.add_index(a + 1)
			st.add_index(b)
			st.add_index(a + 1)
			st.add_index(b + 1)
			st.add_index(b)
	var mesh := MeshInstance3D.new()
	mesh.mesh = st.commit()
	mesh.material_override = SiegeLook.terrain()
	add_child(mesh)


# Still water along the ditch floor, at the world's moat level.
func moat() -> void:
	if ditch <= 0.0:
		return
	var plane := PlaneMesh.new()
	plane.size = Vector2(2.0 * TERRAIN_HALF.x, SiegeWorld.MOAT_M)
	var n := MeshInstance3D.new()
	n.mesh = plane
	n.material_override = SiegeLook.water()
	n.position = Vector3(0, SiegeWorld.moat_y(field_y), SiegeWorld.WALK_FRONT - plane.size.y / 2.0)
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(n)


# Pines on the rising ground either side of the field and behind the castle; one draw for all of them.
func trees() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var profile := PackedVector2Array([Vector2(0.25, 0.0), Vector2(0.2, 1.2)])
	for i in 4:
		var y := 1.2 + i * 1.9
		profile.append_array([Vector2(2.2 - i * 0.45, y), Vector2(0.6 - i * 0.1, y + 2.4)])
	profile.append(Vector2(0.01, 10.0))
	var mesh := SiegeLook.lathe(profile, 9)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = TREES
	var placed := 0
	while placed < TREES:
		var x := rng.randf_range(-160.0, 160.0)
		var z := rng.randf_range(-200.0, 60.0)
		var clear := absf(x) < SiegeWorld.FLAT_HALF_X + 12.0 and z > SiegeWorld.FLAT_FAR_Z - 25.0
		if clear or Vector2(x, z).length() > 170.0 or (z > SiegeWorld.WALK_FRONT - SiegeWorld.DITCH_OUT_M - 8.0 and absf(x) < SiegeWorld.WALK_HALF_M + 10.0):
			continue
		var size := rng.randf_range(0.7, 1.5)
		mm.set_instance_transform(placed, Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(size, size * rng.randf_range(0.9, 1.3), size)), Vector3(x, height(x, z) - 0.3, z)))
		mm.set_instance_color(placed, Color(rng.randf_range(0.8, 1.0), 1.0, rng.randf_range(0.8, 1.0)).darkened(rng.randf_range(0.0, 0.4)))
		placed += 1
	var n := MultiMeshInstance3D.new()
	n.multimesh = mm
	n.material_override = SiegeLook.needles()
	add_child(n)


# The besiegers' tents and standards beyond the catapults.
func camp() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var bell := SiegeLook.lathe(PackedVector2Array([Vector2(2.2, 0.0), Vector2(2.2, 1.1), Vector2(1.6, 1.5), Vector2(0.06, 3.4)]), 16)
	for i in 9:
		var x := rng.randf_range(-36.0, 36.0)
		var z := rng.randf_range(-78.0, -98.0)
		var t := MeshInstance3D.new()
		t.mesh = bell
		t.material_override = SiegeLook.cloth(CANVAS if i % 3 else ENEMY.lightened(0.25))
		t.position = Vector3(x, height(x, z), z)
		t.scale = Vector3.ONE * rng.randf_range(0.8, 1.2)
		add_child(t)
		SiegeLook.beam(t, Vector3(0, 3.3, 0), Vector3(0, 4.3, 0), 0.05, 0.05, SiegeLook.dark_timber())
	for x in [-20.0, 0.0, 20.0]:
		var z := -72.0
		var base := Vector3(x, height(x, z), z)
		SiegeLook.beam(self, base, base + Vector3(0, 7.0, 0), 0.1, 0.1, SiegeLook.dark_timber())
		var flag := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(1.0, 1.8)
		flag.mesh = q
		flag.material_override = SiegeLook.cloth(ENEMY)
		flag.position = base + Vector3(0.55, 5.9, 0)
		add_child(flag)
