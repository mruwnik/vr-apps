extends Testing

var dir := "user://test_workout_%d/" % OS.get_process_id()


func fresh() -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + f)


func test_sessions_append_and_read_back() -> void:
	fresh()
	var log_path := dir + "workouts.jsonl"
	Workout.append(log_path, {"app": "siege", "kcal": 41.5})
	Workout.append(log_path, {"app": "woodcut", "kcal": 60.0})
	var back := Workout.read(log_path)
	assert_true(back.size() == 2, "two sessions: %s" % [back])
	assert_true(back[0].app == "siege" and back[1].app == "woodcut", "in order")
	assert_near(back[1].kcal, 60.0, 1e-6, "values survive")
	assert_true(Workout.read(dir + "none.jsonl").is_empty(), "no log yet: no sessions")


# An app that died without logging its session left a checkpoint; the next app logs it, unless its writer still runs.
func test_a_dead_apps_checkpoint_is_logged_once() -> void:
	fresh()
	var log_path := dir + "workouts.jsonl"
	var current := dir + "current.json"
	var store := func(pid: int) -> void:
		FileAccess.open(current, FileAccess.WRITE).store_string(JSON.stringify({"pid": pid, "session": {"app": "lull"}}))
	store.call(OS.get_process_id())
	Workout.recover(current, log_path)
	assert_true(Workout.read(log_path).is_empty(), "a running app's checkpoint stays")
	store.call(999999999)
	Workout.recover(current, log_path)
	Workout.recover(current, log_path)
	assert_true(Workout.read(log_path).size() == 1 and Workout.read(log_path)[0].app == "lull", "logged once")
	assert_true(not FileAccess.file_exists(current), "checkpoint gone")


# The hub pushes the circuit's state every second; the app counts down in between and shows nothing once pushes stop.
func test_circuit_banner() -> void:
	var c := {"app": "siege", "next": "woodcut", "phase": "work", "left": 95.0, "step": "2", "steps": "3"}
	var done := {"phase": "done", "name": "Quick ten", "duration": "581", "kcal": "85", "completed": "1"}
	var cases := [
		[c, 0.0, ""],
		[c.merged({"left": 27.0}, true), 2.0, "next: woodcut in 0:25"],
		[c.merged({"phase": "rest", "left": 30.0}, true), 5.0, "break 0:25 · next: woodcut"],
		[c.merged({"left": 25.0, "next": ""}, true), 0.0, "last step: 0:25 left"],
		[c.merged({"left": 25.0}, true), Workout.STALE + 1, ""],
		[done, 20.0, "Quick ten done · 9:41 · 85 kcal"],
		[done.merged({"completed": "0"}, true), 0.0, "Quick ten stopped · 9:41 · 85 kcal"],
		[done, Workout.DONE_SHOW + 1, ""],
	]
	for t in cases:
		assert_true(Workout.banner(t[0], t[1]) == t[2], "%s after %s s: '%s'" % [t[0], t[1], Workout.banner(t[0], t[1])])


# The wrist's circuit line: the step and time left while working, the break and what's next while resting.
func test_circuit_line() -> void:
	var c := {"app": "siege", "next": "woodcut", "phase": "work", "left": 84.0, "step": "2", "steps": "3"}
	assert_true(Workout.circuit_line(c, 0.0) == "step 2/3 · 1:24 left", Workout.circuit_line(c, 0.0))
	assert_true(Workout.circuit_line(c.merged({"phase": "rest", "left": 10.0}, true), 0.0) == "break 0:10 → woodcut",
			Workout.circuit_line(c.merged({"phase": "rest", "left": 10.0}, true), 0.0))
	assert_true(Workout.circuit_line(c, Workout.STALE + 1) == "", "stale")


# The weekly goal counts guideline-active minutes (moderate and up) over the last 7 days, circuit summaries aside; the
# streak is the run of days with any active minute, ending today or yesterday.
func test_week_progress_and_streak() -> void:
	var log := [
		{"start": "2026-11-29T10:00:00", "active_s": 1200.0},
		{"start": "2026-12-03T10:00:00", "active_s": 600.0},
		{"start": "2026-12-05T10:00:00", "active_s": 900.0},
		{"start": "2026-12-06T09:00:00", "active_s": 300.0},
		{"start": "2026-12-06T18:00:00", "active_s": 0.0, "light_s": 400.0},
		{"type": "circuit", "start": "2026-12-06T09:00:00", "active_s": 300.0},
	]
	var w := Workout.week(log, "2026-12-07", 0.0)
	assert_near(w.minutes, 30.0, 0.01, "Dec 1-7: 10 + 15 + 5")
	assert_true(w.goal == 150, "goal")
	assert_true(w.streak == 2, "5th and 6th, today not yet: %s" % w.streak)
	var today := Workout.week(log, "2026-12-07", 120.0)
	assert_near(today.minutes, 32.0, 0.01, "today's live session counts")
	assert_true(today.streak == 3, "today counts once it has an active minute: %s" % today.streak)
	assert_near(today.today, 2.0, 0.01, "today's minutes")


# Test instances (run.sh) get VR_HUB_URL empty: no hub, so their HUD can't drive the headset through the live one.
func test_hub_url_comes_from_the_environment() -> void:
	var cases := [["", ""], ["http://127.0.0.1:8177", "http://127.0.0.1:8177"]]
	for c in cases:
		OS.set_environment("VR_HUB_URL", c[0])
		assert_true(Hud.hub_url() == c[1], "VR_HUB_URL=%s: %s" % [c[0], Hud.hub_url()])
	OS.unset_environment("VR_HUB_URL")
	assert_true(Hud.hub_url() == "http://127.0.0.1:8080", "unset: the live hub")
