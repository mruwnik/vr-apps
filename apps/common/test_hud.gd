extends Testing

const PATH := "user://test_hud.json"
const SCHEMA := [
	{"key": "bed_length", "type": "float", "tab": "furniture", "group": "bed", "min": 0.1, "max": 3.0, "default": 1.4},
	{"key": "locker_length", "type": "float", "tab": "furniture", "group": "locker", "min": 0.1, "max": 3.0, "default": 1.0},
	{"key": "bed_on", "type": "bool", "tab": "furniture", "group": "bed", "default": true},
	{"key": "shelf_length", "type": "float", "tab": "furniture", "group": "shelf", "min": 0.1, "max": 3.0, "default": 0.5},
]


func test_slider_drag_changes_and_persists_settings() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))
	var settings := Settings.new(SCHEMA, PATH)
	var panel := HudPanel.new(settings, func(_k: String, _v: String) -> void: pass)
	panel.show_tab("furniture", 0)
	var s: HSlider = panel.find_child("s-bed_length", true, false)
	# A Range outside a tree doesn't signal by itself; the pointer's drag makes it emit these.
	s.value_changed.emit(2.0)
	s.value_changed.emit(2.25)
	assert_true(settings.values.bed_length == 1.4, "nothing written mid-drag")
	s.drag_ended.emit(true)
	assert_true(settings.values.bed_length == 2.25, "released value taken: %s" % settings.values.bed_length)
	assert_true(Settings.new(SCHEMA, PATH).values.bed_length == 2.25, "and persisted")
	settings.change({"bed_length": 0.5})
	assert_near(s.value, 0.5, 1e-6, "a change from the page moves the slider")
	panel.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))


# A tab of many groups lists them beside the selected group's settings, and remembers the selection per tab.
func test_picker_tab_lists_groups_beside_the_selected_one() -> void:
	var schema := ["bed", "bed", "locker", "locker", "shelf", "shelf", "sink", "sink", "seat"].map(func(g: String) -> Dictionary:
		return {"key": g + str(randi()), "type": "bool", "tab": "furniture", "group": g, "default": true})
	schema.append({"key": "speed", "type": "float", "min": 0.0, "max": 1.0, "default": 0.5})
	var panel := HudPanel.new(Settings.new(schema, ""), func(_k: String, _v: String) -> void: pass)
	panel.show_tab("furniture", 2)
	var listed := panel.list.get_children().map(func(b: Button) -> Array: return [b.text, b.button_pressed])
	assert_true(listed == [["bed", false], ["locker", false], ["shelf", true], ["sink", false], ["seat", false]], "all groups, shelf selected: %s" % [listed])
	assert_true(panel.body.get_children().filter(func(c: Node) -> bool: return c is CheckButton).size() == 2, "only shelf's two settings shown")
	panel.show_tab("settings")
	assert_true(not panel.list_scroll.visible, "a small tab has no list")
	panel.show_tab("furniture")
	assert_true(panel.group == 2, "the tab remembers its group")
	panel.free()


const APPS := [
	{"id": "moor", "name": "Moor", "summary": "a night walk", "description": "Walk the moor.", "screenshot": ""},
	{"id": "van", "name": "Van", "summary": "camper layout", "description": "Lay out the van.", "screenshot": ""},
]


func texts(n: Node) -> Array:
	return n.find_children("*", "", true, false).filter(func(c: Node) -> bool: return c is Label or c is Button).map(
			func(c: Control) -> String: return c.text)


# The apps tab lists the apps beside the selected one's description and a Start.
func test_apps_tab_lists_apps_beside_details_and_start() -> void:
	var panel := HudPanel.new(Settings.new([], ""), func(_k: String, _v: String) -> void: pass)
	panel.apps = APPS
	panel.current_app = "van"
	var started := []
	panel.switch_app.connect(started.append)
	panel.show_tab("apps")
	assert_true(panel.list_scroll.visible, "apps on the side")
	assert_true(texts(panel.list) == ["Moor", "Van ▸"], "names, the running one marked: %s" % [texts(panel.list)])
	assert_true("Lay out the van." in texts(panel.body), "the running app selected first: %s" % [texts(panel.body)])
	panel.show_tab("apps", 0)
	assert_true("Walk the moor." in texts(panel.body), "the selected app's description")
	var start: Button = panel.body.find_child("start", true, false)
	start.pressed.emit()
	assert_true(started == ["moor"], "Start starts it: %s" % [started])
	panel.free()


func test_catalog_reads_app_json() -> void:
	var root := "user://test_catalog/"
	DirAccess.make_dir_recursive_absolute(root + "moor")
	DirAccess.make_dir_recursive_absolute(root + "bare")
	DirAccess.make_dir_recursive_absolute(root + "common")
	for f in [root + "moor/moor.tscn", root + "bare/bare.tscn"]:
		FileAccess.open(f, FileAccess.WRITE).store_string("")
	FileAccess.open(root + "moor/app.json", FileAccess.WRITE).store_string(JSON.stringify({"name": "Moor", "summary": "s", "description": "d"}))
	var c := HudPanel.catalog(root)
	assert_true(c == [
		{"id": "bare", "name": "bare", "summary": "", "description": "", "screenshot": ""},
		{"id": "moor", "name": "Moor", "summary": "s", "description": "d", "screenshot": ""},
	], "%s" % [c])
	OS.move_to_trash(ProjectSettings.globalize_path(root))
