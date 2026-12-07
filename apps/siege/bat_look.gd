class_name SiegeBatLook
# The bat as drawn: an iron-banded club that is exactly the world's capsule (wand ring out along -Z to `length`,
# `radius` thick, round ends) from the ring's rounded end to the tip, so what you see is what hits. Behind that the
# club narrows to a leather grip over the wand's handle, inside your fist.

const GRIP_BACK_M := 0.17
const GRIP_R := 0.024
const SIDES := 16
const BAND_PROUD_M := 0.0015


static func build(radius: float, length: float) -> Node3D:
	var root := Node3D.new()
	var club := Node3D.new()
	club.basis = Basis(Vector3.RIGHT, -PI / 2.0)
	club.position.z = GRIP_BACK_M
	root.add_child(club)
	# Lathe y runs from the knob (y = 0) through the ring (y = GRIP_BACK_M) to the tip.
	var reach := length + GRIP_BACK_M
	var handle_r := minf(GRIP_R, radius)
	var knob := minf(handle_r + 0.012, radius)
	var profile := PackedVector2Array([Vector2(0.002, 0.0), Vector2(knob, 0.005), Vector2(knob, 0.025), Vector2(handle_r, 0.035)])
	# The capsule's rear cap, from where it grows wider than the handle round to the ring.
	var from := asin(handle_r / radius)
	var steps := 6 if handle_r < radius else 0
	for i in steps + 1:
		var a := lerpf(from, PI / 2.0, i / maxf(steps, 1.0))
		profile.append(Vector2(radius * sin(a), GRIP_BACK_M - radius * cos(a)))
	for i in 7:
		var a := PI / 2.0 * i / 6.0
		profile.append(Vector2(radius * cos(a), reach + radius * sin(a)))
	var wood := MeshInstance3D.new()
	wood.mesh = SiegeLook.lathe(profile, SIDES)
	wood.material_override = SiegeLook.timber()
	club.add_child(wood)
	var grip := MeshInstance3D.new()
	grip.mesh = SiegeLook.lathe(PackedVector2Array([Vector2(handle_r + 0.003, 0.03), Vector2(handle_r + 0.003, GRIP_BACK_M - radius * cos(from) - 0.005)]), SIDES)
	grip.material_override = SiegeLook.leather()
	club.add_child(grip)
	for f in [0.62, 0.88]:
		var y := lerpf(GRIP_BACK_M, reach, f)
		var band := MeshInstance3D.new()
		band.mesh = SiegeLook.lathe(PackedVector2Array([Vector2(radius + BAND_PROUD_M, y - 0.012), Vector2(radius + BAND_PROUD_M, y + 0.012)]), SIDES)
		band.material_override = SiegeLook.iron()
		club.add_child(band)
	return root
