extends Testing

# Most tests load only the scripts they exercise, so a parse error in an app's own script (its main scene's, its cues)
# passed the suite while the app could not start. This loads every script and every app's main scene, without
# instantiating them (no XR or rendering side effects); the runner's logger adds any error raised while loading.


func test_every_script_loads() -> void:
	for path in files("res://", ".gd"):
		var script: GDScript = load(path)
		assert_true(script != null and script.can_instantiate(), "%s does not load" % path)


func test_every_app_scene_loads() -> void:
	for dir in DirAccess.get_directories_at("res://"):
		var path := "res://%s/%s.tscn" % [dir, dir]
		if not FileAccess.file_exists(path):
			continue
		var scene: PackedScene = load(path)
		assert_true(scene != null and scene.can_instantiate(), "%s does not load" % path)


static func files(dir: String, ext: String) -> Array[String]:
	var found: Array[String] = []
	for sub in DirAccess.get_directories_at(dir):
		if not sub.begins_with("."):
			found.append_array(files(dir.path_join(sub), ext))
	for file in DirAccess.get_files_at(dir):
		if file.ends_with(ext):
			found.append(dir.path_join(file))
	return found
