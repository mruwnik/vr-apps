class_name WoodcutFx
extends MultiMeshInstance3D
# Wood chips and bark flakes: one MultiMesh, flown by hand so they land on the ground or the block and lie there
# for a while, the pile growing as you chop. The oldest chip is reused when all are out.

const CAP := [96, 200, 360]
const SHARE := [0.5, 1.0, 1.4]
const PER_J := 0.12
const MOST := 30
const FULL_J := 170.0
const LIE_S := 45.0
const FADE_S := 1.5
const SAP := Color(0.86, 0.7, 0.47)
const BARK := Color(0.24, 0.16, 0.11)
const HIDDEN := Vector3(0.0, -5.0, -3.0)

var quality := 1
var chips: Array[Dictionary] = []
var next := 0
var floor_at: Callable = func(_p: Vector3) -> float: return 0.0


func _init() -> void:
	var m := MultiMesh.new()
	m.transform_format = MultiMesh.TRANSFORM_3D
	m.use_colors = true
	var box := BoxMesh.new()
	box.size = Vector3(1.0, 0.22, 0.55)
	m.mesh = box
	m.instance_count = CAP[CAP.size() - 1]
	m.visible_instance_count = 0
	multimesh = m
	material_override = WoodcutLook.chip()
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func cap() -> int:
	return CAP[quality]


# One chip under the ground for a second, so the instanced pipeline compiles at load.
func warm() -> void:
	multimesh.visible_instance_count = 1
	multimesh.set_instance_transform(0, Transform3D(Basis.from_scale(Vector3.ONE * 0.03), HIDDEN))
	multimesh.set_instance_color(0, SAP)
	await get_tree().create_timer(1.0).timeout
	if chips.is_empty():
		multimesh.visible_instance_count = 0


# Chips leave the cut along `out` and spread in the blade's plane; stronger hits throw more, further. `bark` is the
# share of bark flakes: a fresh kerf throws mostly bark.
func burst(pos: Vector3, out: Vector3, plane: Vector3, energy: float, bark: float) -> void:
	var n := clampi(roundi(energy * PER_J * SHARE[quality]), 2, MOST)
	var s := clampf(sqrt(energy / FULL_J), 0.35, 1.4)
	var along := plane.cross(out).normalized() if plane.length() > 0.5 else Vector3.UP.cross(out).normalized()
	for i in n:
		var flake := randf() < bark
		var vel := out * randf_range(1.2, 3.2) + along * randf_range(-1.6, 1.6) + Vector3.UP * randf_range(0.2, 2.0)
		var size := randf_range(0.025, 0.055) * (1.5 if flake else 1.0) * (0.7 + 0.3 * s)
		var tint := BARK if flake else SAP.darkened(randf() * 0.18)
		add({"pos": pos + out * 0.01, "vel": vel * s * 1.4, "spin": Vector3(randf() - 0.5, randf() - 0.5, randf() - 0.5).normalized(),
				"rate": randf_range(10.0, 30.0), "basis": Basis.from_euler(Vector3(randf(), randf(), randf()) * TAU),
				"size": size, "color": tint, "flying": true, "age": 0.0})


func add(c: Dictionary) -> void:
	if chips.size() < cap():
		c.slot = chips.size()
		chips.append(c)
	else:
		c.slot = chips[next].slot
		chips[next] = c
		next = (next + 1) % cap()
	multimesh.visible_instance_count = chips.size()
	multimesh.set_instance_color(c.slot, c.color)


func _process(delta: float) -> void:
	for c in chips:
		c.age += delta
		if c.flying:
			c.vel.y -= 9.81 * delta
			c.pos += c.vel * delta
			c.basis = c.basis.rotated(c.spin, c.rate * delta)
			var ground: float = floor_at.call(c.pos)
			if c.pos.y <= ground:
				c.flying = false
				c.pos.y = ground + 0.002
				c.basis = Basis(Vector3.UP, randf() * TAU)
				c.age = 0.0
		elif c.age < LIE_S:
			continue
		var fade := clampf(1.0 - (c.age - LIE_S) / FADE_S, 0.0, 1.0) if not c.flying else 1.0
		multimesh.set_instance_transform(c.slot, Transform3D(c.basis * Basis.from_scale(Vector3.ONE * c.size * fade), c.pos))


func clear() -> void:
	chips.clear()
	next = 0
	multimesh.visible_instance_count = 0
