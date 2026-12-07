class_name BeatshotEnemy
extends Node3D
# One target as drawn: indigo armour around magenta, wearing the colour of the hand meant to shoot it (band and
# approach ring). Its origin is the world's target position and -Z faces the player. `core` parts lie inside the
# world's hit shape for the kind (test_look); arms, rotors, legs and pads stand outside it and don't count.
#   drone:  faceted ball with a lens eye and four rotors, bobbing.
#   gunner: block robot on legs (the hit capsule runs from its knees to its crown), chin cannon toward you; its shins
#           reach down to the sand however high it stands (within reason).
#   heavy:  armoured orb; the first hit blows the plates off (`crack`), the bare core throbs until the second.
# The telegraph: a magenta beam from the sand up through where it will land, fading as it arrives, and a ring in the
# hand's colour that closes onto it on its beat.

const BEAM_H := 40.0
const RING_FROM := 3.5
const BOB_M := 0.06

var kind: String
var hand_colour: Color
var core: Array[MeshInstance3D] = []
var plates: Array[MeshInstance3D] = []
var spin: Array[Node3D] = []
var legs: Array = []
var model := Node3D.new()
var ring := MeshInstance3D.new()
var beam := MeshInstance3D.new()
var beam_mat := BeatshotLook.unshaded(Color(BeatshotLook.MAGENTA, 0.0), true)
var ring_mat: StandardMaterial3D
var eye_mat := BeatshotLook.live(BeatshotLook.MAGENTA, BeatshotLook.MAGENTA, 1.5)
var cracked := false
var age := 0.0


func _init(p_kind: String, p_hand: Color) -> void:
	kind = p_kind
	hand_colour = p_hand
	add_child(model)
	match kind:
		"drone": build_drone()
		"gunner": build_gunner()
		_: build_heavy()
	for n: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if n in core else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring_mat = BeatshotLook.unshaded(Color(hand_colour, 0.0), true)
	var torus := TorusMesh.new()
	torus.inner_radius = 0.9
	torus.outer_radius = 1.0
	torus.rings = 24
	torus.ring_segments = 3
	ring.mesh = torus
	ring.material_override = ring_mat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ring)
	beam.mesh = BeatshotLook.prism(6, 0.22, 0.05, BEAM_H)
	beam.material_override = beam_mat
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beam.top_level = true
	add_child(beam)


func add(parent: Node3D, n: MeshInstance3D, is_core := false) -> MeshInstance3D:
	parent.add_child(n)
	if is_core:
		core.append(n)
	return n


func indigo() -> ShaderMaterial:
	return BeatshotLook.mat(BeatshotLook.INDIGO, Color.BLACK, 0.0, 1.6, BeatshotLook.MAGENTA.lerp(BeatshotLook.CREAM, 0.45))


func band() -> ShaderMaterial:
	return BeatshotLook.mat(hand_colour, hand_colour, 1.6)


func build_drone() -> void:
	var r: float = BeatshotSim.HIT_R.drone
	add(model, BeatshotLook.part(BeatshotLook.gem(r * 0.86, 6, 3), indigo(), Vector3.ZERO, Basis.from_scale(Vector3(1.0, 0.8, 1.0))), true)
	add(model, BeatshotLook.part(BeatshotLook.prism(6, r * 0.4, r * 0.32, 0.06), eye_mat, Vector3(0, 0.0, -r * 0.78), Basis(Vector3.RIGHT, PI / 2.0)), true)
	var ring_band := TorusMesh.new()
	ring_band.inner_radius = r * 0.8
	ring_band.outer_radius = r * 0.92
	ring_band.rings = 12
	ring_band.ring_segments = 4
	add(model, BeatshotLook.part(ring_band, band(), Vector3(0, -0.02, 0), Basis.from_scale(Vector3(1, 0.5, 1))), true)
	for i in 4:
		var a := PI / 4.0 + i * PI / 2.0
		var out := Vector3(cos(a), 0, sin(a))
		add(model, BeatshotLook.box(Vector3(0.05, 0.04, 0.22), indigo(), out * (r * 0.9 + 0.05) + Vector3(0, 0.05, 0), Basis(Vector3.UP, -a + PI / 2.0)))
		var rotor := Node3D.new()
		rotor.position = out * (r + 0.13) + Vector3(0, 0.1, 0)
		model.add_child(rotor)
		add(rotor, BeatshotLook.box(Vector3(0.24, 0.012, 0.04), BeatshotLook.mat(BeatshotLook.CREAM)))
		spin.append(rotor)


func build_gunner() -> void:
	var r: float = BeatshotSim.HIT_R.gunner
	var up := BeatshotSim.GUNNER_UP_M
	var down := BeatshotSim.GUNNER_DOWN_M
	# Head, crown at the capsule's top end.
	add(model, BeatshotLook.box(Vector3(0.3, 0.26, 0.28), indigo(), Vector3(0, up - 0.13, 0)), true)
	add(model, BeatshotLook.box(Vector3(0.24, 0.07, 0.03), eye_mat, Vector3(0, up - 0.12, -0.14)), true)
	# Chest wedge and belly, down to the knees at the capsule's bottom end.
	add(model, BeatshotLook.part(BeatshotLook.prism(4, 0.28, 0.4, 0.46), indigo(), Vector3(0, 0.05, 0), Basis.from_scale(Vector3(1.0, 1.0, 0.5)) * Basis(Vector3.UP, PI / 4.0)), true)
	add(model, BeatshotLook.box(Vector3(0.36, 0.08, 0.2), band(), Vector3(0, -0.2, 0)), true)
	add(model, BeatshotLook.box(Vector3(0.34, 0.24, 0.22), indigo(), Vector3(0, -0.38, 0)), true)
	for side in [-1, 1]:
		add(model, BeatshotLook.box(Vector3(0.15, down - 0.4, 0.17), indigo(), Vector3(side * 0.1, -0.5 - (down - 0.4) / 2.0, 0)), true)
		# Shins and feet, below the hit capsule, down to the floor when the target stands at eye height.
		var shin := Node3D.new()
		shin.position = Vector3(side * 0.12, -down, 0)
		model.add_child(shin)
		add(shin, BeatshotLook.box(Vector3(0.2, 1.0, 0.22), indigo(), Vector3(0, -0.5, 0)))
		var foot := add(model, BeatshotLook.box(Vector3(0.22, 0.12, 0.34), BeatshotLook.mat(BeatshotLook.STEEL), Vector3(side * 0.12, 0, -0.05)))
		legs.append([shin, foot])
		add(model, BeatshotLook.box(Vector3(0.16, 0.14, 0.24), band(), Vector3(side * 0.33, 0.22, 0), Basis(Vector3.BACK, side * 0.25)))
	# Chin cannon, where the world fires its bolts from.
	var gun_y := BeatshotWorld.FIRE_UP_M
	add(model, BeatshotLook.box(Vector3(0.12, 0.1, 0.22), BeatshotLook.mat(BeatshotLook.STEEL), Vector3(0, gun_y, -0.2)))
	add(model, BeatshotLook.part(BeatshotLook.prism(6, 0.04, 0.04, 0.02), eye_mat, Vector3(0, gun_y, -0.315), Basis(Vector3.RIGHT, PI / 2.0)))
	for side in [-1, 1]:
		add(model, BeatshotLook.box(Vector3(0.09, 0.34, 0.1), indigo(), Vector3(side * 0.31, -0.02, 0), Basis(Vector3.BACK, side * 0.12)))


func build_heavy() -> void:
	var r: float = BeatshotSim.HIT_R.heavy
	add(model, BeatshotLook.part(BeatshotLook.gem(r * 0.6, 8, 4), eye_mat), true)
	# Eight plates, one per octant, each a slab tangent to the ball facing out along its diagonal.
	for i in 8:
		var dir := Vector3(1 if i & 1 else -1, 1 if i & 2 else -1, 1 if i & 4 else -1).normalized()
		var b := Basis.looking_at(dir, Vector3.UP if absf(dir.y) < 0.99 else Vector3.BACK)
		var plate := add(model, BeatshotLook.box(Vector3(r * 0.85, r * 0.85, r * 0.2), indigo(), dir * r * 0.66, b), true)
		plates.append(plate)
	add(model, BeatshotLook.box(Vector3(r * 1.1, r * 0.2, r * 0.2), eye_mat, Vector3(0, 0.0, -r * 0.78)))
	var belt := TorusMesh.new()
	belt.inner_radius = r * 0.78
	belt.outer_radius = r * 0.9
	belt.rings = 8
	belt.ring_segments = 4
	add(model, BeatshotLook.part(belt, band(), Vector3(0, -r * 0.35, 0), Basis.from_scale(Vector3(1, 0.6, 1))), true)
	for side in [-1, 1]:
		add(model, BeatshotLook.part(BeatshotLook.prism(4, 0.12, 0.0, 0.3), BeatshotLook.mat(BeatshotLook.CREAM), Vector3(side * r * 0.55, r * 0.85, 0), Basis(Vector3.BACK, -side * 0.5)))


# The first of two hits: the plates come away (the view throws copies of them) and the core is bare.
func crack() -> Array[MeshInstance3D]:
	cracked = true
	for p in plates:
		p.visible = false
	return plates


# `u` runs 0 -> 1 from appearing to landing; `pulse` is the beat (1 on it, decaying); `land` is where it lands.
func show_at(pos: Vector3, player: Vector3, land: Vector3, u: float, pulse: float, delta: float) -> void:
	age += delta
	position = pos
	var flat := Vector3(player.x - pos.x, 0, player.z - pos.z)
	if flat.length() > 0.01:
		basis = Basis.looking_at(flat.normalized(), Vector3.UP)
	model.position.y = BOB_M * sin(age * 3.0) if kind != "gunner" else 0.0
	for leg: Array in legs:
		var reach := clampf(pos.y - BeatshotSim.GUNNER_DOWN_M - 0.06, 0.25, 1.1)
		leg[0].scale.y = reach
		leg[1].position.y = -BeatshotSim.GUNNER_DOWN_M - reach
	for s in spin:
		s.rotation.y = age * 40.0
	var throb := 1.0 + (0.25 if cracked else 0.08) * pulse
	model.scale = Vector3.ONE * throb if kind != "gunner" else Vector3.ONE
	eye_mat.set_shader_parameter("energy", 1.2 + 2.5 * pulse + (2.0 if cracked else 0.0))
	var landed := u >= 1.0
	var size: float = BeatshotSim.HIT_R[kind] * (2.6 if kind == "gunner" else 1.6)
	ring.scale = Vector3.ONE * size * (1.0 if landed else lerpf(RING_FROM, 1.0, u))
	ring.transform = Transform3D(Basis(Vector3.RIGHT, PI / 2.0).scaled(ring.scale), model.position)
	ring_mat.albedo_color.a = (0.9 if landed else lerpf(0.25, 0.9, u)) * (0.7 + 0.3 * pulse)
	beam.global_position = Vector3(land.x, BEAM_H / 2.0, land.z)
	# A bright flash as it appears (motion in the corner of the eye), then a steady column that fades as it lands.
	beam_mat.albedo_color.a = (0.4 + 0.6 * (1.0 - smoothstep(0.0, 0.15, u))) * (1.0 - smoothstep(0.6, 1.0, u))
	beam.visible = beam_mat.albedo_color.a > 0.005
