class_name LullFigure
extends Node3D

# One enemy drawn from its body data: each part an ink capsule exactly on its hit capsule, glowing eyes on the part
# that carries the body's `eyes` point, and for every cut a molten face on the limb and on the stump left behind.
# Nothing here knows what a human is. Positions are in the figure's parent frame (the world).

const INK := preload("res://lull/ink.gdshader")
const CUT := preload("res://lull/cut.gdshader")
const OUTLINE := preload("res://lull/outline.gdshader")
const EYE_SHADER := """
shader_type spatial;
render_mode unshaded, shadows_disabled;
uniform vec3 color : source_color = vec3(1.0, 0.86, 0.55);
instance uniform float glow = 1.0;
void fragment() { ALBEDO = color * glow * 3.0; }
"""
# Eyes sit this share of the head's radius to each side, and look this much down the head's axis.
const EYE_SPREAD := 0.4
const EYE_DROP := 0.3
const EYE_SIZE := Vector3(0.2, 0.075, 0.06)
const FACE_T := 0.004
# Game seconds for a hit's flare to settle, and for a dead body's eyes to go out.
const HEAT_S := 0.5
const EYES_OUT_S := 0.35
const DEAD_HEAT := 0.1
const WARD_S := 0.25

static var meshes := {}
static var materials := {}

var body: LullBody
var parts: Array[MeshInstance3D] = []
var outlines: Array[MeshInstance3D] = []
var rest_x: Array[Vector3] = []
var half: PackedFloat32Array = []
var orig_a: PackedInt32Array = []
var eyes: Array[MeshInstance3D] = []
var eye_part := -1
var eye_local: Array[Transform3D] = []
# part -> {"limb", "stump", "stump_face", "anchor", "local"}
var faces := {}
var heat := 1.0
var eye_glow := 1.0
var warded := 0.0
var shown := {}


func _init(b: LullBody) -> void:
	body = b
	var seed := randf() * 10.0
	for i in b.parts.size():
		var p: Dictionary = b.parts[i]
		var a: Vector3 = b.rest[p.a]
		var y: Vector3 = (b.rest[p.b] - a).normalized()
		rest_x.append(any_perpendicular(y))
		half.append(a.distance_to(b.rest[p.b]) / 2.0)
		orig_a.append(p.a)
		var m := MeshInstance3D.new()
		m.mesh = capsule(p.r, half[i] * 2.0)
		m.material_override = ink()
		m.set_instance_shader_parameter("half_len", half[i])
		m.set_instance_shader_parameter("seed", seed + i)
		add_child(m)
		parts.append(m)
		# The outline is a node of its own: instance uniforms (the cut) do not reach a next_pass material.
		var line := MeshInstance3D.new()
		line.mesh = m.mesh
		line.material_override = material("outline", OUTLINE)
		line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		line.set_instance_shader_parameter("half_len", half[i])
		m.add_child(line)
		outlines.append(line)
	add_eyes()


static func any_perpendicular(y: Vector3) -> Vector3:
	return y.cross(Vector3.FORWARD if absf(y.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT).normalized()


static func capsule(r: float, length: float) -> CapsuleMesh:
	var key := "%.4f %.4f" % [r, length]
	if not meshes.has(key):
		var c := CapsuleMesh.new()
		c.radius = r
		c.height = length + 2.0 * r
		c.radial_segments = 16
		c.rings = 6
		meshes[key] = c
	return meshes[key]


static func disc(r: float, length: float) -> CylinderMesh:
	var key := "disc %.4f %.4f" % [r, length]
	if not meshes.has(key):
		var c := CylinderMesh.new()
		c.top_radius = r
		c.bottom_radius = r
		c.height = length
		c.radial_segments = 16
		c.rings = 1
		meshes[key] = c
	return meshes[key]


static func ink() -> ShaderMaterial:
	var key := "ink %d" % LullFx.quality
	if not materials.has(key):
		var m := ShaderMaterial.new()
		m.shader = INK
		m.set_shader_parameter("cracks", LullFx.quality > 0)
		materials[key] = m
	return materials[key]


static func material(key: String, shader: Variant) -> ShaderMaterial:
	if not materials.has(key):
		var m := ShaderMaterial.new()
		if shader is String:
			m.shader = Shader.new()
			m.shader.code = shader
		else:
			m.shader = shader
		materials[key] = m
	return materials[key]


# A part's frame in the rest pose: Y from a to b, origin at a.
func rest_frame(i: int) -> Transform3D:
	var p: Dictionary = body.parts[i]
	var y: Vector3 = (body.rest[p.b] - body.rest[p.a]).normalized()
	return Transform3D(Basis(rest_x[i], y, rest_x[i].cross(y)), body.rest[p.a])


func add_eyes() -> void:
	var at: String = body.def.get("eyes", "")
	if not body.index.has(at):
		return
	var point: int = body.index[at]
	eye_part = body.parts.find_custom(func(p: Dictionary) -> bool: return p.b == point)
	var outward := 1.0
	if eye_part < 0:
		eye_part = body.parts.find_custom(func(p: Dictionary) -> bool: return p.a == point)
		outward = -1.0
	if eye_part < 0:
		return
	var p: Dictionary = body.parts[eye_part]
	var out: Vector3 = (body.rest[p.b] - body.rest[p.a]).normalized() * outward
	var look := (Vector3.FORWARD - out * EYE_DROP).normalized()
	var side := look.cross(Vector3.UP)
	side = side.normalized() if side.length() > 1e-3 else Vector3.RIGHT
	var frame := rest_frame(eye_part).affine_inverse()
	for s: float in [-1.0, 1.0]:
		var dir := (look + side * s * EYE_SPREAD).normalized()
		var xf := Transform3D(Basis.looking_at(dir, out if absf(dir.dot(out)) < 0.95 else Vector3.UP).scaled_local(EYE_SIZE * p.r), body.rest[point] + dir * p.r)
		eye_local.append(frame * xf)
		var m := MeshInstance3D.new()
		var sphere := SphereMesh.new()
		sphere.radius = 1.0
		sphere.height = 2.0
		sphere.radial_segments = 10
		sphere.rings = 5
		m.mesh = sphere
		m.material_override = material("eye", EYE_SHADER)
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(m)
		eyes.append(m)


# Parts that leave with part p when it is cut: p and every part hanging from it.
func carried(p: int) -> Array[int]:
	var out: Array[int] = [p]
	var points := {body.parts[p].b: true}
	var grow := true
	while grow:
		grow = false
		for i in body.parts.size():
			if i not in out and points.has(body.parts[i].a):
				out.append(i)
				points[body.parts[i].b] = true
				grow = true
	return out


func flare(amount: float) -> void:
	heat = maxf(heat, amount)


# A hit the body shrugged off: its rim flashes the ward's cool colour.
func ward(amount: float) -> void:
	warded = maxf(warded, amount)


func pose(e: Dictionary, dt: float) -> void:
	var b := body
	var turn := Basis(Vector3.UP, e.get("yaw", 0.0))
	for i in b.parts.size():
		var p: Dictionary = b.parts[i]
		var a: Vector3 = b.pos[p.a]
		var y: Vector3 = b.pos[p.b] - a
		if y.length() < 1e-6:
			continue
		y = y.normalized()
		var x: Vector3 = parts[i].transform.basis.x if e.dead or p.cut else turn * rest_x[i]
		x -= y * x.dot(y)
		x = x.normalized() if x.length() > 1e-3 else any_perpendicular(y)
		parts[i].transform = Transform3D(Basis(x, y, x.cross(y)), a + y * half[i])
		if p.cut and not faces.has(i):
			add_faces(i)
	for i: int in faces:
		place_faces(i)
	for k in eyes.size():
		eyes[k].transform = parts[eye_part].transform * Transform3D(Basis.IDENTITY, Vector3(0, -half[eye_part], 0)) * eye_local[k]
	var settle := 1.0 - exp(-dt / HEAT_S)
	heat = lerpf(heat, DEAD_HEAT if e.dead else 1.0, settle)
	warded = lerpf(warded, 0.0, 1.0 - exp(-dt / WARD_S))
	if e.dead or (eye_part >= 0 and b.parts[eye_part].cut):
		eye_glow = maxf(eye_glow - dt / EYES_OUT_S, 0.0)
	var hp_max: float = e.get("max_health", 0.0)
	var damage := 0.0 if hp_max <= 0.0 else clampf(1.0 - e.get("health", hp_max) / hp_max, 0.0, 1.0)
	if e.dead:
		damage = maxf(damage, 0.6)
	uniforms({"heat": heat, "damage": damage, "rim": 0.25 if e.dead else 1.0, "ward": warded}, parts)
	uniforms({"rim": 0.25 if e.dead else 1.0, "ward": warded}, outlines)
	uniforms({"glow": eye_glow}, eyes)
	for i: int in faces:
		uniforms({"heat": heat}, [faces[i].limb, faces[i].stump_face])


# Sets instance uniforms that moved since last time.
func uniforms(values: Dictionary, nodes: Array) -> void:
	for k: String in values:
		if absf(shown.get(k + str(nodes[0].get_instance_id()), -1.0) - values[k]) < 0.004:
			continue
		shown[k + str(nodes[0].get_instance_id())] = values[k]
		for n: GeometryInstance3D in nodes:
			n.set_instance_shader_parameter(k, values[k])


# A cut: the limb's face at its cut end, and on the trunk a stub of the limb's width standing out of whatever covers
# the joint (the chest's cap covers the neck) with the stump's face on it.
func add_faces(i: int) -> void:
	var b := body
	var r: float = b.parts[i].r * 0.985
	var limb := MeshInstance3D.new()
	limb.mesh = disc(r, FACE_T)
	limb.material_override = material("cut", CUT)
	limb.set_instance_shader_parameter("radius", r)
	limb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(limb)
	parts[i].set_instance_shader_parameter("cut_a", 1.0)
	outlines[i].set_instance_shader_parameter("cut_a", 1.0)
	var joint: int = orig_a[i]
	var axis: Vector3 = (b.pos[b.parts[i].b] - b.pos[joint]).normalized()
	var away := carried(i)
	var rest_of_body: Array[int] = []
	for k in b.parts.size():
		if k not in away and not b.parts[k].cut:
			rest_of_body.append(k)
	var face := {"limb": limb, "anchor": -1}
	faces[i] = face
	if rest_of_body.is_empty():
		return
	var anchor: int = rest_of_body[0]
	for k in rest_of_body:
		if gap(b.pos[joint], k) < gap(b.pos[joint], anchor):
			anchor = k
	var frame := Basis(any_perpendicular(axis), axis, any_perpendicular(axis).cross(axis))
	var length := clear_of(b.pos[joint], frame, r, rest_of_body) + 0.01
	var stump := Node3D.new()
	var stub := MeshInstance3D.new()
	stub.mesh = disc(r, length)
	stub.material_override = ink()
	stub.set_instance_shader_parameter("half_len", length)
	stub.position.y = length / 2.0
	stump.add_child(stub)
	var stump_face := MeshInstance3D.new()
	stump_face.mesh = disc(r, FACE_T)
	stump_face.material_override = material("cut", CUT)
	stump_face.set_instance_shader_parameter("radius", r)
	stump_face.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	stump_face.position.y = length
	stump.add_child(stump_face)
	add_child(stump)
	face.merge({"stump": stump, "stump_face": stump_face, "anchor": anchor,
			"local": parts[anchor].transform.affine_inverse() * Transform3D(frame, b.pos[joint])}, true)


func gap(p: Vector3, k: int) -> float:
	var q: Dictionary = body.parts[k]
	return p.distance_to(Geometry3D.get_closest_point_to_segment(p, body.pos[q.a], body.pos[q.b])) - q.r


# How far along the frame's Y a disc of radius r must stand off `at` before its rim and centre are outside every part.
func clear_of(at: Vector3, frame: Basis, r: float, among: Array[int]) -> float:
	var t := 0.0
	while t < 0.4:
		var o := at + frame.y * t
		var points: Array[Vector3] = [o]
		for k in 8:
			points.append(o + (frame.x * cos(k * TAU / 8) + frame.z * sin(k * TAU / 8)) * r)
		if points.all(func(q: Vector3) -> bool: return among.all(func(k: int) -> bool: return gap(q, k) > 0.0)):
			return t
		t += 0.005
	return t


func place_faces(i: int) -> void:
	var f: Dictionary = faces[i]
	(f.limb as Node3D).transform = Transform3D(parts[i].transform.basis, body.pos[body.parts[i].a])
	if f.anchor < 0:
		return
	var stump: Node3D = f.stump
	stump.transform = parts[f.anchor].transform * f.local
	stump.position = body.pos[orig_a[i]]
