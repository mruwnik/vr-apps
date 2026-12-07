extends Testing

const G := 9.81
const FPS := 0.3048


func no_drag() -> Dictionary:
	var arrow := Arrows.get_arrow("carbon_target")
	arrow["cd"] = 0.0
	return arrow


func landing_of(arrow: Dictionary, wind: Vector3, pos: Vector3, vel: Vector3, dt := ArcheryPhysics.DT) -> Vector3:
	var states := ArcheryPhysics.fly(pos, vel, arrow, wind, func(s): return s.pos.y < 0.0, dt)
	return ArcheryPhysics.landing(states)


# Flat-ish shot down -Z from 1.5 m.
func shot_vel(speed: float, pitch_deg: float) -> Vector3:
	var p := deg_to_rad(pitch_deg)
	return Vector3(0.0, sin(p), -cos(p)) * speed


func muzzle_fps(bow_type: String, peak_lb: float, draw_in: float, mass_gr: float) -> float:
	var bow := Bows.get_bow(bow_type, peak_lb, draw_in)
	var arrow := Arrows.get_arrow("aluminium", mass_gr)
	return ArcheryPhysics.launch_speed(bow, bow.power_stroke_m, arrow.mass_kg) / FPS


func test_vacuum_range_is_v2_over_g() -> void:
	var v := 50.0
	var land := landing_of(no_drag(), Vector3.ZERO, Vector3.ZERO, Vector3(v, v, 0.0) / sqrt(2.0))
	assert_near(land.x, v * v / G, v * v / G * 0.001, "range")


func test_drag_reduces_range_monotonically_in_cd() -> void:
	var ranges: Array[float] = []
	for cd in [0.0, 1.0, 1.8, 2.8]:
		var arrow := Arrows.get_arrow("carbon_target")
		arrow["cd"] = cd
		ranges.append(-landing_of(arrow, Vector3.ZERO, Vector3(0, 1.5, 0), shot_vel(60.0, 6.0)).z)
	for i in range(1, ranges.size()):
		assert_true(ranges[i] < ranges[i - 1], "range %d (%s) not below range %d (%s)" % [i, ranges[i], i - 1, ranges[i - 1]])


func test_wind_direction_and_headwind() -> void:
	var arrow := Arrows.get_arrow("carbon_target")
	var start := Vector3(0, 1.5, 0)
	var vel := shot_vel(60.0, 6.0)
	var calm := landing_of(arrow, Vector3.ZERO, start, vel)
	var side := landing_of(arrow, ArcheryPhysics.wind_vector(8.0, 90.0), start, vel)
	var head := landing_of(arrow, ArcheryPhysics.wind_vector(8.0, 0.0), start, vel)
	var tail := landing_of(arrow, ArcheryPhysics.wind_vector(8.0, 180.0), start, vel)
	assert_true(side.x < calm.x - 0.1, "wind from +X should push toward -X: %s vs %s" % [side.x, calm.x])
	assert_true(-head.z < -calm.z, "headwind shortens")
	assert_true(-tail.z > -calm.z, "tailwind lengthens")
	assert_near(ArcheryPhysics.wind_vector(5.0, 0.0).z, 5.0, 1e-6, "from 0 blows toward +Z")
	assert_near(ArcheryPhysics.wind_vector(5.0, 90.0).x, -5.0, 1e-6, "from 90 blows toward -X")


func test_velocity_sanity_ranges() -> void:
	var cases := [
		["recurve", 50.0, 28.0, 450.0, 190.0, 215.0],
		["longbow", 50.0, 28.0, 500.0, 160.0, 185.0],
		["compound", 70.0, 30.0, 350.0, 310.0, 340.0],
	]
	for c in cases:
		var fps := muzzle_fps(c[0], c[1], c[2], c[3])
		assert_true(fps >= c[4] and fps <= c[5], "%s %.1f fps outside %s-%s" % [c[0], fps, c[4], c[5]])
	var compound := Bows.get_bow("compound", 70.0, 30.0)
	var hold := ArcheryPhysics.force(compound, compound.power_stroke_m)
	assert_true(hold < 0.35 * compound.peak_n, "compound holding force %s N vs W %s N" % [hold, compound.peak_n])


func test_compound_letoff_and_recurve_energy() -> void:
	var compound := Bows.get_bow("compound", 70.0, 30.0)
	assert_true(ArcheryPhysics.force(compound, compound.power_stroke_m) < 0.35 * compound.peak_n, "let-off")
	var recurve := Bows.get_bow("recurve", 50.0, 28.0)
	var analytic: float = recurve.peak_n * recurve.power_stroke_m / 1.8
	var e := ArcheryPhysics.energy(recurve, recurve.power_stroke_m)
	assert_near(e, analytic, analytic * 0.02, "recurve energy")


func test_energy_monotone_and_zero_at_origin() -> void:
	for type in ["longbow", "recurve", "horsebow", "compound"]:
		var bow := Bows.get_bow(type)
		assert_near(ArcheryPhysics.energy(bow, 0.0), 0.0, 1e-9, "%s E(0)" % type)
		var prev := 0.0
		for i in range(1, 21):
			var e := ArcheryPhysics.energy(bow, bow.power_stroke_m * i / 20.0)
			assert_true(e > prev, "%s energy not increasing at step %d" % [type, i])
			prev = e


func test_rk4_step_halving_changes_landing_under_1mm() -> void:
	var arrow := Arrows.get_arrow("carbon_target")
	var wind := ArcheryPhysics.wind_vector(5.0, 60.0)
	var start := Vector3(0, 1.5, 0)
	var vel := shot_vel(60.0, 5.0)
	var coarse := landing_of(arrow, wind, start, vel, ArcheryPhysics.DT)
	var fine := landing_of(arrow, wind, start, vel, ArcheryPhysics.DT / 2.0)
	assert_true(-coarse.z > 55.0 and -coarse.z < 80.0, "scenario is a ~70 m shot, got %s" % -coarse.z)
	assert_true(coarse.distance_to(fine) < 0.001, "landing moved %s m" % coarse.distance_to(fine))


func test_score_rings() -> void:
	var face := 0.8
	var eps := 1e-4
	assert_true(ArcheryPhysics.score(face, Vector2.ZERO) == 10, "centre")
	assert_true(ArcheryPhysics.score(face, Vector2(face / 2.0 - eps, 0.0)) == 1, "outer edge in")
	assert_true(ArcheryPhysics.score(face, Vector2(0.0, face / 2.0 + eps)) == 0, "just outside")
