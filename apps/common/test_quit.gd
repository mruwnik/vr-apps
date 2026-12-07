extends Testing

const RigScript := preload("res://common/rig.gd")


class Saver extends Node:
	var log: Array

	func _notification(what: int) -> void:
		if what == NOTIFICATION_WM_CLOSE_REQUEST:
			log.append("saved")


# A switch ends the app without Godot's own teardown (it can abort and dump core for seconds), so nodes that save on
# exit hear about it before the process ends.
func test_shut_down_runs_exit_handlers_before_ending() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var log := []
	var scene := Saver.new()
	scene.log = log
	tree.root.add_child(scene)
	RigScript.shut_down(tree, func() -> void: log.append("ended"))
	assert_true(log == ["saved", "ended"], "order: %s" % [log])
	scene.free()
