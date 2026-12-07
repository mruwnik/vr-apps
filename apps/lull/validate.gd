extends SceneTree

# godot --headless --xr-mode off --path apps -s lull/validate.gd [-- levels/a.json ...]: the catalog and the given
# levels (default: all of them); prints every problem and exits 1 if there are any.

func _initialize() -> void:
	var files := Array(OS.get_cmdline_user_args()).map(func(f: String) -> String: return "res://lull/" + f)
	if files.is_empty():
		files = Array(DirAccess.get_files_at(LullApp.LEVEL_DIR)).map(func(f: String) -> String: return LullApp.LEVEL_DIR.path_join(f))
	var bad := 0
	for e in LullCatalog.validate(LullCatalog.shared()):
		print("data: ", e)
		bad += 1
	for f in files:
		var errs := LullLevel.validate(LullLevel.read(f), LullCatalog.shared())
		print("%s: %s" % [f, "ok" if errs.is_empty() else "%d problems" % errs.size()])
		for e in errs:
			print("  ", e)
		bad += errs.size()
	quit(1 if bad > 0 else 0)
