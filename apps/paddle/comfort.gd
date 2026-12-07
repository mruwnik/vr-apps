class_name PaddleComfort
extends MeshInstance3D

# Tunnel vision for what the inner ear doesn't feel: the boat turning faster than a stroke's own wiggle, and bumps
# (a rock or bank stopping the boat). A dark rim closes in quickly and opens slowly. strength 0 = off.

const SHADER := preload("res://common/vignette.gdshader")
const OPEN := 1.7
const CLOSED := 0.45
# A straight stroke yaws the boat about 0.1 rad/s back and forth; turns past that count.
const TURN_DEADZONE := 0.15
const TURN_FULL := 0.8
# Paddling surges stay under ~1 m/s^2; a bump stops the boat at 20+.
const ACCEL_FROM := 2.0
const ACCEL_FULL := 10.0
const ATTACK_S := 0.08
const RELEASE_S := 0.6

var strength := 0.6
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
	visible = false


# turn: the boat's yaw rate (rad/s); accel: its horizontal acceleration (m/s^2).
func feel(turn: float, accel: float, dt: float) -> float:
	var want := clampf(maxf((turn - TURN_DEADZONE) / (TURN_FULL - TURN_DEADZONE), (accel - ACCEL_FROM) / (ACCEL_FULL - ACCEL_FROM)), 0.0, 1.0) * strength
	level = lerpf(level, want, 1.0 - exp(-dt / (ATTACK_S if want > level else RELEASE_S)))
	mat.set_shader_parameter("inner", lerpf(OPEN, CLOSED, level))
	visible = level > 0.01
	return level
