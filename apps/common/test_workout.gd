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
		[done.merged({"completed": "0"}, true), 0.0, "workout stopped · Quick ten · 9:41 · 85 kcal"],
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


# A game that ends mid-step (a tree felled, a siege lost) starts again once its result has shown; a rhythm game starts no
# new song in a step's last minute (the step ends with the song, or the break comes early).
func test_a_finished_game_replays_during_work() -> void:
	var cases := [
		[120.0, 1.0, false, false],
		[120.0, Workout.RESULT_SHOW, false, true],
		[20.0, Workout.RESULT_SHOW, false, true],
		[120.0, Workout.RESULT_SHOW, true, true],
		[Workout.LAST_SONG - 1, Workout.RESULT_SHOW, true, false],
	]
	for t in cases:
		assert_true(Workout.replay(t[0], t[1], t[2]) == t[3], "%s" % [t])


# During a circuit the wrist counts the whole circuit so far, not the step: kcal and time pick up where the logged
# steps left off.
func test_the_wrist_counts_the_circuit_so_far() -> void:
	var c := {"phase": "work", "left": 84.0, "step": "2", "steps": "3", "kcal_done": "30.4", "s_done": "400"}
	assert_true(Workout.wrist("moderate", 12.2, 180.0, {}, 0.0) == "moderate  12 kcal  3:00", Workout.wrist("moderate", 12.2, 180.0, {}, 0.0))
	assert_true(Workout.wrist("moderate", 12.2, 180.0, c, 0.0) == "moderate  43 kcal  9:40\nstep 2/3 · 1:24 left",
			Workout.wrist("moderate", 12.2, 180.0, c, 0.0))


# A finished circuit's card: its name, time and kcal, a line a step, the week against the goal, and the way home.
func test_the_end_card_sums_up_each_step() -> void:
	var per := JSON.stringify([{"app": "slash", "duration_s": 190, "kcal": 14.4}, {"app": "woodcut", "duration_s": 185, "kcal": 11.6}])
	var c := {"phase": "done", "name": "Quick ten", "duration": "581", "kcal": "38", "completed": "1", "per": per}
	var text := Workout.card_text(c, 20.0, "this week: 92 of 150 active min")
	assert_true(text == "Quick ten done\n9:41 · 38 kcal\nslash  3:10 · 14 kcal\nwoodcut  3:05 · 12 kcal\nthis week: 92 of 150 active min\nback to the moor in 0:20 · both triggers: now",
			text)


# The week comes from the hub (tools/hub.py /week); without one there's no line.
func test_week_line() -> void:
	assert_true(Workout.week_line({"minutes": 91.6, "goal": 150}) == "this week: 92 of 150 active min", Workout.week_line({"minutes": 91.6, "goal": 150}))
	assert_true(Workout.week_line({}) == "", "no hub")


# Test instances (run.sh) get VR_HUB_URL empty: no hub, so their HUD can't drive the headset through the live one.
func test_hub_url_comes_from_the_environment() -> void:
	var cases := [["", ""], ["http://127.0.0.1:8177", "http://127.0.0.1:8177"]]
	for c in cases:
		OS.set_environment("VR_HUB_URL", c[0])
		assert_true(Hud.hub_url() == c[1], "VR_HUB_URL=%s: %s" % [c[0], Hud.hub_url()])
	OS.unset_environment("VR_HUB_URL")
	assert_true(Hud.hub_url() == "http://127.0.0.1:8080", "unset: the live hub")
