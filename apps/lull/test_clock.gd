extends Testing

const DT := 1.0 / 90.0


func settled(c: LullClock, head_speed: float, hand_speed := 0.0, seconds := 3.0, throwing := false) -> float:
	for i in int(seconds / DT):
		c.update(DT, head_speed, hand_speed, throwing)
	return c.scale


func test_still_is_near_frozen_and_fast_is_real_time() -> void:
	for c in [[0.0, 0.0, 0.05], [0.02, 0.0, 0.05], [1.5, 0.0, 1.0], [5.0, 0.0, 1.0], [0.0, 5.0, 1.0]]:
		var clock := LullClock.new()
		clock.min_scale = 0.05
		assert_near(settled(clock, c[0], c[1]), c[2], 1e-3, "head %s hand %s" % [c[0], c[1]])


func test_scale_follows_the_curve_between_deadzone_and_full_speed() -> void:
	# gamma 1 is linear from the deadzone edge to full speed; gamma 2 is lower in between.
	for c in [[1.0, 0.775, 0.5], [2.0, 0.775, 0.25]]:
		var clock := LullClock.new()
		clock.min_scale = 0.0
		clock.deadzone = 0.05
		clock.full_speed = 1.5
		clock.gamma = c[0]
		assert_near(clock.target(c[1]), c[2], 1e-4, "gamma %s" % c[0])


func test_hands_count_at_their_weight() -> void:
	var clock := LullClock.new()
	clock.hand_weight = 0.5
	assert_near(clock.speed(0.1, 2.0), 1.0, 1e-6, "hand dominates at half weight")
	assert_near(clock.speed(0.8, 1.0), 0.8, 1e-6, "head dominates")


func test_speeding_up_is_quicker_than_slowing_down() -> void:
	var clock := LullClock.new()
	clock.rise_s = 0.05
	clock.fall_s = 0.3
	settled(clock, 0.0)
	var up := settled(clock, 3.0, 0.0, 0.1)
	var down := 1.0 - settled(clock, 0.0, 0.0, 0.1)
	assert_true(up > 0.8 and down < 0.4, "up %s down %s" % [up, down])


func test_a_throw_in_flight_holds_the_clock_at_its_floor() -> void:
	# throw_floor, throwing, head speed, settled scale
	for c in [[0.3, true, 0.0, 0.3], [0.3, false, 0.0, 0.05], [0.0, true, 0.0, 0.05], [0.3, true, 5.0, 1.0]]:
		var clock := LullClock.new()
		clock.min_scale = 0.05
		clock.throw_floor = c[0]
		assert_near(settled(clock, c[2], 0.0, 3.0, c[1]), c[3], 1e-3, "floor %s throwing %s head %s" % [c[0], c[1], c[2]])
