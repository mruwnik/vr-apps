class_name PaddleScenery
extends Node3D

# The course's world: water, the lake's wooded shore and buoys, or the river's banks, trees, rocks, rapids' foam and
# finish line. Plain shapes; rebuilt when the course changes.

const WATER := preload("res://paddle/water.gdshader")
const RAPIDS := preload("res://paddle/rapids.gdshader")
const WATER_M := 4000.0
const BUOY_R := 0.6
const POLE_M := 8.0
const FLAG := Vector2(3.0, 2.0)
const SHORE_FROM := 1000.0
const SHORE_TO := 1700.0
const BANK_OUT := 160.0
const TREES := 500

var buoys: Array[MeshInstance3D] = []
var buoy_lit := StandardMaterial3D.new()
var buoy_dim := StandardMaterial3D.new()
var flag_mat := StandardMaterial3D.new()


func build(course: PaddleCourse) -> void:
	for c in get_children():
		c.queue_free()
	buoys.clear()
	var water := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(WATER_M, WATER_M)
	water.mesh = plane
	var m := ShaderMaterial.new()
	m.shader = WATER
	water.material_override = m
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(water)
	buoy_lit.albedo_color = Color(1.0, 0.75, 0.1)
	buoy_lit.emission_enabled = true
	buoy_lit.emission = Color(1.0, 0.6, 0.0)
	buoy_lit.emission_energy_multiplier = 1.5
	buoy_dim.albedo_color = Color(0.95, 0.35, 0.08)
	flag_mat.albedo_color = Color(1.0, 0.85, 0.1)
	flag_mat.emission_enabled = true
	flag_mat.emission = Color(1.0, 0.75, 0.0)
	flag_mat.emission_energy_multiplier = 2.0
	flag_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	if course.kind == "river":
		build_river(course)
	else:
		build_lake()


func follow(at: Vector3) -> void:
	get_child(0).position = Vector3(snappedf(at.x, 100.0), 0.0, snappedf(at.z, 100.0))


func build_lake() -> void:
	for i in PaddleCourse.LAKE_BUOYS.size() - 1:
		buoys.append(buoy(PaddleCourse.LAKE_BUOYS[i], 1.6))
	for x in [-6.0, 6.0]:
		buoys.append(buoy(Vector3(x, 0, 0), 0.8))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 96
	var height := func(a: float) -> float: return 25.0 + 30.0 * sin(a * 3.0) + 18.0 * sin(a * 7.0 + 1.0) + 9.0 * sin(a * 13.0)
	for i in n:
		var a0 := TAU * i / n
		var a1 := TAU * (i + 1) / n
		var quad := [ring(a0, SHORE_FROM, -2.0), ring(a1, SHORE_FROM, -2.0), ring(a1, SHORE_TO, height.call(a1)), ring(a0, SHORE_TO, height.call(a0))]
		st.add_vertex(quad[0])
		st.add_vertex(quad[2])
		st.add_vertex(quad[1])
		st.add_vertex(quad[0])
		st.add_vertex(quad[3])
		st.add_vertex(quad[2])
	st.generate_normals()
	add_child(solid(st.commit(), Color(0.24, 0.36, 0.18)))
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var spots := []
	for i in TREES:
		var a := rng.randf() * TAU
		var r := rng.randf_range(SHORE_FROM + 20.0, SHORE_FROM + 250.0)
		var rise: float = (r - SHORE_FROM) / (SHORE_TO - SHORE_FROM) * (height.call(a) + 2.0) - 2.0
		spots.append(Vector3(cos(a) * r, rise, sin(a) * r))
	add_child(trees(spots, rng))


static func ring(a: float, r: float, y: float) -> Vector3:
	return Vector3(cos(a) * r, y, sin(a) * r)


func build_river(course: PaddleCourse) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var spots := []
	for side in [-1.0, 1.0]:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var rows := []
		var s := -200.0
		while s <= PaddleCourse.RIVER_M + 200.0:
			var c := course.along(clampf(s, 0.0, PaddleCourse.RIVER_M))
			var at: Vector3 = c.at + c.tangent * (s - clampf(s, 0.0, PaddleCourse.RIVER_M))
			var edge: Vector3 = at + c.right * side * course.half_width(clampf(s, 0.0, PaddleCourse.RIVER_M))
			rows.append([edge + Vector3(0, -1.0, 0), edge + c.right * side * 3.0 + Vector3(0, 1.2, 0), edge + c.right * side * BANK_OUT + Vector3(0, 12.0, 0)])
			if rng.randf() < 0.9:
				for k in 3:
					spots.append(edge + c.right * side * rng.randf_range(5.0, 60.0) + Vector3(0, 1.5, 0))
			s += PaddleCourse.RIVER_STEP
		for i in rows.size() - 1:
			for j in 2:
				var a: Vector3 = rows[i][j]
				var b: Vector3 = rows[i][j + 1]
				var c2: Vector3 = rows[i + 1][j + 1]
				var d: Vector3 = rows[i + 1][j]
				var tris := [a, c2, b, a, d, c2] if side > 0 else [a, b, c2, a, c2, d]
				for v in tris:
					st.add_vertex(v)
		st.generate_normals()
		add_child(solid(st.commit(), Color(0.27, 0.4, 0.2)))
	add_child(trees(spots, rng))
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color(0.42, 0.4, 0.38)
	stone.roughness = 0.9
	for r in course.rocks:
		var rock := MeshInstance3D.new()
		var ball := SphereMesh.new()
		ball.radius = r.r
		ball.height = r.r * 1.3
		rock.mesh = ball
		rock.material_override = stone
		rock.position = r.at + Vector3(0, 0.15, 0)
		add_child(rock)
		add_child(foam(r.at, r.r * 2.0, 0.35))
	for r: Array in PaddleCourse.RAPIDS:
		add_child(whitewater(course, r[0] - PaddleCourse.RAMP_M, r[1] + PaddleCourse.RAMP_M))
	var line := course.along(PaddleCourse.FINISH_S)
	for side in [-1.0, 1.0]:
		var post := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.2
		cyl.bottom_radius = 0.2
		cyl.height = 6.0
		post.mesh = cyl
		post.position = line.at + line.right * side * (course.half_width(PaddleCourse.FINISH_S) + 1.0) + Vector3(0, 3.0, 0)
		post.material_override = buoy_dim
		add_child(post)
	var banner := MeshInstance3D.new()
	var bar := BoxMesh.new()
	bar.size = Vector3(2.0 * course.half_width(PaddleCourse.FINISH_S) + 2.0, 0.8, 0.1)
	banner.mesh = bar
	banner.material_override = buoy_lit
	banner.transform = Transform3D(Basis(Vector3.UP, atan2(-line.tangent.x, -line.tangent.z)), line.at + Vector3(0, 5.6, 0))
	add_child(banner)


# A buoy; turning marks carry a pole and flag that show (lit) while it is the one to go for.
func buoy(at: Vector3, scale: float) -> MeshInstance3D:
	var b := MeshInstance3D.new()
	var ball := SphereMesh.new()
	ball.radius = BUOY_R * scale
	ball.height = 2.0 * BUOY_R * scale
	b.mesh = ball
	b.material_override = buoy_dim
	b.position = at + Vector3(0, 0.2 * scale, 0)
	var beacon := Node3D.new()
	beacon.name = "beacon"
	var pole := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.06
	cyl.bottom_radius = 0.08
	cyl.height = POLE_M
	pole.mesh = cyl
	pole.position = Vector3(0, POLE_M / 2.0, 0)
	pole.material_override = buoy_lit
	beacon.add_child(pole)
	var flag := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = FLAG
	flag.mesh = quad
	flag.material_override = flag_mat
	flag.position = Vector3(FLAG.x / 2.0, POLE_M - FLAG.y / 2.0, 0)
	beacon.add_child(flag)
	beacon.add_child(flag.duplicate())
	beacon.get_child(2).rotation.y = PI / 2
	beacon.get_child(2).position = Vector3(0, POLE_M - FLAG.y / 2.0, FLAG.x / 2.0)
	beacon.visible = false
	b.add_child(beacon)
	add_child(b)
	return b


# The next buoy lights its pole and flag; the start line's pair shows only when it's the way home.
func light(next: int) -> void:
	var home := next == PaddleCourse.LAKE_BUOYS.size() - 1
	for i in buoys.size():
		var gate := i >= PaddleCourse.LAKE_BUOYS.size() - 1
		var lit := (i == next and not gate) or (gate and home)
		buoys[i].material_override = buoy_lit if lit else buoy_dim
		buoys[i].visible = not gate or home
		buoys[i].get_node("beacon").visible = lit


static func solid(mesh: Mesh, colour: Color) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = colour
	mat.roughness = 1.0
	m.material_override = mat
	return m


static func trees(spots: Array, rng: RandomNumberGenerator) -> MultiMeshInstance3D:
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 2.2
	cone.height = 9.0
	cone.radial_segments = 8
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.13, 0.27, 0.15)
	cone.material = mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = cone
	mm.instance_count = spots.size()
	for i in spots.size():
		var size := rng.randf_range(0.7, 1.6)
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3(size, size * rng.randf_range(0.9, 1.4), size)), spots[i] + Vector3(0, 4.5 * size, 0)))
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	return node


# A ribbon over the river from s0 to s1 with running foam streaks, as strong as the rapid there.
static func whitewater(course: PaddleCourse, s0: float, s1: float) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rows := []
	var s := s0
	while s <= s1:
		var c := course.along(s)
		var half := course.half_width(s) * 0.95
		var a := Color(1, 1, 1, course.rapid(s))
		rows.append([[c.at - c.right * half + Vector3(0, 0.03, 0), Vector2(0, s), a], [c.at + c.right * half + Vector3(0, 0.03, 0), Vector2(1, s), a]])
		s += 2.0
	for i in rows.size() - 1:
		var quad: Array = [rows[i][0], rows[i][1], rows[i + 1][1], rows[i + 1][0]]
		for k in [0, 1, 2, 0, 2, 3]:
			st.set_color(quad[k][2])
			st.set_uv(quad[k][1])
			st.add_vertex(quad[k][0])
	var m := MeshInstance3D.new()
	m.mesh = st.commit()
	var mat := ShaderMaterial.new()
	mat.shader = RAPIDS
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return m


static func foam(at: Vector3, size: float, alpha: float) -> MeshInstance3D:
	var f := MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = size / 2.0
	disc.bottom_radius = size / 2.0
	disc.height = 0.02
	disc.radial_segments = 16
	f.mesh = disc
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.92, 0.95, 0.97, alpha)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	f.material_override = mat
	f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	f.position = at + Vector3(0, 0.03, 0)
	return f
