class_name LullMeter
extends Node3D

# The time scale on the wrist: a bar that fills with the clock and its percentage, readable with a glance down at
# the hand. Child of a hand (the aim pose's frame); its face tilts up and back toward the eyes.

const AT := Vector3(0, 0.055, 0.22)
const TILT_DEG := -55.0
const WIDTH := 0.13
const HEIGHT := 0.016
const STILL := Color(0.45, 0.75, 1.0)
const MOVING := Color(1.0, 0.65, 0.25)

var fill := MeshInstance3D.new()
var label := Label3D.new()
var fill_mat := StandardMaterial3D.new()


func _init() -> void:
	transform = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(TILT_DEG)), AT)
	var back := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(WIDTH + 0.01, HEIGHT + 0.01, 0.004)
	back.mesh = bm
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.08, 0.07, 0.12)
	back.material_override = dark
	add_child(back)
	var fm := BoxMesh.new()
	fm.size = Vector3(WIDTH, HEIGHT, 0.004)
	fill.mesh = fm
	fill_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fill.material_override = fill_mat
	fill.position.z = 0.002
	add_child(fill)
	label.pixel_size = 0.0006
	label.font_size = 48
	label.outline_size = 8
	label.position = Vector3(0, HEIGHT * 1.8, 0.003)
	add_child(label)
	show_scale(0.0)


func show_scale(scale: float) -> void:
	var u := clampf(scale, 0.0, 1.0)
	fill.scale.x = maxf(u, 0.01)
	fill.position.x = -WIDTH * (1.0 - fill.scale.x) / 2.0
	fill_mat.albedo_color = STILL.lerp(MOVING, u)
	label.text = "time %d%%" % roundi(scale * 100.0)
	label.modulate = fill_mat.albedo_color
