class_name WeaveEnemy
extends Node3D
# One enemy as drawn, its origin at the world's enemy position, its -Z toward the player. Every body part lies inside
# the world's hit ball for the kind (WeaveSim.HIT_R, test_look); the slab it rides stands below it.
#   sentry: an obsidian hex-column body with an ember visor and a gun arm; it rides a floating basalt slab.
#   brute:  bigger, armoured; the first hit blows the plates off (`crack`), the bare body glows until the second.
#   wisp:   a pale lilac crystal that never fires, spinning in a ring.
# Before each bullet the visor charges up over a beat and flashes as it fires; flying in, a faint trail follows it.

const SLAB_DROP := {"sentry": 0.62, "brute": 0.8}
const BOB_M := 0.05

var kind: String
var model := Node3D.new()
var plates: Array[MeshInstance3D] = []
var spin: Node3D
var arm := Node3D.new()
var eye: ShaderMaterial
var body_mat: ShaderMaterial
var charge := 0.0
var cracked := false
var age := 0.0


func _init(p_kind: String) -> void:
	kind = p_kind
	add_child(model)
	eye = WeaveLook.live(WeaveLook.EMBER, WeaveLook.EMBER, 1.5)
	match kind:
		"sentry": build_sentry(1.0)
		"brute": build_sentry(1.35)
		_: build_wisp()


func build_sentry(s: float) -> void:
	# Dark bodies on a dark gorge: an ember rim draws their outline.
	body_mat = WeaveLook.live(WeaveLook.OBSIDIAN, WeaveLook.EMBER, 0.0, WeaveLook.EMBER * 2.2)
	var trim := WeaveLook.mat(WeaveLook.SLATE, Color.BLACK, 0.0, 0.5, WeaveLook.EMBER * 1.2)
	model.add_child(WeaveLook.part(WeaveLook.prism(6, 0.2 * s, 0.25 * s, 0.42 * s), body_mat, Vector3(0, -0.05 * s, 0)))
	model.add_child(WeaveLook.part(WeaveLook.prism(6, 0.12 * s, 0.2 * s, 0.14 * s), body_mat, Vector3(0, -0.32 * s, 0)))
	model.add_child(WeaveLook.box(Vector3(0.26, 0.2, 0.24) * s, body_mat, Vector3(0, 0.25 * s, 0)))
	model.add_child(WeaveLook.box(Vector3(0.22, 0.045, 0.02) * s, eye, Vector3(0, 0.26 * s, -0.125 * s)))
	model.add_child(WeaveLook.box(Vector3(0.05, 0.05, 0.02) * s, eye, Vector3(0, -0.02 * s, -0.235 * s)))
	for side in [-1, 1]:
		model.add_child(WeaveLook.box(Vector3(0.12, 0.1, 0.18) * s, trim, Vector3(side * 0.24 * s, 0.12 * s, 0)))
	arm.position = Vector3(0.22 * s, 0.05 * s, 0)
	model.add_child(arm)
	arm.add_child(WeaveLook.box(Vector3(0.07, 0.07, 0.26) * s, trim, Vector3(0, 0, -0.1 * s)))
	arm.add_child(WeaveLook.box(Vector3(0.04, 0.04, 0.02) * s, eye, Vector3(0, 0, -0.235 * s)))
	if kind == "brute":
		for p in [[Vector3(0.36, 0.3, 0.2), Vector3(0, 0.0, -0.17)], [Vector3(0.16, 0.08, 0.22), Vector3(-0.24, 0.2, 0)],
				[Vector3(0.16, 0.08, 0.22), Vector3(0.24, 0.2, 0)], [Vector3(0.3, 0.06, 0.28), Vector3(0, 0.37, 0)]]:
			var plate := WeaveLook.box(p[0] * s, trim, p[1] * s)
			model.add_child(plate)
			plates.append(plate)
	var slab := WeaveLook.part(WeaveLook.prism(6, 0.42 * s, 0.5 * s, 0.14), WeaveLook.mat(WeaveLook.BASALT_TOP, WeaveLook.TEAL, 0.15))
	slab.position = Vector3(0, -SLAB_DROP[kind], 0)
	add_child(slab)
	slab.add_child(WeaveLook.part(WeaveLook.prism(6, 0.36 * s, 0.36 * s, 0.02), WeaveLook.unshaded(WeaveLook.TEAL, true, 1.5), Vector3(0, -0.08, 0)))


func build_wisp() -> void:
	var lilac := WeaveLook.live(WeaveLook.LILAC, WeaveLook.LILAC, 1.2)
	body_mat = lilac
	spin = Node3D.new()
	model.add_child(spin)
	spin.add_child(WeaveLook.part(WeaveLook.gem(0.2, 4, 2), lilac, Vector3.ZERO, Basis.from_scale(Vector3(1, 1.4, 1))))
	spin.add_child(WeaveLook.part(WeaveLook.gem(0.08, 4, 2), WeaveLook.unshaded(WeaveLook.CREAM, false, 2.0)))
	var torus := TorusMesh.new()
	torus.inner_radius = 0.26
	torus.outer_radius = 0.28
	torus.rings = 24
	torus.ring_segments = 3
	model.add_child(WeaveLook.part(torus, WeaveLook.unshaded(WeaveLook.LILAC, true, 1.5), Vector3.ZERO, Basis(Vector3.RIGHT, PI / 2.0)))


# pos: where the world has it; head: whom it faces; aim: where its gun points (null: the head); u: 0 when it appears,
# 1 once it has landed; charge: 0..1 over the beat before a shot.
func show_at(pos: Vector3, head: Vector3, aim: Variant, u: float, charge_level: float, delta: float) -> void:
	age += delta
	position = pos + Vector3(0, BOB_M * sin(age * 2.2 + float(get_instance_id() % 7)), 0)
	var flat := Vector3(head.x - pos.x, 0, head.z - pos.z)
	if flat.length() > 0.01:
		basis = Basis.looking_at(flat.normalized())
	var target: Vector3 = aim if aim != null else head
	if arm.is_inside_tree() and (target - arm.global_position).length() > 0.1:
		arm.global_basis = Basis.looking_at((target - arm.global_position).normalized())
	if spin:
		spin.rotation.y = age * 2.0
	model.scale = Vector3.ONE * lerpf(0.6, 1.0, smoothstep(0.0, 0.5, u))
	charge = charge_level
	eye.set_shader_parameter("energy", 1.5 + 6.0 * charge * charge)
	if cracked:
		body_mat.set_shader_parameter("energy", 0.6 + 0.4 * sin(age * 18.0))


func fired() -> void:
	charge = 0.0


# The brute's first hit: its plates fly off (the view throws them) and the bare body glows ember.
func crack() -> Array[MeshInstance3D]:
	cracked = true
	var off := plates.duplicate()
	plates.clear()
	return off
