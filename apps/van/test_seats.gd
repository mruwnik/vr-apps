extends Testing

const Van := preload("res://van/van.gd")
const HALF := 1.0


func seat() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(Van.SHELL)).cab.driver_seat


func merged(b: Dictionary) -> AABB:
	return b.values().reduce(func(a: AABB, c: AABB) -> AABB: return a.merge(c))


# The standard seat ignores the swivel settings. On a swivel base the seat rises by the base and turns about its middle,
# cushion front inboard first (toward -z for the passenger at +z) so the backrest swings outboard, until at 180 deg the
# cushion front points rearward.
func test_swivel_lifts_and_turns_inboard() -> void:
	var s := seat()
	var still := merged(Seats.boxes(s, 0.45, 0.0, 0.0))
	assert_true(merged(Seats.boxes(s, 0.45, Seats.lift_of("standard", 0.05), Seats.turn_of("standard", 90.0))) == still, "standard ignores lift and turn")
	var up := merged(Seats.boxes(s, 0.45, 0.05, 0.0))
	assert_near(up.position.y - still.position.y, 0.05, 1e-6, "lifted by the base")
	var quarter := Seats.boxes(s, 0.45, 0.05, 90.0)
	assert_true(quarter.backrest.get_center().z > 0.45 + 0.1, "a quarter turn swings the backrest outboard: %s" % quarter.backrest)
	var half := Seats.boxes(s, 0.45, 0.05, 180.0)
	assert_true(half.cushion.get_center().x > Seats.pivot_x(s) and half.backrest.get_center().x < Seats.pivot_x(s), "faces rearward: %s %s" % [half.cushion, half.backrest])
	assert_near(merged(half).get_center().z, merged(Seats.boxes(s, 0.45, 0.05, 0.0)).get_center().z, 0.02, "turned about its middle")


# What the turned seat stands in is a clash; what it only sweeps through on the way is reported as such, with the angle.
func test_clashes_at_the_angle_and_on_the_way() -> void:
	var s := seat()
	var px := Seats.pivot_x(s)
	var at_end := {"block": AABB(Vector3(px + 0.1, 0.1, 0.3), Vector3(0.2, 0.3, 0.3))}
	var got := Seats.problems(s, 0.45, 0.0, 180.0, at_end, HALF)
	assert_true(got.size() == 1 and got[0].begins_with("passenger seat / block"), str(got))
	var probe: AABB = Seats.boxes(s, 0.45, 0.0, 90.0).backrest
	var on_way := {"post": AABB(Vector3(probe.get_center().x - 0.02, 0.6, probe.get_center().z), Vector3(0.04, 0.3, 0.04))}
	var way := Seats.problems(s, 0.45, 0.0, 180.0, on_way, HALF)
	assert_true(way.size() == 1 and way[0].begins_with("passenger seat hits post turning, from"), str(way))
	assert_true(Seats.problems(s, 0.45, 0.0, 0.0, on_way, HALF).is_empty(), "facing forward it misses the post")
	assert_true(Seats.problems(s, 0.45, 0.0, 0.0, {}, 0.6).any(func(t: String) -> bool: return t.contains("through the cab door")), "a narrow cab")


# Sliding the seat forward on its rails takes the turning backrest away from the pillar behind it; the status names the
# least slide that clears every clash at the chosen angle.
func test_sliding_forward_clears_the_pillar() -> void:
	var s := seat()
	var pillar := {"B-pillar": AABB(Vector3(-0.12, 0, 0.73), Vector3(0.12, 1.5, 0.12))}
	assert_true(not Seats.problems(s, 0.45, 0.0, 180.0, pillar, HALF).is_empty(), "rearmost, the turn hits the pillar")
	var clear := Seats.clear_from(s, 0.45, 0.0, 180.0, pillar, HALF)
	assert_true(clear > 0.0 and clear <= Seats.SLIDE_MAX, "a slide clears it: %s" % clear)
	assert_true(Seats.problems(s, 0.45, 0.0, 180.0, pillar, HALF, clear).is_empty(), "clear at %s" % clear)
	assert_true(not Seats.problems(s, 0.45, 0.0, 180.0, pillar, HALF, clear - Seats.SLIDE_STEP).is_empty(), "not a step less")
	assert_near((Seats.boxes(s, 0.45, 0.0, 0.0, 0.1).cushion.position.x - Seats.boxes(s, 0.45, 0.0, 0.0).cushion.position.x), -0.1, 1e-6, "forward is -x")
	assert_true(Seats.clear_from(s, 0.45, 0.0, 180.0, {"wall": AABB(Vector3(-2, 0, 0), Vector3(4, 2, 2))}, HALF) < 0.0, "nothing clears a wall")


# The heater sits on the floor right behind the seat's rearmost position; turning, the seat base's rear corners sweep
# into it, sliding forward takes them clear, and the report names the part, the angle and the slide.
func test_webasto_behind_the_seat() -> void:
	var s := seat()
	var v := Settings.new(Seats.schema(), "").values
	var box := Seats.webasto(s, 0.45, v)
	assert_near(box.position.x, s.backrest_bottom_x, 1e-6, "right behind the seat")
	assert_near(box.position.y, 0.0, 1e-6, "on the floor")
	assert_near(box.get_center().z, 0.45, 1e-6, "behind its middle")
	assert_true(box.size.is_equal_approx(Vector3(0.12, 0.118, 0.31)), "Air Top 2000 STC, long side across: %s" % box.size)
	var hit := Seats.first_hit(s, 0.45, 0.0, 180.0, box, 0.0)
	assert_true(hit.part == "seat base" and hit.angle > 0.0 and hit.angle < 45.0, str(hit))
	var c := Seats.clear_from(s, 0.45, 0.0, 180.0, {"Webasto": box}, HALF)
	assert_true(c > 0.0, "a slide clears it: %s" % c)
	assert_true(Seats.first_hit(s, 0.45, 0.0, 180.0, box, c).is_empty(), "nothing hit at %s" % c)
