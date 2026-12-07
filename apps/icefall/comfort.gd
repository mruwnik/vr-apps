class_name IcefallComfort
extends Node3D

# Against the sickness of being moved by your own arms: a dark rim closes in while the world moves (quickly on,
# slowly off), and a faint ring at eye height stays put with the body, a horizon that never moves with the ice.

const SHADER := preload("res://common/vignette.gdshader")
const OPEN := 1.7
const CLOSED := 0.5
const FULL_MPS := 1.0
const ATTACK_S := 0.08
const RELEASE_S := 0.5
const RING_M := 2.5
const RING_Y := 1.6
const FEATHER := 0.3
# The head this far into the ice sees only black.
const DARK_M := 0.08
# The vignette is for the wearer's eyes: the spectator (stream, snapshots) leaves this layer out.
const LAYER := 1 << 19

var strength := 0.6
var horizon := true
var always := false
var level := 0.0
var vignette := MeshInstance3D.new()
var ring := MeshInstance3D.new()
var mat := ShaderMaterial.new()
var ring_mat := StandardMaterial3D.new()


func _init(camera: Node3D) -> void:
	var sphere := SphereMesh.new()
	sphere.radius = 0.15
	sphere.height = 0.3
	vignette.mesh = sphere
	mat.shader = SHADER
	mat.set_shader_parameter("feather", FEATHER)
	mat.render_priority = 100
	vignette.material_override = mat
	vignette.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	vignette.layers = LAYER
	camera.add_child(vignette)
	var torus := TorusMesh.new()
	torus.inner_radius = RING_M - 0.01
	torus.outer_radius = RING_M + 0.01
	torus.rings = 96
	ring.mesh = torus
	ring.position.y = RING_Y
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.albedo_color = Color(1, 0.85, 0.5, 0.0)
	ring.material_override = ring_mat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ring)


# speed: how fast the world moves past the wearer (m/s), dt real time, into_m how far the head is into the ice.
func feel(speed: float, dt: float, into_m := 0.0) -> float:
	var want := clampf(speed / FULL_MPS, 0.0, 1.0)
	level = lerpf(level, want, 1.0 - exp(-dt / (ATTACK_S if want > level else RELEASE_S)))
	var dark := clampf(into_m / DARK_M, 0.0, 1.0)
	mat.set_shader_parameter("inner", lerpf(lerpf(OPEN, CLOSED, level * strength), -FEATHER, dark))
	vignette.visible = level * strength > 0.01 or dark > 0.0
	ring_mat.albedo_color.a = 0.5 if always else 0.5 * level
	ring.visible = horizon and ring_mat.albedo_color.a > 0.01
	return level
