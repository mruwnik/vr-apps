extends Testing

const Van := preload("res://van/van.gd")
const Scenery := preload("res://van/scenery.gd")


# The tyres stand on the scenery's ground, and the rear wheels sit in the interior's wheel arches.
func test_wheels_stand_on_the_ground_under_the_arches() -> void:
	var shell: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Van.SHELL))
	var arch_x: float = (shell.wheel_arches.x_front + shell.wheel_arches.x_rear) / 2
	var wheels := Chassis.wheels(shell)
	assert_true(wheels.size() == 4, "four wheels")
	for w in wheels:
		assert_near(w.y - Chassis.TYRE_RADIUS, Scenery.GROUND_Y, 0.005, "tyre on the ground")
	for w in wheels.filter(func(w: Vector3) -> bool: return w.x > 0):
		assert_near(w.x, arch_x, 0.02, "rear wheel under the arch")
		assert_true(absf(w.z) - Chassis.TYRE_WIDTH / 2 < shell.cross_section[0].half_width, "tyre's inner edge under the arch")
