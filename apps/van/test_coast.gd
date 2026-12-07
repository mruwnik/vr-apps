extends Testing

const DT := 1.0 / 90


static func run(q: float, v: float, spec: Dictionary, accel: Callable, seconds: float) -> Dictionary:
	var s := {"q": q, "v": v, "events": []}
	for i in int(seconds / DT):
		var r := Coast.step(s.q, s.v, DT, accel.call(s.q), spec)
		s.q = r.q
		s.v = r.v
		if r.event:
			s.events.append(r.event)
		if r.rest:
			break
	return s


# The release speed is the slope of the last WINDOW of samples: a steady swing reads true, jitter reads as still.
func test_release_velocity_is_the_recent_slope() -> void:
	var steady := []
	for i in 30:
		steady.append(Vector2(i * DT, 0.5 if i < 15 else 0.5 + 2.0 * (i - 15) * DT))
	assert_near(Coast.velocity(steady), 2.0, 1e-3, "the last 0.1 s of a swing that started late")
	var shaky := []
	for i in 30:
		shaky.append(Vector2(i * DT, 1.0 + (0.004 if i % 2 else -0.004)))
	assert_true(absf(Coast.velocity(shaky)) < 0.1, "hand jitter: %s" % Coast.velocity(shaky))
	assert_near(Coast.velocity([Vector2(0, 1)]), 0.0, 1e-6, "one sample")


# Flung and let go, a door slides on with friction until it stops: v²/2f.
func test_a_flung_door_coasts_to_a_stop() -> void:
	var spec := {"lo": 0.0, "hi": 10.0, "friction": 2.0, "bounce": 0.2, "latch": [false, false], "settle": 0.1}
	var s := run(1.0, 2.0, spec, func(_q: float) -> float: return 0.0, 5.0)
	assert_near(s.q, 1.0 + 2.0 * 2.0 / (2 * 2.0), 0.03, "distance")
	assert_near(s.v, 0.0, 1e-6, "stopped")


# A hard fling into the open stop bounces back a little; into a latching end it catches dead.
func test_end_stops_bounce_and_latches_catch() -> void:
	var spec := {"lo": 0.0, "hi": 1.0, "friction": 0.5, "bounce": 0.3, "latch": [true, false], "settle": 0.1}
	var none := func(_q: float) -> float: return 0.0
	var opened := run(0.5, 3.0, spec, none, 3.0)
	assert_true(opened.events[0] == "bump", str(opened.events))
	assert_true(opened.q < 1.0 and opened.q > 0.0 and opened.v == 0.0, "bounced back off the open stop, then stopped short of the other: %s" % opened.q)
	var shut := run(0.5, -3.0, spec, none, 3.0)
	assert_true(shut.events == ["latch"] and shut.q == 0.0 and shut.v == 0.0, "latched shut: %s" % shut)
	var slow := run(0.98, 0.05, spec, none, 3.0)
	assert_true(slow.events.is_empty(), "creeping into the stop is no bump: %s" % slow)


# A lid's weight closes it unless it is open past vertical, where it leans on its stop.
func test_a_lid_falls_shut_unless_past_vertical() -> void:
	var spec := {"lo": 0.0, "hi": deg_to_rad(100), "friction": 0.5, "bounce": 0.15, "latch": [false, false], "settle": 0.5}
	var weight := func(q: float) -> float: return Coast.lid_weight(q, 0.46)
	assert_near(run(deg_to_rad(60), 0.0, spec, weight, 3.0).q, 0.0, 1e-6, "from 60 degrees it falls shut")
	assert_near(run(deg_to_rad(95), 0.0, spec, weight, 3.0).q, deg_to_rad(100), 1e-6, "past vertical it stays open")
	assert_near(run(deg_to_rad(30), 7.0, spec, weight, 3.0).q, deg_to_rad(100), 1e-6, "flung hard from 30 it goes over")
