extends SceneTree

# A runtime error aborts the test function before any assert can fail, so errors are caught here.
class Errors extends Logger:
	var seen: Array[String] = []
	var mutex := Mutex.new()

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, _backtrace: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_WARNING:
			return
		mutex.lock()
		seen.append("%s (%s:%d %s)" % [rationale if rationale else code, file.get_file(), line, function])
		mutex.unlock()


const TIMEOUT_S := 120.0


# Each file runs in its own process, so a hang or crash fails that file instead of stalling the suite.
# `-- [--timeout=S] [paths...]` runs the given files instead of every test_*.gd.
func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() == 2 and args[0] == "--child":
		quit(1 if run_file(args[1]) > 0 else 0)
		return
	var timeout := TIMEOUT_S
	var paths: Array[String] = []
	for a in args:
		if a.begins_with("--timeout="):
			timeout = float(a.trim_prefix("--timeout="))
			continue
		paths.append(a)
	if paths.is_empty():
		paths = find_tests("res://")
	# Test processes get their own user:// (settings, logs, workouts.jsonl), never the wearer's; gone after the run.
	var data := ProjectSettings.globalize_path("res://").path_join("../.testdata/tests-%d" % OS.get_process_id()).simplify_path()
	DirAccess.make_dir_recursive_absolute(data)
	OS.set_environment("XDG_DATA_HOME", data)
	var total := 0
	var failed := 0
	for path in paths:
		var counts := run_child(path, timeout)
		total += counts[0]
		failed += counts[1]
	print("%d tests, %d failed" % [total, failed])
	OS.execute("rm", ["-rf", data])
	quit(1 if failed > 0 else 0)


func run_child(path: String, timeout: float) -> Array[int]:
	var child := OS.execute_with_pipe(OS.get_executable_path(), child_args(path), false)
	var counts: Array[int] = [0, 0]
	var partial := [""]
	var deadline := Time.get_ticks_msec() + int(timeout * 1000.0)
	while OS.is_process_running(child.pid) and Time.get_ticks_msec() < deadline:
		relay(child, partial, counts)
		OS.delay_msec(10)
	var hung := OS.is_process_running(child.pid)
	if hung:
		OS.kill(child.pid)
	relay(child, partial, counts)
	var why := "timed out after %ss" % timeout if hung else "exited with code %d" % OS.get_process_exit_code(child.pid)
	if hung or (counts[1] == 0 and OS.get_process_exit_code(child.pid) != 0):
		print("FAIL %s: %s" % [path.trim_prefix("res://"), why])
		counts[0] += 1
		counts[1] += 1
	return counts


# get_cmdline_args() drops engine flags such as --headless, so they are spelled out.
func child_args(path: String) -> PackedStringArray:
	return ["--headless", "--xr-mode", "off", "--path", ProjectSettings.globalize_path("res://"), "-s", "res://common/test_runner.gd", "--", "--child", path]


func relay(child: Dictionary, partial: Array, counts: Array[int]) -> void:
	var err: PackedByteArray = child.stderr.get_buffer(1 << 16)
	if not err.is_empty():
		printerr(err.get_string_from_utf8().trim_suffix("\n"))
	var lines: PackedStringArray = (partial[0] + child.stdio.get_buffer(1 << 16).get_string_from_utf8()).split("\n")
	partial[0] = lines[-1]
	for line in lines.slice(0, -1):
		print(line)
		if line.begins_with("PASS ") or line.begins_with("FAIL "):
			counts[0] += 1
		if line.begins_with("FAIL "):
			counts[1] += 1


func run_file(path: String) -> int:
	var errors := Errors.new()
	OS.add_logger(errors)
	var script: GDScript = load(path)
	if script == null or not script.can_instantiate():
		print("FAIL %s: script does not load" % path.trim_prefix("res://"))
		return 1
	var failed := 0
	var suite = script.new()
	for name in test_names(suite):
		suite.fails.clear()
		errors.seen.clear()
		suite.call(name)
		suite.fails.append_array(errors.seen)
		if suite.fails.is_empty():
			print("PASS %s::%s" % [path.get_file(), name])
			continue
		failed += 1
		print("FAIL %s::%s: %s" % [path.get_file(), name, "; ".join(suite.fails)])
	return failed


func find_tests(dir: String) -> Array[String]:
	var found: Array[String] = []
	for sub in DirAccess.get_directories_at(dir):
		if sub.begins_with("."):
			continue
		found.append_array(find_tests(dir.path_join(sub)))
	for file in DirAccess.get_files_at(dir):
		if file.begins_with("test_") and file.ends_with(".gd") and file != "test_runner.gd":
			found.append(dir.path_join(file))
	return found


func test_names(suite: Object) -> Array[String]:
	var names: Array[String] = []
	for m in suite.get_method_list():
		if not m.name.begins_with("test_"):
			continue
		# Calling a test_ helper that takes arguments would abort the whole runner.
		if not m.args.is_empty():
			printerr("WARNING: skipping %s: test_ methods must take no arguments" % m.name)
			continue
		names.append(m.name)
	names.sort()
	return names
