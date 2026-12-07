class_name LullVeil
extends Node3D

# Child of the camera: the ink wipe (veil.gdshader) with one line of text. wipe() covers the view over out_s, calls
# at_dark once it is covered, holds, and clears over in_s, all in real time. No camera motion: comfortable in VR.

const RADIUS := 0.4
const TEXT_AT := Vector3(0, 0, -0.9)
const PRIORITY := 100

var sphere := MeshInstance3D.new()
var label := Label3D.new()
var mat := ShaderMaterial.new()
var t := 0.0
var plan := {}


func _init() -> void:
	var mesh := SphereMesh.new()
	mesh.radius = RADIUS
	mesh.height = RADIUS * 2.0
	mesh.radial_segments = 32
	mesh.rings = 16
	mat.shader = preload("res://lull/veil.gdshader")
	mat.render_priority = PRIORITY
	mesh.material = mat
	sphere.mesh = mesh
	sphere.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(sphere)
	label.position = TEXT_AT
	label.pixel_size = 0.0011
	label.font_size = 56
	label.outline_size = 0
	label.modulate = Color(1.0, 0.86, 0.7)
	label.no_depth_test = true
	label.render_priority = PRIORITY + 1
	label.shaded = false
	add_child(label)
	show_amount(0.0)


func busy() -> bool:
	return not plan.is_empty()


func wipe(text: String, at_dark: Callable, out_s := 0.5, hold_s := 0.8, in_s := 0.5) -> void:
	plan = {"text": text, "at_dark": at_dark, "out": out_s, "hold": hold_s, "in": in_s, "fired": false}
	t = 0.0


func _process(delta: float) -> void:
	if plan.is_empty():
		return
	t += delta
	var p := plan
	if t >= p.out and not p.fired:
		p.fired = true
		p.at_dark.call()
	var a := 1.0
	if t < p.out:
		a = t / p.out
	elif t > p.out + p.hold:
		a = 1.0 - (t - p.out - p.hold) / p.in
	show_amount(clampf(a, 0.0, 1.0), p.text)
	if t >= p.out + p.hold + p.in:
		plan = {}
		show_amount(0.0)


# The line shows only while the ink is nearly full, so it is never read over the world.
func show_amount(a: float, text := "") -> void:
	mat.set_shader_parameter("amount", a)
	sphere.visible = a > 0.0
	label.text = text
	label.modulate.a = clampf((a - 0.7) / 0.3, 0.0, 1.0)
	label.visible = label.modulate.a > 0.0 and text != ""
