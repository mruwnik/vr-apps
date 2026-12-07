class_name SoarComfort
extends MeshInstance3D

# Tunnel vision while the view turns or the body accelerates (the vestibular mismatch that makes flying sick-making):
# a dark rim closes in from the periphery, quickly on, slowly off. strength 0 = off.

const SHADER := preload("res://common/vignette.gdshader")
const OPEN := 1.7
const CLOSED := 0.42
const TURN_FULL := 0.8
const ACCEL_FULL := 6.0
const ATTACK_S := 0.08
const RELEASE_S := 0.6

var strength := 0.6
# Below these nothing closes in (paddle: a stroke's own yaw wiggle and surge).
var turn_deadzone := 0.0
var accel_from := 0.0
var level := 0.0
var mat := ShaderMaterial.new()


func _init() -> void:
	var sphere := SphereMesh.new()
	sphere.radius = 0.15
	sphere.height = 0.3
	mesh = sphere
	mat.shader = SHADER
	mat.render_priority = 100
	material_override = mat
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


# turn: the view's angular speed (rad/s, real time); accel: the body's acceleration felt (m/s^2) minus gravity's 1 g.
func feel(turn: float, accel: float, dt: float) -> float:
	var want := clampf(maxf((turn - turn_deadzone) / (TURN_FULL - turn_deadzone), (accel - accel_from) / (ACCEL_FULL - accel_from)), 0.0, 1.0) * strength
	level = lerpf(level, want, 1.0 - exp(-dt / (ATTACK_S if want > level else RELEASE_S)))
	mat.set_shader_parameter("inner", lerpf(OPEN, CLOSED, level))
	visible = level > 0.01
	return level
