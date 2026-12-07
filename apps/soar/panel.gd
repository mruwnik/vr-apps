class_name SoarPanel
extends Node3D

# A text panel readable at low display brightness: bright text with a heavy outline on a dark backing.

const MARGIN := 0.03

var label := Label3D.new()
var back := MeshInstance3D.new()
var quad := QuadMesh.new()


func _init(font_size := 40, pixel := 0.0015) -> void:
	label.font_size = font_size
	label.pixel_size = pixel
	label.outline_size = 14
	label.outline_modulate = Color.BLACK
	label.modulate = Color.WHITE
	label.no_depth_test = true
	label.render_priority = 51
	add_child(label)
	quad.material = SoarCalibView.glow(Color(0.0, 0.0, 0.0, 0.72))
	(quad.material as StandardMaterial3D).render_priority = 50
	back.mesh = quad
	add_child(back)


func show_text(text: String) -> void:
	visible = text != ""
	label.text = text
	# The label's box is only right a frame after its text changes, so the backing follows it every call.
	var box := label.get_aabb()
	quad.size = Vector2(box.size.x + 2.0 * MARGIN, box.size.y + 2.0 * MARGIN)
	back.position = Vector3(box.get_center().x, box.get_center().y, -0.005)
