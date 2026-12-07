extends Testing

const Lane := preload("res://archery/lane.gd")
const LANES := {18.0: 0.0, 70.0: 2.0}


func hit(a: Vector3, b: Vector3) -> Dictionary:
	return Lane.hit_test(a, b, LANES)


func test_segment_crossing_butt_face_hits_with_offset() -> void:
	var r := hit(Vector3(0.2, 1.5, -17.0), Vector3(0.2, 1.5, -19.0))
	assert_true(r.kind == "butt" and r.distance == 18.0, "butt 18")
	assert_near(r.pos.z, -17.95, 1e-6, "front face plane")
	assert_near(r.offset.x, 0.2, 1e-6, "offset x")
	assert_near(r.offset.y, 0.2, 1e-6, "offset y relative to centre")


func test_segment_beside_or_above_butt_passes() -> void:
	assert_true(hit(Vector3(0.7, 1.3, -17.0), Vector3(0.7, 1.3, -19.0)).is_empty(), "wide")
	assert_true(hit(Vector3(0.0, 2.1, -17.0), Vector3(0.0, 2.1, -19.0)).is_empty(), "high")


func test_ground_crossing_is_interpolated() -> void:
	var r := hit(Vector3(0, 1.0, -10.0), Vector3(0, -1.0, -12.0))
	assert_true(r.kind == "ground", "ground")
	assert_near(r.pos.z, -11.0, 1e-6, "linear interpolation")
	assert_near(r.pos.y, 0.0, 1e-6, "on the ground")


func test_ground_before_plane_wins_and_low_miss_of_butt_is_ground() -> void:
	var under := hit(Vector3(0, 0.4, -17.0), Vector3(0, -0.4, -19.0))
	assert_true(under.kind == "ground", "passes under the butt's bottom edge")
	var steep := hit(Vector3(0, 0.1, -17.9), Vector3(0, -3.0, -18.1))
	assert_true(steep.kind == "ground", "ground crossing precedes the plane")


func test_butt_in_another_lane_is_offset_by_its_centre() -> void:
	var r := hit(Vector3(2.5, 1.3, -69.0), Vector3(2.5, 1.3, -71.0))
	assert_true(r.kind == "butt" and r.distance == 70.0, "lane at x=2")
	assert_near(r.offset.x, 0.5, 1e-6, "offset from lane centre")
	assert_true(hit(Vector3(0.0, 1.3, -69.0), Vector3(0.0, 1.3, -71.0)).is_empty(), "centre line misses the x=2 lane")


# A miss is told against the butt the session shoots at: where the flight crossed its face's plane, or how far short
# it came down.
func test_a_miss_is_told_against_the_chosen_butt() -> void:
	var cases := [
		[[Vector3(0.8, 0.9, -60.0), Vector3(0.8, 0.9, -80.0)], 70.0, "1.2 m left, 0.4 m low of the 70 m butt"],
		[[Vector3(0, 2.6, -10.0), Vector3(0, 2.6, -25.0), Vector3(0, 0, -40.0)], 18.0, "1.3 m high of the 18 m butt"],
		[[Vector3(0, 1.5, 0), Vector3(2.3, 0, -60.0)], 70.0, "10 m short of the 70 m butt"],
	]
	for c in cases:
		var words := Lane.miss_words(PackedVector3Array(c[0]), LANES, c[1])
		assert_true(words == c[2], "%s: %s" % [c[2], words])
