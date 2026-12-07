extends Node3D

# Floor marker for the plane the beat is timed to: a line across the track and a pad to stand on. Red when the head is
# off it by more than the tolerance, because then every block lands early or late by offset / speed.
# Pale lilac like the causeway's edges (cyan is the right hand's); off is the red of a broken combo, throbbing.
const ON := Color(0.85, 0.75, 1.0)
const OFF := Color(1.0, 0.1, 0.25)
const PAD := Vector2(0.6, 0.4)
const LINE_W := 2.4
const LIFT := 0.006
const GLOW_M := 0.2

var line := SlashStage.shader("glow")
var pad := SlashStage.shader("stand")


func _ready() -> void:
	line.set_shader_parameter("soft", 0.0)
	add_quad(Vector2(LINE_W, 0.012), line)
	pad.set_shader_parameter("size", PAD)
	add_quad(PAD + Vector2.ONE * GLOW_M, pad)
	light(true)


func add_quad(size: Vector2, mat: Material, at := Vector3.ZERO) -> void:
	var q := PlaneMesh.new()
	q.size = size
	var m := MeshInstance3D.new()
	m.mesh = q
	m.position = at + Vector3(0.0, LIFT, 0.0)
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(m)


func light(on: bool) -> void:
	var c := ON if on else OFF
	var throb := 0.0 if on else 0.6 + 0.6 * sin(Time.get_ticks_msec() / 1000.0 * TAU * 2.0)
	line.set_shader_parameter("col", c)
	line.set_shader_parameter("energy", 1.5 * (1.0 + throb))
	pad.set_shader_parameter("col", c)
	pad.set_shader_parameter("throb", throb)
