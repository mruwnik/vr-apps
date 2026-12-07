class_name HowToCard
extends Node3D
# A short "how to hold and use it" card on a dark plate, for a first launch. The app adds SETTING to its schema,
# places the card, sets `visible` from settings.values.howto in apply_settings and clears the setting at the first
# success; the HUD's toggle brings it back.

const SETTING := {"key": "howto", "type": "bool", "default": true, "label": "how-to card", "group": "how to"}
const PIXEL := 0.0014
const MARGIN := 0.05

var label := Label3D.new()


func _init(text: String) -> void:
	label.text = text
	label.font_size = 40
	label.pixel_size = PIXEL
	label.outline_size = 8
	label.modulate = Color(1.0, 0.97, 0.88)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	label.position.z = 0.005
	add_child(label)
	var lines := text.split("\n")
	var widest: int = Array(lines).map(func(l: String) -> int: return l.length()).max()
	var plate := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(widest * 0.5 * label.font_size * PIXEL, lines.size() * 1.25 * label.font_size * PIXEL) + Vector2.ONE * 2.0 * MARGIN
	plate.mesh = quad
	label.position.x = MARGIN - quad.size.x / 2.0
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(0.04, 0.05, 0.06, 0.88)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	plate.material_override = m
	add_child(plate)


# Stands at `at` facing a wearer at the room centre.
func face_from(at: Vector3, eye := Vector3(0.0, 1.6, 0.0)) -> void:
	var to := Vector3(eye.x - at.x, 0.0, eye.z - at.z)
	transform = Transform3D(Basis.looking_at(-to), at)
