extends Testing

const BowScript := preload("res://archery/bow.gd")
const G := 9.81
const TARGET_M := 18.0


# Anchored as an archer does: the string fingers at the corner of the mouth under the aiming eye, the wand's ring
# (12 cm up the handle) beside the ear, the bow hand out on the line from that eye to the target. `draw` is -1 for a
# left-hand draw (bow in the right hand), +1 for a right-hand draw. Returns the release and the poses it came from.
func anchored_shot(draw: float) -> Dictionary:
	var eye := Vector3(draw * 0.032, 1.65, 0.0)
	var nock := eye + Vector3(0, -0.09, -0.01)
	var to_ear := Vector3(draw * 0.043, 0.07, 0.08).normalized()
	var ring := nock + to_ear * BowScript.PALM.length()
	var string_wand := Transform3D(Basis(Quaternion(BowScript.PALM.normalized(), (nock - ring).normalized())), ring)
	var target := Vector3(eye.x, ArcheryPhysics.TARGET_CENTRE_HEIGHT, -TARGET_M)
	var rest := eye + (target - eye).normalized() * 0.72
	var side: float = -draw * 0.012
	return {"nock": nock, "rest": rest, "target": target,
			"release": BowScript.release(BowScript.fingers(string_wand), rest, Vector3.UP, side)}


# The arrow follows the line from the string fingers through the bow hand and only gravity pulls it off that line,
# whichever hand draws. the wearer aimed 2 m left of the 18 m butt to hit it when the nock was taken at the wand's ring.
func test_an_anchored_shot_flies_along_the_line_from_the_fingers_through_the_bow_hand() -> void:
	var bow := Bows.get_bow("longbow", 50, 28)
	var arrow := Arrows.get_arrow("wood_feather", 550)
	var v0 := ArcheryPhysics.launch_speed(bow, bow.power_stroke_m, arrow.mass_kg)
	for draw in [-1.0, 1.0]:
		var s := anchored_shot(draw)
		var states := ArcheryPhysics.fly(s.release.origin, s.release.dir * v0, arrow, Vector3.ZERO, func(st: Dictionary) -> bool: return st.pos.z <= -TARGET_M)
		var land: Vector3 = states[-1].pos
		var t: float = states[-1].t
		var line: Vector3 = s.nock + (s.rest - s.nock) * ((land.z - s.nock.z) / (s.rest.z - s.nock.z))
		var hand := "left" if draw < 0.0 else "right"
		assert_near(land.x, s.target.x, 0.03, "%s-hand draw: across the lane at %d m" % [hand, TARGET_M])
		assert_near(line.y - land.y, 0.5 * G * t * t, 0.05, "%s-hand draw: below the finger-to-bow-hand line by gravity's drop" % hand)
