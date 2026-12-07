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
