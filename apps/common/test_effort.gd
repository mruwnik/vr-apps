extends Testing

const DT := Effort.SAMPLE
const HEAD := Vector3(0, 1.7, 0)
const LEFT := Vector3(-0.25, 1.1, -0.2)
const RIGHT := Vector3(0.25, 1.1, -0.2)


# Feeds `seconds` of poses from pose(t) -> [head, left, right] and returns the model.
func run(seconds: float, pose: Callable) -> Effort:
	var e := Effort.new()
	for i in int(seconds / DT):
		var p: Array = pose.call(i * DT)
		e.sample(DT, p[0], {"left": p[1], "right": p[2]})
	return e


func test_standing_still_is_idle() -> void:
	var noise := RandomNumberGenerator.new()
	noise.seed = 1
	var jitter := func() -> Vector3: return Vector3(noise.randf_range(-1, 1), noise.randf_range(-1, 1), noise.randf_range(-1, 1)) * 0.003
	var e := run(60, func(_t: float) -> Array: return [HEAD + jitter.call(), LEFT + jitter.call(), RIGHT + jitter.call()])
	assert_near(e.met, Effort.REST, 0.1, "still, with 3 mm tracking jitter")
	assert_true(Effort.zone(e.met) == "idle", "zone %s" % Effort.zone(e.met))
	assert_near(e.summary().active_kcal, 0.0, 0.2, "idle burns no active kcal")
	assert_near(e.kcal, Effort.REST * 3.5 * 75.0 / 200.0, 0.2, "one minute at rest, 75 kg (ACSM: kcal/min = MET x 3.5 x kg / 200)")


# Alternating straight punches, 0.5 m out and back, each hand twice a second: about sparring (Compendium 7.8 MET).
func test_fast_punching_is_vigorous() -> void:
	var punch := func(t: float, phase: float) -> Vector3: return Vector3(0, 0.3, -0.5 * absf(sin(TAU * t + phase)))
	var e := run(60, func(t: float) -> Array: return [HEAD, LEFT + punch.call(t, 0.0), RIGHT + punch.call(t, PI / 2)])
	assert_true(e.met > 6.0 and e.met < 8.0, "punching %.1f MET" % e.met)
	assert_true(Effort.zone(e.met) == "vigorous", "zone %s" % Effort.zone(e.met))
	assert_true(e.peak >= e.met, "peak at least the current")


# Full squats (the head drops 0.5 m) every 2 s, hands riding along with the head: vigorous calisthenics (Compendium 8.0).
func test_squats_are_vigorous() -> void:
	var e := run(60, func(t: float) -> Array:
		var down := Vector3(0, -0.25 * (1 - cos(PI * t)), 0)
		return [HEAD + down, LEFT + down, RIGHT + down])
	assert_true(e.met > 6.0 and e.met < 10.0, "squats %.1f MET" % e.met)


# Walking 1 m/s back and forth with a 4.5 cm head bob at 2 Hz: Compendium walking 2.0-2.5 mph is 2.8-3.0 MET.
func test_walking_is_moderate_and_bob_is_not_squatting() -> void:
	var e := run(60, func(t: float) -> Array:
		var at := Vector3(absf(fposmod(t, 4.0) - 2.0) - 1.0, 0.0225 * sin(TAU * 2 * t), 0)
		return [HEAD + at, LEFT + at, RIGHT + at])
	assert_true(e.met > 2.5 and e.met < 4.5, "walking %.1f MET" % e.met)


# An app that knows better (a rowing machine's power) overrides the motion estimate; the motion estimate is still kept,
# so an app can blend the two (motion_met).
func test_app_hint_replaces_the_motion_estimate() -> void:
	var e := Effort.new()
	for i in int(60 / DT):
		var t := i * DT
		e.sample(DT, HEAD, {"left": LEFT + Vector3(0, 0, -0.5 * absf(sin(TAU * t))), "right": RIGHT}, 7.0)
	assert_near(e.met, 7.0, 0.1, "hinted")
	assert_near(e.kcal, 7.0 * 3.5 * 75.0 / 200.0, 0.3, "kcal follows the hint")
	assert_true(e.motion_met > 3.5 and e.motion_met < 5.0, "one arm punching underneath: %.1f" % e.motion_met)


# A wand losing tracking and reappearing elsewhere is no motion.
func test_untracked_hands_do_not_count() -> void:
	var e := Effort.new()
	for i in 600:
		var hands := {"left": LEFT + Vector3(0, 0, -0.5 * (i % 20 / 10)), "right": RIGHT} if i % 10 == 0 else {"right": RIGHT}
		e.sample(DT, HEAD, hands)
	assert_near(e.met, Effort.REST, 0.1, "a hand seen every second, at a new place each time")


func test_summary_has_the_log_fields() -> void:
	var e := run(120, func(t: float) -> Array: return [HEAD, LEFT + Vector3(0, 0, -0.5 * absf(sin(TAU * t))), RIGHT])
	var s := e.summary()
	for key in ["duration_s", "active_s", "kcal", "avg_met", "peak_met", "zones"]:
		assert_true(s.has(key), "summary has " + key)
	assert_near(s.duration_s, 120, 0.5, "duration")
	assert_near(s.avg_met, s.kcal / (3.5 * 75.0 / 200.0) / 2.0, 0.05, "average MET is the kcal-weighted one")
	assert_true(s.active_s > 100, "active %s" % s.active_s)


# Arm-only work is capped near sparring (7.8): however fast the hands (a puppet chopping 70 times a minute), the arms
# alone never read like running. Compendium wood chopping runs about 4.5 (moderate) to 8 (hard).
func test_arm_work_alone_is_capped() -> void:
	var swing := func(t: float) -> Vector3: return Vector3(0, 0.8 * absf(sin(PI * 2.4 * t)), -0.3 * absf(sin(PI * 2.4 * t)))
	var e := run(60, func(t: float) -> Array: return [HEAD, LEFT + swing.call(t), RIGHT + swing.call(t)])
	assert_true(e.met <= Effort.REST + Effort.ARM_MAX + 0.01, "chopping fast %.1f MET" % e.met)
	assert_true(e.met > 6.0, "still vigorous: %.1f" % e.met)


# Guideline active minutes are moderate and up (>= 3 MET): easy arm waving is light, logged but not active.
func test_light_work_is_not_active_minutes() -> void:
	var wave := func(t: float) -> Vector3: return Vector3(0.1 * sin(TAU * 0.5 * t), 0, 0)
	var e := run(120, func(t: float) -> Array: return [HEAD, LEFT + wave.call(t), RIGHT + wave.call(t)])
	var s := e.summary()
	assert_true(Effort.zone(e.met) == "light", "waving %.1f MET" % e.met)
	assert_near(s.active_s, 0.0, 0.5, "no active minutes")
	assert_true(s.light_s > 100, "light %s" % s.light_s)


# The puppet's tremor: Ornstein-Uhlenbeck position noise per limb (puppet.gd wobble), stepped at 90 Hz.
class Tremor:
	var rng := RandomNumberGenerator.new()
	var state := {}
	var rms_m: float

	func _init(p_rms_m: float, seed_: int) -> void:
		rms_m = p_rms_m
		rng.seed = seed_

	# Advances every limb by `dt` and returns limb -> offset.
	func step(dt: float) -> Dictionary:
		for k in ["head", "left", "right"]:
			var n: Vector3 = state.get(k, Vector3.ZERO)
			for i in 9:
				var h := dt / 9.0
				n += -n * h / 0.2 + Vector3(rng.randfn(), rng.randfn(), rng.randfn()) * rms_m / sqrt(3.0) * sqrt(2.0 * h / 0.2)
			state[k] = n
		return state


func shaky(seconds: float, rms_m: float, pose: Callable) -> Effort:
	var tremor := Tremor.new(rms_m, 7)
	return run(seconds, func(t: float) -> Array:
		var n := tremor.step(DT)
		var p: Array = pose.call(t)
		return [p[0] + n.head, p[1] + n.left, p[2] + n.right])


# A shaky player standing still (the puppet at pos=30: 3 cm RMS on head and both wands) is not exercising.
func test_tremor_alone_is_idle() -> void:
	var e := shaky(120, 0.03, func(_t: float) -> Array: return [HEAD, LEFT, RIGHT])
	assert_true(e.summary().avg_met < 1.6, "3 cm tremor, standing still: %.2f MET" % e.summary().avg_met)
	assert_near(e.summary().active_s, 0.0, 0.5, "no active minutes")


# A clean, slow, big swing (0.6 m up and down once a second) outscores a shaky small wiggle (5 cm at 3 Hz).
func test_a_clean_big_swing_beats_a_noisy_small_wiggle() -> void:
	var big := func(t: float) -> Vector3: return Vector3(0, 0.3 * (1 - cos(TAU * t)), 0)
	var small := func(t: float) -> Vector3: return Vector3(0, 0.025 * sin(TAU * 3 * t), 0)
	var clean := run(60, func(t: float) -> Array: return [HEAD, LEFT + big.call(t), RIGHT + big.call(t)])
	var noisy := shaky(60, 0.03, func(t: float) -> Array: return [HEAD, LEFT + small.call(t), RIGHT + small.call(t)])
	assert_true(clean.summary().avg_met > noisy.summary().avg_met + 1.5,
			"clean swing %.2f vs noisy wiggle %.2f" % [clean.summary().avg_met, noisy.summary().avg_met])
	assert_true(clean.summary().avg_met > 4.0, "clean swing %.2f" % clean.summary().avg_met)


# Weaving: the head dodges 0.3 m to a side and back every 2 s. Sideways travel counts like walking it (WALK per m/s, the
# slack lost at each turn), about what moving the body's mass sideways costs: light, not idle.
func test_lateral_dodges_count_as_sideways_travel() -> void:
	var e := run(60, func(t: float) -> Array:
		var d := Vector3(0.3 * sin(TAU * t / 2.0), 0, 0)
		return [HEAD + d, LEFT + d, RIGHT + d])
	assert_true(e.parts.walk > 0.7 and e.met > 1.9 and e.met < 2.6, "weaving %.2f MET (walk %.2f)" % [e.met, e.parts.walk])


# Holding a crouch is leg work motion can't see (the head is still). Only an app that knows the wearer's standing height
# can tell a held crouch from sitting down: it adds crouch_hold to motion_met in its hint.
func test_a_held_crouch_costs_by_its_depth() -> void:
	var cases := [[0.0, 0.0], [Effort.CROUCH_FREE, 0.0], [0.3, 1.5], [Effort.CROUCH_FULL, Effort.CROUCH_MET], [0.9, Effort.CROUCH_MET]]
	for c in cases:
		assert_near(Effort.crouch_hold(c[0]), c[1], 0.1, "%.2f m down" % c[0])
