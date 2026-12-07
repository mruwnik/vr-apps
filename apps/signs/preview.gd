class_name SignsPreview
extends Node3D
# Where a ready spell will go, drawn from SignsWorld.aim(): the path from the wand to where it stops, a marker there
# (on what it hits, on the floor, or the range limit), its distance, the area it reaches (blast sphere, flame strip,
# frost cone, quake ring, shield disc) and a ring on everything it would catch. Every shape takes its size and place
# from the aim dictionary; nothing here knows a spell's numbers.

const PATH_W := 0.01
const DASH_M := 0.35
const DASH_SPEED := 2.0
const DEAD := Color(0.6, 0.6, 0.65)

var colour := Color.WHITE
var lines := ImmediateMesh.new()
var blast: MeshInstance3D
var cone: MeshInstance3D
var disc: MeshInstance3D
var orb: MeshInstance3D
var distance := Label3D.new()
var clock := 0.0
# What was drawn last, in world space, for tests: "path" (polyline from the wand), "end", "rings" ({centre, normal,
# radius}), "strip" (four floor corners), "cone" ({apex, axis, length, half_angle}), "sphere" ({centre, radius}),
# "disc" ({centre, normal, radius}).
var drawn := {}


func _init() -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = lines
	mi.material_override = SignsFx.glow_mat(Color.WHITE, false, null, 2.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	blast = shape(sphere, 0.3)
	var c := CylinderMesh.new()
	c.top_radius = 1.0
	c.bottom_radius = 0.0
	c.height = 1.0
	c.cap_top = false
	c.cap_bottom = false
	cone = shape(c, 0.15)
	var d := CylinderMesh.new()
	d.top_radius = 1.0
	d.bottom_radius = 1.0
	d.height = 0.01
	d.radial_segments = 48
	disc = shape(d, 0.5)
	(disc.material_override as ShaderMaterial).set_shader_parameter("disc_r", 1.0)
	orb = SignsFx.halo(Color.WHITE, 0.16)
	orb.material_override = SignsFx.glow_mat(Color.WHITE).duplicate()
	add_child(orb)
	distance.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	distance.font_size = 48
	distance.fixed_size = true
	distance.pixel_size = 0.0009
	distance.outline_size = 10
	distance.outline_modulate = Color(0, 0, 0, 0.7)
	distance.no_depth_test = true
	add_child(distance)
	visible = false


func shape(mesh: Mesh, strength: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = SignsFx.shield_mat(Color.WHITE, strength)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visible = false
	add_child(mi)
	return mi


# `aim` is SignsWorld.aim()'s result (empty hides the preview); `world` gives the caught enemies' places and sizes.
func show_aim(aim: Dictionary, world: SignsWorld, eye: Vector3, spell_colour: Color, delta: float) -> void:
	clock += delta
	lines.clear_surfaces()
	drawn = {}
	visible = not aim.is_empty()
	if not visible:
		return
	colour = spell_colour if aim.valid else DEAD
	var ready: bool = aim.get("state", "ready") == "ready"
	# While still drawing it is only a guess at the sign: faint, no orb. A ready spell's orb flickers as it runs out.
	if not ready:
		colour.a = 0.25
	orb.visible = ready
	var left: float = aim.get("left_s", INF)
	if left < 1.5 and fmod(left, 0.25) < 0.1:
		colour.a *= 0.4
	for n: MeshInstance3D in [blast, cone, disc]:
		n.visible = false
	var origin: Vector3 = aim.origin
	var end: Vector3 = aim.end
	orb.position = origin
	orb.scale = Vector3.ONE * (1.0 + 0.25 * sin(clock * 9.0))
	(orb.material_override as ShaderMaterial).set_shader_parameter("colour", colour)
	drawn.end = end
	drawn.rings = []
	match aim.shape:
		"ray", "projectile":
			path(origin, end, eye)
			if aim.hit != 0:
				var e: Dictionary = world.enemy(aim.hit)
				ring(e.pos if not e.is_empty() else end, eye - end, SignsWorld.KINDS[e.get("kind", "target")].radius * 1.3, eye, 1.0)
			elif aim.ground:
				ring(end, Vector3.UP, 0.25, eye, 1.0)
			else:
				ring(end, -aim.dir, 0.2, eye, 0.5)
			if aim.shape == "projectile" and aim.impact:
				place(blast, end, Basis.from_scale(Vector3.ONE * aim.radius))
				drawn.sphere = {"centre": end, "radius": aim.radius}
				ring(Vector3(end.x, 0.02, end.z), Vector3.UP, aim.radius, eye, 0.6)
			label(end + Vector3(0, aim.radius if aim.shape == "projectile" and aim.impact else 0.0, 0), "%d m" % roundi(origin.distance_to(end)) if aim.impact else "%d m max" % roundi(aim.range))
		"line":
			if aim.valid:
				strip(aim.a, aim.b, aim.radius, eye)
				path(origin, aim.a + Vector3(0, 0.02, 0), eye)
		"cone":
			var axis: Vector3 = aim.dir.normalized()
			var r: float = aim.range * tan(aim.half_angle)
			place(cone, origin + axis * aim.range / 2.0, SignsView.along(axis) * Basis.from_scale(Vector3(r, aim.range, r)))
			drawn.cone = {"apex": origin, "axis": axis, "length": aim.range, "half_angle": aim.half_angle}
			ring(origin + axis * aim.range, axis, r, eye, 0.8)
		"ring":
			ring(aim.origin + Vector3(0, 0.03, 0), Vector3.UP, aim.radius, eye, 1.0)
			label(aim.origin + Vector3(0, 0.3, -aim.radius), "nothing near" if not aim.valid else "")
		"disc":
			place(disc, end, SignsView.along(aim.dir) * Basis.from_scale(Vector3(aim.radius, 1.0, aim.radius)))
			drawn.disc = {"centre": end, "normal": aim.dir.normalized(), "radius": aim.radius}
	for id: int in aim.hits:
		if id == aim.hit:
			continue
		var e: Dictionary = world.enemy(id)
		if not e.is_empty():
			ring(e.pos, eye - e.pos, SignsWorld.KINDS[e.kind].radius * 1.2, eye, 0.8)
	if aim.shape not in ["ray", "projectile", "ring"]:
		label(end, "")


func place(n: MeshInstance3D, at: Vector3, basis: Basis) -> void:
	n.visible = true
	n.transform = Transform3D(basis, at)
	(n.material_override as ShaderMaterial).set_shader_parameter("colour", colour)


func label(at: Vector3, text: String) -> void:
	distance.visible = text != "" and orb.visible
	distance.text = text
	distance.modulate = colour.lerp(Color.WHITE, 0.5)
	distance.position = at + Vector3(0, 0.3, 0)


# The aim line: a faint full line and bright dashes flowing out along it.
func path(from: Vector3, to: Vector3, eye: Vector3) -> void:
	drawn.path = PackedVector3Array([from, to])
	SignsFx.ribbon(lines, drawn.path, eye, PATH_W * 2.5, Color(colour, colour.a * 0.2), PackedFloat32Array(), true)
	var length := from.distance_to(to)
	var dir := (to - from) / maxf(length, 1e-6)
	var s := fmod(clock * DASH_SPEED, DASH_M) - DASH_M
	while s < length:
		var a := maxf(s, 0.0)
		var b := minf(s + DASH_M * 0.5, length)
		if b > a:
			SignsFx.ribbon(lines, PackedVector3Array([from + dir * a, from + dir * b]), eye, PATH_W, Color(colour, colour.a * 0.9), PackedFloat32Array(), true)
		s += DASH_M


func ring(centre: Vector3, normal: Vector3, radius: float, eye: Vector3, alpha: float) -> void:
	drawn.rings.append({"centre": centre, "normal": normal.normalized(), "radius": radius})
	var n := normal.normalized()
	var u := n.cross(Vector3.UP if absf(n.y) < 0.9 else Vector3.RIGHT).normalized()
	var v := n.cross(u)
	var pts := PackedVector3Array()
	for i in 49:
		var a := TAU * i / 48.0
		pts.append(centre + (u * cos(a) + v * sin(a)) * radius)
	SignsFx.ribbon(lines, pts, eye, PATH_W * 1.2, Color(colour, colour.a * alpha), PackedFloat32Array(), true)


# The flame strip's outline on the floor, `half_width` either side of a-b.
func strip(a: Vector3, b: Vector3, half_width: float, eye: Vector3) -> void:
	var along := (b - a).normalized()
	var side := along.cross(Vector3.UP).normalized() * half_width
	var lift := Vector3(0, 0.03, 0)
	var corners := PackedVector3Array([a - side + lift, b - side + lift, b + side + lift, a + side + lift, a - side + lift])
	drawn.strip = corners.slice(0, 4)
	SignsFx.ribbon(lines, corners, eye, PATH_W * 1.5, Color(colour, colour.a), PackedFloat32Array(), true)
	var s := fmod(clock * DASH_SPEED, DASH_M * 3.0)
	while s < a.distance_to(b):
		SignsFx.ribbon(lines, PackedVector3Array([a + along * s - side * 0.7 + lift, a + along * s + side * 0.7 + lift]), eye, PATH_W, Color(colour, colour.a * 0.3), PackedFloat32Array(), true)
		s += DASH_M * 3.0
