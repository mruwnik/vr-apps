extends Testing

const DATA := {"beats": [1.0, 1.5, 2.0, 2.5], "downbeats": [1.0], "onsets": [], "energy": [], "bpm": 120.0, "offset": 1.0, "duration": 4.0}


func song() -> Music:
	var m := Music.new()
	m.load_data(DATA)
	return m


func test_next_beat_is_strictly_after() -> void:
	var m := song()
	assert_near(m.next_beat(0.0), 1.0, 1e-9, "before the first")
	assert_near(m.next_beat(1.0), 1.5, 1e-9, "on a beat")
	assert_near(m.next_beat(1.7), 2.0, 1e-9, "between")
	assert_near(m.next_beat(2.5), -1.0, 1e-9, "after the last")


func test_phase_runs_zero_to_one_between_beats() -> void:
	var m := song()
	assert_near(m.phase_at(1.5), 0.0, 1e-9, "on a beat")
	assert_near(m.phase_at(1.625), 0.25, 1e-9, "quarter")
	assert_near(m.phase_at(0.2), 0.0, 1e-9, "before the song's first beat")


func test_beat_signal_fires_once_per_beat() -> void:
	var m := song()
	var seen: Array[int] = []
	m.beat.connect(func(i: int) -> void: seen.append(i))
	m.emit_until(1.6)
	m.emit_until(1.6)
	m.emit_until(2.6)
	assert_true(seen == [0, 1, 2, 3], "got %s" % [seen])
