extends Testing


func near(a: Vector3, b: Vector3, msg: String) -> void:
	assert_true(a.distance_to(b) < 1e-4, "%s: %s vs %s" % [msg, a, b])


# Shoulder at the origin, wrist 0.5 m out, 0.3 m bones: the elbow sits 0.25 along, sqrt(0.3² - 0.25²) toward the hint.
func test_elbow_bends_toward_the_hint() -> void:
	var e := Body.elbow(Vector3.ZERO, Vector3(0.5, 0, 0), 0.3, 0.3, Vector3(0.2, -1, 0))
	near(e, Vector3(0.25, -sqrt(0.09 - 0.0625), 0), "elbow down, hint's along-arm part ignored")
	var e2 := Body.elbow(Vector3(0, 1.4, 0), Vector3(0.3, 1.0, -0.2), 0.32, 0.27, Vector3.DOWN)
	assert_near(e2.distance_to(Vector3(0, 1.4, 0)), 0.32, 1e-4, "upper arm keeps its length")
	assert_near(e2.distance_to(Vector3(0.3, 1.0, -0.2)), 0.27, 1e-4, "forearm keeps its length")


# A hand beyond reach: the arm points at it, straight, and stops at its length.
func test_reach_clamps_beyond_arm_length() -> void:
	var w := Body.reach(Vector3.ZERO, Vector3(1, 0, 0), 0.3, 0.3)
	near(w, Vector3(0.6, 0, 0), "wrist at full reach")
	near(Body.elbow(Vector3.ZERO, w, 0.3, 0.3, Vector3.DOWN), Vector3(0.3, 0, 0), "straight arm")
	near(Body.reach(Vector3.ZERO, Vector3(0.4, 0, 0), 0.3, 0.3), Vector3(0.4, 0, 0), "within reach: unchanged")
	near(Body.reach(Vector3.ZERO, Vector3(0.001, 0, 0), 0.3, 0.2), Vector3(0.1, 0, 0), "too close: as folded as the bones allow")


# Shoulders hang below and behind the head, across its yaw only.
func test_shoulders_follow_head_yaw() -> void:
	var s := Body.shoulders(Vector3(0, 1.7, 0), PI / 2, 0.25, 0.4)
	near(s[0], Vector3(Body.BACK, 1.45, 0.2), "facing -x: left shoulder at +z, back toward +x")
	near(s[1], Vector3(Body.BACK, 1.45, -0.2), "right shoulder at -z")


# T-pose, wrists 1.6 m apart at 1.45 m, eyes at 1.75 m.
func test_measure_from_t_pose() -> void:
	var samples := []
	for i in 10:
		var jitter := Vector3(0, 0.002 * (i % 2), 0)
		samples.append({"head": Vector3(0, 1.75, 0) + jitter, "left": Vector3(-0.8, 1.45, 0) + jitter, "right": Vector3(0.8, 1.45, 0)})
	var m := Body.measure(samples)
	var width := Body.SHOULDER_SHARE * 1.6
	assert_near(m.shoulder_drop, 0.3, 0.002, "eyes to shoulders")
	assert_near(m.shoulder_width, width, 0.002, "shoulder width")
	assert_near(m.upper_arm + m.forearm, (1.6 - width) / 2, 0.002, "arm reaches from shoulder to wrist")
	assert_near(m.upper_arm / (m.upper_arm + m.forearm), Body.UPPER_SHARE, 1e-6, "upper arm share")


# Which hand holds which wand, from where the wands are across the body (head at 1.7 m facing -z): settled with the hands
# apart and low, kept while they are together (a draw: bow hand straight out, string hand at the face) or overhead.
func test_wands_are_assigned_to_the_hand_they_are_in() -> void:
	var head := Vector3(0, 1.7, 0)
	var cases := [
		[Vector3(-0.3, 1.0, -0.1), Vector3(0.3, 1.0, -0.1), true, false, "by name, arms down"],
		[Vector3(0.3, 1.0, -0.1), Vector3(-0.3, 1.0, -0.1), false, true, "left wand in the right hand"],
		[Vector3(-0.8, 1.45, 0), Vector3(0.8, 1.45, 0), true, false, "T-pose"],
		[Vector3(0.05, 1.55, -0.7), Vector3(0.0, 1.58, 0.0), true, true, "drawn, kept"],
		[Vector3(0.05, 1.55, -0.7), Vector3(0.0, 1.58, 0.0), false, false, "drawn, kept"],
		[Vector3(0.4, 1.9, 0), Vector3(-0.4, 1.9, 0), false, false, "overhead, kept"],
	]
	for c in cases:
		assert_true(Body.holding_swapped(head, 0.0, c[0], c[1], c[2]) == c[3], c[4])
	assert_true(Body.holding_swapped(head, PI, Vector3(0.3, 1.0, 0.1), Vector3(-0.3, 1.0, 0.1), true) == false, "turned round: by name")


# An arm raised past the face (a paddle's recovery stroke) fades instead of filling the view; arms in front stay solid.
func test_arms_fade_near_the_eyes() -> void:
	var eye := Vector3(0, 1.6, 0)
	assert_near(Body.fade(eye, Vector3(-0.2, 1.6, 0.05), Vector3(0.2, 1.6, 0.05)), 0.0, 0.01, "across the face: gone")
	assert_near(Body.fade(eye, Vector3(0.2, 1.4, -0.1), Vector3(0.3, 1.1, -0.4)), 1.0, 0.01, "low and ahead: solid")
	var mid := Body.fade(eye, Vector3(-0.2, 1.6, -0.2), Vector3(0.2, 1.6, -0.2))
	assert_true(mid > 0.0 and mid < 1.0, "in between: partly faded (%s)" % mid)
