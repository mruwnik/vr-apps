extends Node3D

# The range: grass, butts with faces, distance markers, windsocks.
# Butt centre x by distance. Offsets keep the nearer butts from hiding the farther ones; 70 m is on the centre line.
const LANES := {18.0: -3.0, 30.0: 3.0, 50.0: -3.0, 70.0: 0.0, 90.0: 3.0}
const HALF := ArcheryPhysics.BUTT_SIZE / 2.0
const FRONT := ArcheryPhysics.BUTT_THICKNESS / 2.0
const CENTRE := ArcheryPhysics.TARGET_CENTRE_HEIGHT
const SOCK_POLE := 3.0
const SOCK_FULL_SPEED := 6.0
const SOCK_SEGMENTS := 3

# Ring i counts from the centre: 10-9 gold, 8-7 red, 6-5 blue, 4-3 black, 2-1 white.
const FACE_SHADER := """
shader_type spatial;
void fragment() {
	float r = length(UV - vec2(0.5)) * 2.0;
	if (r > 1.0) discard;
	float ring = r * 10.0;
	int i = int(floor(ring));
	vec3 c = vec3(0.96);
	if (i < 2) c = vec3(1.0, 0.8, 0.05);
	else if (i < 4) c = vec3(0.85, 0.08, 0.08);
	else if (i < 6) c = vec3(0.08, 0.38, 0.85);
	else if (i < 8) c = vec3(0.04);
	float edge = min(fract(ring), 1.0 - fract(ring));
	float x_edge = abs(ring - 0.5);
	float line = 1.0 - smoothstep(0.015, 0.045, min(edge, x_edge));
	c = mix(c, (i == 6 || i == 7) ? vec3(0.75) : vec3(0.05), line * 0.8);
	ALBEDO = c;
	ROUGHNESS = 1.0;
}
"""

var wind: ArcheryPhysics.Wind
var butts: Array[Dictionary] = []
var socks: Array[Dictionary] = []


# Earliest crossing of the segment a->b with the ground or a butt's front face; {} if none.
# `offset` is the hit relative to the face centre (x right, y up).
static func hit_test(a: Vector3, b: Vector3, lanes: Dictionary) -> Dictionary:
	var best := {}
	if b.y <= 0.0:
		var f := a.y / (a.y - b.y)
		best = {"kind": "ground", "frac": f, "pos": a.lerp(b, f)}
	for d: float in lanes:
		var plane := -d + FRONT
		if not (a.z > plane and b.z <= plane):
			continue
		var f := (a.z - plane) / (a.z - b.z)
		if not best.is_empty() and f >= best.frac:
			continue
		var p := a.lerp(b, f)
		var offset := Vector2(p.x - lanes[d], p.y - CENTRE)
		if absf(offset.x) > HALF or absf(offset.y) > HALF:
			continue
		best = {"kind": "butt", "frac": f, "pos": p, "distance": d, "offset": offset}
	return best


# Where a flight (its trail) passed the butt at `distance`, in words: right/left and high/low of the face centre where
# it crossed the face's plane, else how far short it came down.
static func miss_words(trail: PackedVector3Array, lanes: Dictionary, distance: float) -> String:
	var plane := -distance + FRONT
	for i in range(1, trail.size()):
		var a := trail[i - 1]
		var b := trail[i]
		if a.z > plane and b.z <= plane:
			var p := a.lerp(b, (a.z - plane) / (a.z - b.z))
			var off := {"moving": false, "side": p.x - lanes[distance], "rise": p.y - CENTRE, "d": Vector2(p.x - lanes[distance], p.y - CENTRE).length()}
			return "%s of the %d m butt" % [RifleWorld.miss_words(off), distance]
	return "%.0f m short of the %d m butt" % [trail[-1].z - plane if trail.size() > 0 else distance, distance]


func segment_hit(a: Vector3, b: Vector3) -> Dictionary:
	var r := hit_test(a, b, LANES)
	if r.get("kind") == "butt":
		r["node"] = butts[LANES.keys().find(r.distance)].node
	return r


func face_for(distance: float) -> float:
	return ArcheryPhysics.face_for_distance(distance)


func _ready() -> void:
	add_ground()
	for d in LANES:
		butts.append(add_butt(d))
	socks.append(add_windsock(Vector3(-3.0, 0.0, -1.5)))
	socks.append(add_windsock(Vector3(-4.0, 0.0, -70.0)))


func _process(delta: float) -> void:
	for s in socks:
		update_sock(s, delta)


func mesh_node(mesh: Mesh, pos: Vector3, color: Color, parent: Node3D) -> MeshInstance3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 1.0
	mesh.material = mat
	var n := MeshInstance3D.new()
	n.mesh = mesh
	n.position = pos
	parent.add_child(n)
	return n


func box(size: Vector3) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = size
	return m


func add_ground() -> void:
	var noise := FastNoiseLite.new()
	noise.frequency = 0.04
	var tex := NoiseTexture2D.new()
	tex.noise = noise
	tex.seamless = true
	tex.width = 512
	tex.height = 512
	tex.color_ramp = Gradient.new()
	tex.color_ramp.colors = PackedColorArray([Color(0.2, 0.38, 0.12), Color(0.34, 0.52, 0.2)])
	var plane := PlaneMesh.new()
	plane.size = Vector2(80, 200)
	var g := mesh_node(plane, Vector3(0, 0, -45), Color.WHITE, self)
	g.mesh.material.albedo_texture = tex
	g.mesh.material.uv1_scale = Vector3(16, 40, 1)
	mesh_node(box(Vector3(6.0, 0.01, 0.1)), Vector3(0, 0.005, 0), Color(0.95, 0.95, 0.9), self)


func add_butt(d: float) -> Dictionary:
	var node := Node3D.new()
	node.name = "Butt%d" % d
	node.position = Vector3(LANES[d], CENTRE, -d)
	add_child(node)
	mesh_node(box(Vector3(1.3, 1.3, 0.1)), Vector3.ZERO, Color(0.78, 0.62, 0.3), node)
	for side in [-0.55, 0.55]:
		mesh_node(box(Vector3(0.06, CENTRE, 0.06)), Vector3(side, -CENTRE / 2.0, -0.09), Color(0.35, 0.24, 0.14), node)
	var shader := Shader.new()
	shader.code = FACE_SHADER
	var mat := ShaderMaterial.new()
	mat.shader = shader
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * face_for(d)
	quad.material = mat
	var face := MeshInstance3D.new()
	face.mesh = quad
	face.position = Vector3(0, 0, FRONT + 0.004)
	node.add_child(face)
	var label := Label3D.new()
	label.text = "%d m" % d
	label.font_size = 96
	label.pixel_size = 0.0035 + d * 0.00012
	label.outline_size = 24
	label.modulate = Color(1, 1, 1)
	label.outline_modulate = Color(0.05, 0.05, 0.05)
	label.position = Vector3(0, 1.2, FRONT + 0.01)
	node.add_child(label)
	return {"distance": d, "node": node}


func add_windsock(at: Vector3) -> Dictionary:
	var root := Node3D.new()
	root.position = at
	add_child(root)
	var pole := CylinderMesh.new()
	pole.top_radius = 0.03
	pole.bottom_radius = 0.04
	pole.height = SOCK_POLE
	mesh_node(pole, Vector3(0, SOCK_POLE / 2.0, 0), Color(0.8, 0.8, 0.8), root)
	var pivot := Node3D.new()
	pivot.position = Vector3(0, SOCK_POLE, 0)
	root.add_child(pivot)
	var seg_len := 1.2 / SOCK_SEGMENTS
	for i in SOCK_SEGMENTS:
		var cone := CylinderMesh.new()
		cone.bottom_radius = lerpf(0.22, 0.08, float(i) / SOCK_SEGMENTS)
		cone.top_radius = lerpf(0.22, 0.08, float(i + 1) / SOCK_SEGMENTS)
		cone.height = seg_len
		var color := Color(1.0, 0.45, 0.05) if i % 2 == 0 else Color(0.97, 0.97, 0.97)
		mesh_node(cone, Vector3(0, seg_len * (i + 0.5), 0), color, pivot).mesh.material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return {"pivot": pivot, "heading": Vector2(0, 1)}


# The sock points downwind and droops toward vertical as the wind drops.
func update_sock(s: Dictionary, delta: float) -> void:
	var w := wind.value()
	var flat := Vector2(w.x, w.z)
	if flat.length() > 0.05:
		s.heading = flat.normalized()
	var droop := deg_to_rad(80.0 * (1.0 - clampf(w.length() / SOCK_FULL_SPEED, 0.0, 1.0)))
	var dir := Vector3(s.heading.x * cos(droop), -sin(droop), s.heading.y * cos(droop))
	var target := Basis(Quaternion(Vector3.UP, dir))
	s.pivot.basis = s.pivot.basis.slerp(target, 1.0 - exp(-delta * 3.0))
