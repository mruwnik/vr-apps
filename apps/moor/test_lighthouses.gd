extends Testing

const LIGHTHOUSES := preload("res://moor/lighthouses.gd")
# A two-station lighthousedb universe and chaperone standing (station orientations real, positions and serials made up).
const BASES := [
	{"base_serial_number": 1000000001, "target_pose": {"pose": [0.00183817721, -0.997436225, -0.00151043769, 0.0715211034, 0.0130734444, 0.260482222, -3.5], "variance": 4.64200166e-05}},
	{"base_serial_number": 1000000002, "target_pose": {"pose": [0, 0, 0, 1, 0, 0, 0], "variance": 0}},
]
const STANDING := {"translation": [0.5, 1.5, 2.0], "yaw": 0.0}


func test_stations_land_upright_in_stage_space_facing_each_other() -> void:
	var s: Array = LIGHTHOUSES.stations(BASES, SteamVR.universe_to_stage(STANDING))
	var far: Transform3D = s[0].pose
	var ref: Transform3D = s[1].pose
	assert_true(ref.origin.is_equal_approx(Vector3(0.5, 1.5, 2.0)), "reference at the universe origin: %s" % ref.origin)
	assert_true(far.origin.distance_to(Vector3(0.513, 1.760, -1.5)) < 0.005, "station 1: %s" % far.origin)
	assert_true(s[1].reference and not s[0].reference, "identity pose with no variance is the reference")
	assert_true(far.basis.y.dot(Vector3.UP) > 0.999 and ref.basis.y.dot(Vector3.UP) > 0.999, "upright")
	assert_true((-far.basis.z).dot(-ref.basis.z) < -0.98, "facing each other")
