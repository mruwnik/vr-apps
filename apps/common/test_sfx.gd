extends Testing


# Every cue is made in code, the same every time, short enough not to sit over the next beat, and never clipping.
func test_cues_are_deterministic_short_and_in_range() -> void:
	for cue: String in Sfx.CUES:
		var a := Sfx.samples(cue)
		var peak: float = Array(a).map(func(x: float) -> float: return absf(x)).max()
		assert_true(a == Sfx.samples(cue), "%s: the same each time" % cue)
		assert_true(a.size() > 0 and a.size() <= Sfx.RATE * 0.8, "%s: %d samples" % [cue, a.size()])
		assert_true(peak > 0.2 and peak <= 1.0, "%s: peak %s" % [cue, peak])
		assert_true(absf(a[a.size() - 1]) < 0.01, "%s ends without a click" % cue)


# The rising and falling chimes are told apart by pitch, not only by name.
func test_rest_chimes_rise_and_fall() -> void:
	assert_true(Sfx.PITCHES.up[0] < Sfx.PITCHES.up[-1] and Sfx.PITCHES.down[0] > Sfx.PITCHES.down[-1], "%s" % [Sfx.PITCHES])


# Volume 0 is off: nothing plays.
func test_volume_zero_is_silent() -> void:
	var sfx := Sfx.new()
	sfx.volume = 0.0
	assert_true(not sfx.play("tick"), "off")
	sfx.volume = 0.5
	assert_true(sfx.play("tick") and not sfx.play("no such cue"), "on, known cues only")
	assert_true(sfx.play("thud", Vector3.ZERO, 0.5) and not sfx.play("thud", Vector3.ZERO, 0.0), "a quieter impact; gain 0 is silent")
	sfx.free()
