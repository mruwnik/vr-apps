class_name IcefallWorld
extends Node3D

# What the sim's world looks like: a frozen waterfall in a rock gully above a snowy valley, frosted brittle patches,
# rest ledges, icicles, metre marks on the rock, the plateau with its signs at the top, the rope from your harness to
# the top anchor, the axes (in the fists, or stuck where they bit, shaking when you're pumped), crampons (under you,
# or kicked into the ice) and a pump band at each wrist. High-key colours and some glow keep it legible at the
# headset's low brightness.

const ICE_DEEP := Color(0.35, 0.62, 0.78)
const ICE_PALE := Color(0.86, 0.95, 1.0)
const BRITTLE := Color(0.93, 0.96, 1.0)
const CRAZE := Color(0.45, 0.6, 0.72)
const STEEP := Color(0.12, 0.35, 0.6)
const SNOW := Color(0.95, 0.97, 1.0)
const ROCK := Color(0.36, 0.33, 0.31)
const STEEL := Color(0.75, 0.78, 0.82)
const HAFT := Color(1.0, 0.45, 0.1)
const ROPE := Color(1.0, 0.25, 0.35)
const BOOT := Color(0.2, 0.22, 0.28)
const PINE := Color(0.12, 0.25, 0.18)
const GOOD := Color(0.3, 1.0, 0.5)
const PUMPED := Color(1.0, 0.15, 0.1)
const ROCK_W := 6.0
const PLATEAU_M := 12.0
# Ledges reach just under the toes of someone at the room centre, so climbing past one doesn't go through it.
const LEDGE_M := 0.5
const ICICLES := 90
const TREES := 140
const TREMOR_FROM := 0.6
const TREMOR_M := 0.012
const BAND_R := 0.055
# The rope runs from the harness to the ice beside you, then straight up the ice to the top, out of your line of sight.
const ROPE_SIDE_M := 0.5

var built: Node3D
var axes := {}
var bands := {}
var boots: Array[Node3D] = []
var rope := MeshInstance3D.new()
var rope_up := MeshInstance3D.new()
var signs := Node3D.new()
var rng := RandomNumberGenerator.new()


func _ready() -> void:
	for side in ["left", "right"]:
		axes[side] = axe_model()
		add_child(axes[side])
		bands[side] = band()
		add_child(bands[side])
	for i in 2:
		boots.append(boot())
		add_child(boots[i])
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.008
	cyl.bottom_radius = 0.008
	cyl.height = 1.0
	cyl.radial_segments = 6
	cyl.material = glow(ROPE, 0.5)
	for r: MeshInstance3D in [rope, rope_up]:
		r.mesh = cyl
		r.top_level = true
		add_child(r)
	signs.top_level = true
	add_child(signs)
	for what: String in IcefallSim.SIGNS:
		var board := box(Vector3(IcefallSim.SIGN_HALF.x * 2.0, IcefallSim.SIGN_HALF.y * 2.0, 0.06), Vector3.ZERO,
				glow(Color(0.1, 0.45, 0.2) if what == "next" else Color(0.15, 0.25, 0.55), 0.8))
		board.set_meta("what", what)
		board.add_child(text(what.to_upper(), Vector3(0, 0, 0.035), 96, Color.WHITE))
		signs.add_child(board)


static func flat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	if c.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m


static func glow(c: Color, amount: float) -> StandardMaterial3D:
	var m := flat(c)
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = amount
	return m


static func noise_texture(noise: FastNoiseLite, colors: Array, normal := false) -> NoiseTexture2D:
	var t := NoiseTexture2D.new()
	t.noise = noise
	t.seamless = true
	t.width = 512
	t.height = 512
	if normal:
		t.as_normal_map = true
		t.bump_strength = 8.0
		return t
	var g := Gradient.new()
	g.colors = PackedColorArray(colors)
	t.color_ramp = g
	return t


static func ice() -> StandardMaterial3D:
	var n := FastNoiseLite.new()
	n.frequency = 0.012
	n.fractal_octaves = 5
	var streaks := FastNoiseLite.new()
	streaks.frequency = 0.03
	var m := StandardMaterial3D.new()
	m.albedo_texture = noise_texture(n, [ICE_DEEP, ICE_PALE])
	m.normal_enabled = true
	m.normal_texture = noise_texture(streaks, [], true)
	m.roughness = 0.12
	m.clearcoat_enabled = true
	m.rim_enabled = true
	m.rim = 0.4
	m.emission_enabled = true
	m.emission = Color(0.25, 0.45, 0.6)
	m.emission_energy_multiplier = 0.5
	m.uv1_triplanar = true
	m.uv1_scale = Vector3(0.35, 0.12, 0.35)
	return m


# Matte, crazed with fine cracks: plates of frost rather than a painted white patch.
static func frost() -> StandardMaterial3D:
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_CELLULAR
	n.frequency = 0.02
	n.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB
	var m := glow(BRITTLE, 0.08)
	m.albedo_texture = noise_texture(n, [CRAZE, CRAZE, BRITTLE, BRITTLE, BRITTLE])
	m.normal_enabled = true
	m.normal_texture = noise_texture(n, [], true)
	m.roughness = 0.85
	m.uv1_scale = Vector3(0.6, 0.6, 0.6)
	m.uv1_triplanar = true
	return m


# Darker, glassier ice that leans out: no rest for the arms on it.
static func steep() -> StandardMaterial3D:
	var m := ice()
	m.albedo_color = STEEP
	m.emission = STEEP
	m.roughness = 0.05
	return m


static func rock() -> StandardMaterial3D:
	var n := FastNoiseLite.new()
	n.frequency = 0.03
	n.fractal_octaves = 6
	var m := StandardMaterial3D.new()
	m.albedo_texture = noise_texture(n, [ROCK * 0.6, ROCK, ROCK * 1.4])
	m.normal_enabled = true
	m.normal_texture = noise_texture(n, [], true)
	m.roughness = 0.9
	m.uv1_triplanar = true
	m.uv1_scale = Vector3(0.4, 0.4, 0.4)
	return m


static func box(size: Vector3, at: Vector3, mat: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = at
	return mi


static func text(words: String, at: Vector3, size: int, color: Color) -> Label3D:
	var l := Label3D.new()
	l.text = words
	l.font_size = size
	l.pixel_size = 0.002
	l.outline_size = size / 4
	l.modulate = color
	l.position = at
	return l


func build(route: Dictionary) -> void:
	if built:
		built.queue_free()
	built = Node3D.new()
	add_child(built)
	rng.seed = hash(route.name)
	var h: float = route.height
	var w := IcefallSim.WALL_HALF_W * 2.0 + 1.0
	var face := IcefallSim.WALL_Z
	built.add_child(box(Vector3(400, 0.2, 400), Vector3(0, -0.1, 0), glow(SNOW, 0.15)))
	built.add_child(box(Vector3(w, h, 2.0), Vector3(0, h / 2.0, face - 1.0), ice()))
	gully(h, w, face)
	built.add_child(box(Vector3(w + 2.0 * ROCK_W, 0.4, PLATEAU_M), Vector3(0, h - 0.2, face - PLATEAU_M / 2.0), glow(SNOW, 0.15)))
	for r: Rect2 in route.brittle:
		var c := r.get_center()
		built.add_child(box(Vector3(r.size.x, r.size.y, 0.03), Vector3(c.x, c.y, face + 0.015), frost()))
	for r: Rect2 in route.get("steep", []):
		var c := r.get_center()
		built.add_child(box(Vector3(r.size.x, r.size.y, 0.02), Vector3(c.x, c.y, face + 0.01), steep()))
		built.add_child(text("STEEP", Vector3(-w / 2.0 + 0.05, r.position.y + 0.5, face + 0.4), 96, Color(0.6, 0.85, 1.0)))
	for y: float in route.ledges:
		built.add_child(box(Vector3(w, 0.15, LEDGE_M), Vector3(0, y - 0.075, face + LEDGE_M / 2.0), glow(SNOW, 0.15)))
		icicles(Vector3(-w / 2.0, y - 0.15, face + LEDGE_M - 0.1), Vector3(w / 2.0, y - 0.15, face + LEDGE_M - 0.1), 20, 0.35)
	icicles(Vector3(-w / 2.0, h, face + 0.05), Vector3(w / 2.0, h, face + 0.05), ICICLES, 1.2)
	for m in range(1, int(h) + 1):
		built.add_child(text("%d m" % m, Vector3(-w / 2.0 + 0.05, m, face + 0.4), 64, Color(1, 1, 0.85)))
	valley()


# Rock walls either side of the ice, broken into tilted blocks.
func gully(h: float, w: float, face: float) -> void:
	var stone := rock()
	for s in [-1.0, 1.0]:
		var y := 0.0
		while y < h + 3.0:
			var size := Vector3(ROCK_W * rng.randf_range(0.8, 1.2), rng.randf_range(2.0, 4.0), rng.randf_range(3.0, 5.0))
			var block := box(size, Vector3(s * (w + size.x) / 2.0 - s * rng.randf_range(0.0, 0.4), y + size.y / 2.0,
					face - 1.2 + rng.randf_range(-0.3, 0.6)), stone)
			block.rotation = Vector3(rng.randf_range(-0.1, 0.1), rng.randf_range(-0.15, 0.15), rng.randf_range(-0.12, 0.12))
			built.add_child(block)
			y += size.y * 0.8


func icicles(from: Vector3, to: Vector3, count: int, longest: float) -> void:
	var cone := CylinderMesh.new()
	cone.top_radius = 0.05
	cone.bottom_radius = 0.002
	cone.height = 1.0
	cone.radial_segments = 6
	cone.material = ice()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = cone
	mm.instance_count = count
	for i in count:
		var length := longest * rng.randf_range(0.2, 1.0)
		var at := from.lerp(to, rng.randf()) + Vector3(0, -length / 2.0, rng.randf_range(0.0, 0.15))
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(1.0, length, 1.0)), at))
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	built.add_child(mi)


# Pines on the valley floor and far peaks: scale below you and depth around.
func valley() -> void:
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 1.0
	cone.height = 1.0
	cone.material = flat(PINE)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = cone
	mm.instance_count = TREES
	for i in TREES:
		var a := rng.randf_range(-PI / 2.0, PI / 2.0)
		var r := rng.randf_range(8.0, 70.0)
		var tall := rng.randf_range(3.0, 9.0)
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(tall * 0.3, tall, tall * 0.3)),
				Vector3(sin(a) * r, tall / 2.0, cos(a) * r + 3.0)))
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	built.add_child(mi)
	for i in 7:
		var peak := CylinderMesh.new()
		peak.top_radius = 0.0
		peak.bottom_radius = rng.randf_range(60.0, 110.0)
		peak.height = rng.randf_range(50.0, 110.0)
		peak.radial_segments = 7
		peak.material = flat(Color(0.82, 0.87, 0.95))
		var far := MeshInstance3D.new()
		far.mesh = peak
		var a := lerpf(-2.4, 2.4, i / 6.0)
		far.position = Vector3(sin(a) * 260.0, peak.height / 2.0 - 5.0, cos(a) * 260.0)
		built.add_child(far)


# An ice axe in the axe frame (IcefallSim): shaft up -Z from the fist, the pick toward -X ending at TIP_LOCAL.
static func axe_model() -> Node3D:
	var axe := Node3D.new()
	axe.top_level = true
	var s := IcefallSim.SHAFT_M
	var p := IcefallSim.PICK_M
	axe.add_child(box(Vector3(0.028, 0.034, s), Vector3(0, 0, -s / 2.0), glow(HAFT, 0.3)))
	axe.add_child(box(Vector3(0.04, 0.045, 0.09), Vector3(0, 0, -0.045), flat(BOOT)))
	var pick := box(Vector3(p, 0.008, 0.028), Vector3(-p / 2.0, 0, -s + 0.01), glow(STEEL, 0.3))
	pick.rotation.y = 0.18
	axe.add_child(pick)
	axe.add_child(box(Vector3(0.07, 0.03, 0.02), Vector3(0.04, 0, -s), glow(STEEL, 0.3)))
	axe.add_child(box(Vector3(0.012, 0.012, 0.03), Vector3(-p, 0, -s + 0.04), glow(STEEL, 0.5)))
	return axe


static func band() -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = BAND_R - 0.018
	torus.outer_radius = BAND_R
	mi.mesh = torus
	mi.material_override = glow(GOOD, 1.0)
	mi.top_level = true
	return mi


static func boot() -> Node3D:
	var b := Node3D.new()
	b.top_level = true
	b.add_child(box(Vector3(0.11, 0.1, 0.28), Vector3(0, 0.05, 0), flat(BOOT)))
	for i in 4:
		b.add_child(box(Vector3(0.01, 0.05, 0.01), Vector3(-0.04 + i * 0.027, -0.02, -0.08 + (i % 2) * 0.1), glow(STEEL, 0.4)))
	b.add_child(box(Vector3(0.09, 0.012, 0.06), Vector3(0, 0.01, -0.16), glow(STEEL, 0.4)))
	return b


# hands: side -> the hand node's world transform; head: the camera's world position.
func update(sim: IcefallSim, hands: Dictionary, head: Vector3) -> void:
	var shake := maxf(sim.pump - TREMOR_FROM, 0.0) / (1.0 - TREMOR_FROM) * TREMOR_M
	var warm := GOOD.lerp(Color(1.0, 0.85, 0.2), clampf(sim.pump * 2.0, 0.0, 1.0))
	var pump_color := warm.lerp(PUMPED, clampf(sim.pump * 2.0 - 1.0, 0.0, 1.0))
	for side in ["left", "right"]:
		var a: Dictionary = sim.axes[side]
		var axe: Node3D = axes[side]
		var hand: Transform3D = hands[side]
		var jitter := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), 0.0) * shake
		if a.stuck:
			axe.global_transform = Transform3D(a.basis, a.at - a.basis * IcefallSim.TIP_LOCAL + jitter)
		else:
			axe.global_transform = Transform3D((hand.basis * IcefallSim.GRIP).orthonormalized(), hand.origin + jitter)
		var frame := (hand.basis * IcefallSim.GRIP).orthonormalized()
		var b: MeshInstance3D = bands[side]
		b.global_transform = Transform3D(frame * Basis(Vector3.RIGHT, PI / 2.0), hand.origin + frame * Vector3(0, 0, 0.1))
		var mat := b.material_override as StandardMaterial3D
		mat.albedo_color = pump_color
		mat.emission = pump_color
	for i in 2:
		var x := (i * 2 - 1) * 0.12
		if sim.feet:
			boots[i].global_transform = Transform3D(Basis(Vector3.RIGHT, -0.5), sim.feet_spot() + Vector3(x, -0.12, 0.17))
		else:
			boots[i].global_transform = Transform3D(Basis.IDENTITY, Vector3(head.x + x, sim.lift.y, head.z - 0.12))
	var harness := head - Vector3(0, 0.75, 0)
	var clip := Vector3(harness.x + ROPE_SIDE_M, harness.y, IcefallSim.WALL_Z + 0.03)
	var anchor := Vector3(clip.x, sim.route.height + 0.1, IcefallSim.WALL_Z + 0.03)
	var climbing := sim.state != "top"
	stretch(rope, harness, clip, climbing)
	stretch(rope_up, clip, anchor, climbing)
	signs.visible = sim.state == "top" and not sim.quieted
	for board: Node3D in signs.get_children():
		board.global_position = sim.sign_at(board.get_meta("what"))


func stretch(piece: MeshInstance3D, from: Vector3, to: Vector3, show: bool) -> void:
	var span := to - from
	piece.visible = show and span.length() > 0.05
	if piece.visible:
		piece.global_transform = Transform3D(Basis(Quaternion(Vector3.UP, span.normalized())) * Basis.from_scale(Vector3(1, span.length(), 1)),
				from + span / 2.0)
