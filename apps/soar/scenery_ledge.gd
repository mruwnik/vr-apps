extends Node3D

# The launch ledge's dressing: boulders on its lip and scattered down the cliff below, and a windsock that points
# downwind and lifts with the wind's strength (limp below a breeze, straight out from about FULL_WIND).

const FULL_WIND := 8.0
const SOCK := "shader_type spatial;
render_mode cull_disabled;
void fragment() {
	ALBEDO = fract(UV.y * 2.5) < 0.5 ? vec3(0.75, 0.12, 0.06) : vec3(0.9, 0.88, 0.84);
	ROUGHNESS = 0.9;
}"

var air: SoarAir
var sock := Node3D.new()
var sock_pivot := Node3D.new()
var flutter := 0.0


func build(terrain: SoarTerrain, p_air: SoarAir, rock: Material) -> void:
	air = p_air
	var ledge := terrain.ledge
	rocks(terrain, rock)
	var at := ledge + Vector3(4.5, 0.0, 1.5)
	at.y = terrain.height(at.x, at.z)
	sock.position = at
	add_child(sock)
	var pole := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 0.025
	pm.bottom_radius = 0.035
	pm.height = 3.2
	pole.mesh = pm
	pole.position.y = 1.6
	var grey := StandardMaterial3D.new()
	grey.albedo_color = Color(0.55, 0.55, 0.52)
	grey.metallic = 0.6
	grey.roughness = 0.4
	pole.material_override = grey
	sock.add_child(pole)
	sock_pivot.position.y = 3.1
	sock.add_child(sock_pivot)
	var cone := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.08
	cm.bottom_radius = 0.2
	cm.height = 1.3
	cm.cap_top = false
	cm.cap_bottom = false
	cone.mesh = cm
	var mat := ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = SOCK
	cone.material_override = mat
	# Cylinder along Y, its narrow top turned to stream along the pivot's -Z.
	cone.transform = Transform3D(Basis(Vector3.RIGHT, -PI / 2.0), Vector3(0, 0, -0.65))
	sock_pivot.add_child(cone)


# Boulders: three noise-deformed rocks, instanced on the ledge's rim (never on the perch itself) and down the face.
func rocks(terrain: SoarTerrain, rock: Material) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var ledge := terrain.ledge
	var spots: Array[Array] = [[], [], []]
	for i in 7:
		var a := lerpf(-PI * 0.95, -PI * 0.05, float(i) / 6.0) + rng.randf_range(-0.2, 0.2)
		var r := rng.randf_range(6.5, 9.0)
		spots[i % 3].append([Vector2(ledge.x + cos(a) * r, ledge.z + sin(a) * r), rng.randf_range(0.8, 2.2)])
	var placed := 0
	while placed < 120:
		var p := Vector2(ledge.x, ledge.z) + Vector2(rng.randf_range(-140, 140), rng.randf_range(-160, 90))
		if p.distance_to(Vector2(ledge.x, ledge.z)) < 14.0:
			continue
		var g := terrain.gradient(p.x, p.y).length()
		if g < 0.5 and rng.randf() < 0.7:
			continue
		spots[placed % 3].append([p, rng.randf_range(0.6, 3.5)])
		placed += 1
	for v in 3:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = boulder(v)
		mm.instance_count = spots[v].size()
		for i in spots[v].size():
			var p: Vector2 = spots[v][i][0]
			var s: float = spots[v][i][1]
			var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * rng.randf_range(0.6, 1.0), s))
			mm.set_instance_transform(i, Transform3D(b, Vector3(p.x, terrain.height(p.x, p.y) - 0.3 * s, p.y)))
		var n := MultiMeshInstance3D.new()
		n.multimesh = mm
		n.material_override = rock
		n.visibility_range_end = 1500.0
		add_child(n)


static func boulder(variant: int) -> ArrayMesh:
	var sphere := SphereMesh.new()
	sphere.radial_segments = 14
	sphere.rings = 8
	var arrays := sphere.get_mesh_arrays()
	var noise := FastNoiseLite.new()
	noise.seed = variant
	noise.frequency = 1.3
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for i in verts.size():
		var v := verts[i]
		var bump := 1.0 + 0.35 * noise.get_noise_3dv(v * 1.0)
		# Planes cut a few flat facets, as fractured rock has.
		verts[i] = Vector3(v.x * bump, minf(v.y * bump, 0.3 + 0.1 * variant), v.z * bump * 0.85)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	for i in index:
		st.add_vertex(verts[i])
	st.generate_normals()
	return st.commit()


func update(delta: float) -> void:
	var w := Vector2(air.wind.x, air.wind.z)
	var speed := w.length()
	flutter += delta * (2.0 + speed)
	var lift := clampf(speed / FULL_WIND, 0.0, 1.0)
	var droop := lerpf(1.45, 0.05, lift) + 0.04 * sin(flutter * 1.7)
	var yaw := atan2(-w.x, -w.y) + 0.08 * sin(flutter) * lift if speed > 0.1 else 0.0
	sock_pivot.basis = Basis.from_euler(Vector3(-droop, yaw, 0.0), EULER_ORDER_YXZ)
