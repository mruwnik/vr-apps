extends Testing

const DT := 1.0 / 90.0
const FAST_STEP := 25.0 * DT


func test_sphere_sphere_catches_a_fast_pass_between_frames() -> void:
	var half := Vector3(0.0, 0.0, FAST_STEP / 2.0)
	var still := Vector3.ZERO
	assert_true(half.length() > 0.12 and FAST_STEP > 0.12, "frame ends overlap, test proves nothing")
	var hit := Sweep.sphere_sphere(half, -half, 0.06, still, still, 0.06)
	assert_true(not hit.is_empty(), "swept pass missed")
	assert_near(hit.t, (half.z - 0.12) / FAST_STEP, 1e-4, "contact time")
	assert_true(Sweep.sphere_sphere(half + Vector3.RIGHT * 0.2, -half + Vector3.RIGHT * 0.2, 0.06, still, still, 0.06).is_empty(), "missed by 8 cm yet hit")


func test_sphere_sphere_both_moving_uses_relative_motion() -> void:
	var hit := Sweep.sphere_sphere(Vector3(0, 0, 0.3), Vector3(0, 0, -0.3), 0.05, Vector3(0, 0, -0.3), Vector3(0, 0, 0.3), 0.05)
	assert_near(hit.t, 0.5 - 0.1 / 1.2, 1e-4, "head-on contact time")


func test_segment_sphere_sees_a_club_swung_through_a_missile() -> void:
	var a0 := Vector3(-0.125, 0.0, 0.0)
	var b0 := Vector3(0.125, 0.0, 0.0)
	var step := Vector3(0.0, 0.0, -FAST_STEP)
	var missile := Vector3(0.0, 0.0, -FAST_STEP / 2.0)
	var before := Sweep.segment_sphere(a0, b0, a0, b0, missile, missile, 0.12)
	assert_true(before.is_empty(), "still club touches the missile")
	var hit := Sweep.segment_sphere(a0, b0, a0 + step, b0 + step, missile, missile, 0.12)
	assert_true(not hit.is_empty(), "25 m/s club tunnelled through the missile")
	assert_true(hit.normal.dot(Vector3.FORWARD) > 0.99, "normal %s should point along the swing" % hit.normal)
	var beside := Vector3(0.0, 0.3, -FAST_STEP / 2.0)
	assert_true(Sweep.segment_sphere(a0, b0, a0 + step, b0 + step, beside, beside, 0.12).is_empty(), "missed by 18 cm yet hit")


func test_segment_sphere_sees_the_far_end_of_a_swinging_segment() -> void:
	var pivot := Vector3.ZERO
	var tip0 := Vector3(0.0, 0.7, 0.0)
	var tip1 := Vector3(0.35, 0.606, 0.0)
	var near_tip := Vector3(0.17, 0.63, 0.0)
	assert_true(not Sweep.segment_sphere(pivot, tip0, pivot, tip1, near_tip, near_tip, 0.05).is_empty(), "frame sweep missed a target near the tip")
	var beyond := Vector3(0.23, 0.85, 0.0)
	assert_true(Sweep.segment_sphere(pivot, tip0, pivot, tip1, beyond, beyond, 0.05).is_empty(), "target past the blade's reach hit")


func test_disc_sphere_matches_a_racket_pass() -> void:
	var face := Basis(Vector3.RIGHT, PI / 2.0)
	var before := Transform3D(face, Vector3(0.0, 0.0, FAST_STEP / 2.0))
	var after := Transform3D(face, Vector3(0.0, 0.0, -FAST_STEP / 2.0))
	var bomb := Vector3(0.0, 0.0, -0.03)
	assert_true(not Sweep.disc_sphere(before, after, 0.13, bomb, bomb, 0.08).is_empty(), "swept pass missed")
	var rim := bomb + Vector3(0.3, 0.0, 0.0)
	assert_true(Sweep.disc_sphere(before, after, 0.13, rim, rim, 0.08).is_empty(), "missed the rim by 17 cm yet hit")


func test_box_tests_catch_thin_passes() -> void:
	var lo := Vector3(-0.1, -0.1, -0.1)
	var hi := Vector3(0.1, 0.1, 0.1)
	var step := Vector3(0.0, 0.0, -1.0)
	var a := Vector3(0.0, 0.0, 0.6)
	assert_true(not Sweep.sphere_box(a, a + step, 0.03, lo, hi).is_empty(), "sphere skipped the box")
	assert_true(Sweep.sphere_box(a + Vector3.UP, a + Vector3.UP + step, 0.03, lo, hi).is_empty(), "sphere above the box hit")
	var seg := Vector3(0.0, 0.5, 0.0)
	assert_true(not Sweep.segment_box(a, a + seg, a + step, a + seg + step, lo, hi).is_empty(), "segment skipped the box")
	assert_true(Sweep.segment_box(a + Vector3.UP, a + Vector3.UP + seg, a + Vector3.UP + step, a + Vector3.UP + seg + step, lo, hi).is_empty(), "segment above the box hit")


func test_segment_segment_within_radius_of_a_static_path() -> void:
	var p := Vector3(-0.25, 0.0, 0.0)
	var q := Vector3(0.25, 0.0, 0.0)
	var a := Vector3(0.0, 0.0, 0.5)
	var b := Vector3(0.0, 0.3, 0.5)
	var back := Vector3(0.0, 0.0, -0.5)
	assert_true(not Sweep.segment_segment(a, b, a + back, b + back, p, q, 0.05).is_empty(), "club passing through the path missed")
	var off := Vector3(0.0, 0.0, 0.3)
	assert_true(Sweep.segment_segment(a + off, b + off, a + off, b + off, p, q, 0.05).is_empty(), "club 30 cm off the path hit")


func test_substeps_follow_travel_and_are_capped() -> void:
	assert_true(Sweep.steps(0.0, 0.1) == 1, "no motion")
	assert_true(Sweep.steps(0.3, 0.1) == 6, "0.3 m over a 0.1 m radius")
	assert_true(Sweep.steps(1000.0, 0.1) == Sweep.MAX_STEPS, "cap")
