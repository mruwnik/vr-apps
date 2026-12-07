extends Testing


func test_a_stuck_file_fails_and_the_run_still_finishes() -> void:
	var out := []
	var args := ["--headless", "--xr-mode", "off", "--path", ProjectSettings.globalize_path("res://"), "-s", "res://common/test_runner.gd", "--", "--timeout=3", "res://common/testdata/stuck.gd"]
	var code := OS.execute(OS.get_executable_path(), args, out, true)
	var text: String = out[0]
	assert_true(code == 1, "exit code %d" % code)
	assert_true("PASS stuck.gd::test_a_passes" in text, text)
	assert_true("FAIL common/testdata/stuck.gd: timed out" in text, text)
	assert_true("WARNING: skipping test_helper_takes" in text, text)
	assert_true("2 tests, 1 failed" in text, text)


# Tests never touch the wearer's data: the runner gives its test processes their own user:// (XDG_DATA_HOME), and
# removes it after the run.
func test_tests_run_with_their_own_user_dir() -> void:
	var live := OS.get_environment("HOME").path_join(".local/share")
	assert_true(not OS.get_user_data_dir().begins_with(live), "user:// is %s" % OS.get_user_data_dir())
