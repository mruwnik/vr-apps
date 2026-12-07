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


# The rig's brightness works whatever the app's scene says about adjustments (pads and drums had them off: a no-op).
func test_brightness_reaches_every_apps_environment() -> void:
	for dir in DirAccess.get_directories_at("res://"):
		var path := "res://%s/%s.tscn" % [dir, dir]
		if not FileAccess.file_exists(path):
			continue
		var state := (load(path) as PackedScene).get_state()
		var env: Environment = null
		for i in state.get_node_count():
			for p in state.get_node_property_count(i):
				if state.get_node_property_name(i, p) == "environment" and state.get_node_property_value(i, p) is Environment:
					env = (state.get_node_property_value(i, p) as Environment).duplicate()
		assert_true(env != null, "%s: no environment on the rig" % path)
		var rig: Node3D = preload("res://common/rig.tscn").instantiate()
		rig.environment = env
		rig.brightness = 0.36
		rig.apply_brightness()
		assert_true(env.adjustment_enabled and is_equal_approx(env.adjustment_brightness, 0.36), "%s: brightness not applied" % path)
		rig.free()
