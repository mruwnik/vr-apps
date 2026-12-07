extends Testing

const BED := AABB(Vector3(1.9, 0.3, -0.7), Vector3(1.4, 0.5, 1.4))
const LOCKER := AABB(Vector3(0.2, 0.1, -1.0), Vector3(1.0, 0.8, 0.5))


func test_specs_cover_free_faces() -> void:
	var locker := Handles.specs(LOCKER, Vector3(0.2, 0, -1.0), "l")
	assert_true(locker.map(func(h): return [h.kind, h.outward]) == [["along", 1.0], ["depth", 1.0]], "wall locker: along + depth away from wall")
	var bed := Handles.specs(BED, Vector3(3.3, 0, 0), "bed")
	assert_true(bed.map(func(h): return [h.kind, h.outward, h.mult]) == [["along", -1.0, 1.0], ["depth", 1.0, 2.0], ["depth", -1.0, 2.0]], "centreline bed: both z faces, doubled")


func test_handle_follows_the_placed_face() -> void:
	var anchor := Vector3(3.3, 0, 0)
	var t := Fitout.place(BED, anchor, 0.7, 1.4, BED.size.y, 3.3, BED.position.y)
	assert_near((t * Handles.face_point(BED, "along", -1.0)).x, 3.3 - 0.7, 1e-5, "free end sits one length from the anchor")
	var u := Fitout.place(BED, anchor, 1.4, 0.7, BED.size.y, 3.3, BED.position.y)
	assert_near((u * Handles.face_point(BED, "depth", 1.0)).z, 0.35, 1e-5, "half the depth from the centreline")


func test_pulling_toward_anchor_shortens_and_clamps() -> void:
	assert_near(Handles.dragged(1.4, 0.2, -1.0, 1.0, Handles.LENGTH_LIMITS), 1.2, 1e-5, "0.2 m toward the anchor")
	assert_near(Handles.dragged(1.4, 0.1, 1.0, 2.0, Handles.DEPTH_LIMITS), 1.6, 1e-5, "centreline depth grows twice as fast")
	assert_near(Handles.dragged(1.4, 5.0, -1.0, 1.0, Handles.LENGTH_LIMITS), 0.1, 1e-5, "clamped")


# While a knob is held its label says which size it changes and what it is now.
func test_drag_label_names_the_size() -> void:
	var bed := Handles.specs(BED, Vector3(3.3, 0, 0), "bed")
	var locker := Handles.specs(LOCKER, Vector3(0.2, 0, -1.0), "locker left")
	var size := {"length": 1.59, "depth": 1.4}
	assert_true(Handles.label(bed[0], size) == "bed along 1.59 m", Handles.label(bed[0], size))
	assert_true(Handles.label(bed[1], size) == "bed across 1.40 m", Handles.label(bed[1], size))
	assert_true(Handles.label(locker[1], {"length": 2.0, "depth": 0.4}) == "locker left out from the wall 0.40 m", Handles.label(locker[1], {"length": 2.0, "depth": 0.4}))
