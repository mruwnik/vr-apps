class_name SoarSpeedBar
extends Node3D

# Airspeed as a bar: red below the stall, green over the band to glide in, a white tick at the current speed, and a
# warning above it as a wing nears its stall.

const WIDTH := 0.3
const HEIGHT := 0.025
const TOP_MS := 25.0

var tick := MeshInstance3D.new()
var slow := Label3D.new()


func build(stall_ms: float, green: Array) -> void:
	add_child(strip(0.0, TOP_MS, Color(0.15, 0.15, 0.15, 0.8), 0.0))
	add_child(strip(0.0, stall_ms, Color(0.9, 0.15, 0.1, 0.9), 0.001))
	add_child(strip(green[0], green[1], Color(0.2, 0.9, 0.3, 0.95), 0.001))
	tick = strip(0.0, 0.4, Color.WHITE, 0.002)
	tick.scale.y = 2.5
	add_child(tick)
	slow.text = "SLOW - wands down"
	slow.font_size = 40
	slow.pixel_size = 0.0011
	slow.outline_size = 12
	slow.modulate = Color(1.0, 0.3, 0.2)
	slow.no_depth_test = true
	slow.render_priority = 53
	slow.position = Vector3(0.0, 0.035, 0.003)
	add_child(slow)


func strip(from_ms: float, to_ms: float, colour: Color, lift: float) -> MeshInstance3D:
	var box := QuadMesh.new()
	box.size = Vector2(x_of(to_ms) - x_of(from_ms), HEIGHT)
	box.material = SoarCalibView.glow(colour)
	(box.material as StandardMaterial3D).render_priority = 50 + int(lift * 1000.0)
	var m := MeshInstance3D.new()
	m.mesh = box
	m.position = Vector3(0.5 * (x_of(from_ms) + x_of(to_ms)), 0.0, lift)
	return m


static func x_of(ms: float) -> float:
	return (clampf(ms, 0.0, TOP_MS) / TOP_MS - 0.5) * WIDTH


# near_stall: a wing is close to (or past) its stall.
func show_speed(ms: float, near_stall: bool) -> void:
	tick.position.x = x_of(ms)
	slow.visible = near_stall
