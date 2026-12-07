extends Testing

const PATH := "user://test_settings.json"
const SCHEMA := [
	{"key": "speed", "type": "float", "min": 1.0, "max": 5.0, "step": 0.5, "default": 2.0},
	{"key": "lives", "type": "int", "min": 0, "max": 9, "default": 3},
	{"key": "haptics", "type": "bool", "default": true},
	{"key": "hand", "type": "choice", "options": ["left", "right"], "default": "right"},
	{"key": "station", "type": "action", "options": ["a", "b"]},
]


func fresh() -> Settings:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))
	return Settings.new(SCHEMA, PATH)


func test_defaults_without_a_file() -> void:
	assert_true(fresh().values == {"speed": 2.0, "lives": 3, "haptics": true, "hand": "right"}, "defaults, no value for actions")


func test_change_coerces_and_rejects() -> void:
	var s := fresh()
	s.change({"speed": "9", "lives": "4.6", "haptics": "0", "hand": "middle", "nope": "1", "station": "a"})
	assert_true(s.values == {"speed": 5.0, "lives": 5, "haptics": false, "hand": "right"}, "clamped, rounded, parsed; bad choice and unknown keys ignored: %s" % s.values)
	s.change({"speed": "abc", "hand": "left"})
	assert_true(s.values.speed == 5.0 and s.values.hand == "left", "non-number rejected, valid choice taken")


func test_changes_persist() -> void:
	fresh().change({"speed": "3.5", "haptics": "true"})
	var again := Settings.new(SCHEMA, PATH)
	assert_true(again.values.speed == 3.5 and again.values.haptics == true, "reloaded: %s" % again.values)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))


func test_layout_groups_entries_by_tab_then_group() -> void:
	var furniture := ["bed", "bed", "locker", "shelf", "shelf", "shelf", "shelf", "shelf", "shelf"].map(func(g: String) -> Dictionary:
		return {"key": g, "type": "bool", "tab": "furniture", "group": g, "default": true})
	var view := ["dogs", "light", "sky"].map(func(g: String) -> Dictionary: return {"key": g, "type": "bool", "tab": "view", "group": g, "default": true})
	var tabs := Settings.layout(view.slice(0, 1) + SCHEMA + view.slice(1) + furniture)
	assert_true(tabs.map(func(t: Dictionary) -> String: return t.name) == ["view", "settings", "furniture"], "tabs in schema order, default settings")
	assert_true(tabs[2].groups.map(func(g: Dictionary) -> String: return g.name) == ["bed", "locker", "shelf"], "groups in order")
	assert_true(tabs[1].groups.size() == 1 and tabs[1].groups[0].name == "" and tabs[1].groups[0].entries.size() == SCHEMA.size(), "ungrouped entries form group \"\"")
	assert_true(tabs[2].picker and not tabs[0].picker, "more than two groups list them first, unless the tab's entries fit a page")
	var hidden := Settings.layout([{"key": "grip", "type": "float", "tab": "controls", "default": 1.0, "hidden": true}] + SCHEMA)
	assert_true(hidden.map(func(t: Dictionary) -> String: return t.name) == ["settings"], "hidden entries (and a tab of only those) aren't laid out")


# Entries marked shared (the controller's stick thresholds) follow the wearer from app to app.
func test_shared_entries_carry_across_apps() -> void:
	var shared_path := "user://test_shared.json"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(shared_path))
	var schema := SCHEMA + [{"key": "flick", "type": "float", "min": 0.1, "max": 1.0, "default": 0.8, "shared": true}]
	fresh()
	Settings.new(schema, PATH, shared_path).change({"flick": "0.6", "speed": "3"})
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))
	var other := Settings.new(schema, "user://test_settings_other.json", shared_path)
	assert_true(other.values.flick == 0.6 and other.values.speed == 2.0, "shared value carried, app value not: %s" % other.values)


# Numbers show as many decimals as their step has, then their unit: no "108.00".
func test_numbers_format_by_step_with_their_unit() -> void:
	for c in [[108.0, 1.0, "", "108"], [6.0, 0.5, "m/s", "6.0 m/s"], [0.3, 0.05, "", "0.30"], [0.0125, 0.005, "m", "0.013 m"], [3.0, 0.25, "", "3.00"]]:
		assert_true(Settings.fmt(c[0], c[1], c[2]) == c[3], "%s step %s: %s" % [c[0], c[1], Settings.fmt(c[0], c[1], c[2])])


# Apps' hand settings default from the shared dominant hand (or its other hand) until set in the app.
func test_hand_settings_follow_the_dominant_hand_until_chosen() -> void:
	var shared_path := "user://test_shared.json"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(shared_path))
	fresh()
	var schema := Controls.SCHEMA + [
		{"key": "club", "type": "choice", "options": ["right", "left"], "default": "dominant"},
		{"key": "bow", "type": "choice", "options": ["right", "left"], "default": "off-hand"},
	]
	var s := Settings.new(schema, PATH, shared_path)
	assert_true(s.values.club == "right" and s.values.bow == "left", "right-handed by default: %s" % s.values)
	s.change({"dominant_hand": "left"})
	assert_true(s.values.club == "left" and s.values.bow == "right", "follow the dominant hand: %s" % s.values)
	s.change({"bow": "left"})
	var again := Settings.new(schema, PATH, shared_path)
	assert_true(again.values.club == "left" and again.values.bow == "left", "a hand set in the app stays: %s" % again.values)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(shared_path))
