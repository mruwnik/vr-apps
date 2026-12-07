extends Testing

const MAP := "res://openxr_action_map.tres"
const PROFILES := ["htc/vive_controller", "valve/index_controller", "oculus/touch_controller",
		"microsoft/motion_controller", "hp/mixed_reality_controller", "khr/simple_controller"]


func steps(c: Controls, frames: Array) -> Array:
	return frames.map(func(f: Array) -> Vector2: return c.step(f[0], f[1], f[2]))


func test_pad_click_steps_once_toward_the_dominant_axis() -> void:
	for case in [[Vector2(0.1, 0.9), Vector2(0, 1)], [Vector2(-0.7, 0.3), Vector2(-1, 0)],
			[Vector2(0.5, -0.5), Vector2(0, -1)], [Vector2.ZERO, Vector2.ZERO]]:
		var c := Controls.new()
		var pad: Vector2 = case[0]
		var got := steps(c, [[pad, false, Vector2.ZERO], [pad, true, Vector2.ZERO], [pad, true, Vector2.ZERO], [pad, false, Vector2.ZERO]])
		assert_true(got == [Vector2.ZERO, case[1], Vector2.ZERO, Vector2.ZERO], "pad %s: %s" % [pad, got])


func test_stick_flick_steps_once_until_it_returns() -> void:
	var c := Controls.new()
	var path := [Vector2(0, 0.5), Vector2(0, 0.85), Vector2(0, 1.0), Vector2(0, 0.6), Vector2(0, 0.95),
			Vector2(0, 0.2), Vector2(-0.9, 0.1), Vector2.ZERO]
	var got := steps(c, path.map(func(s: Vector2) -> Array: return [Vector2.ZERO, false, s]))
	assert_true(got == [Vector2.ZERO, Vector2(0, 1), Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2(-1, 0), Vector2.ZERO],
			"steps %s" % [got])


func test_move_is_the_held_pad_or_the_stick_past_its_deadzone() -> void:
	for case in [[Vector2(0.3, 0.4), true, Vector2.ZERO, Vector2(0.3, 0.4)], [Vector2(0.3, 0.4), false, Vector2.ZERO, Vector2.ZERO],
			[Vector2.ZERO, false, Vector2(0.1, 0.1), Vector2.ZERO], [Vector2.ZERO, false, Vector2(0.6, 0.0), Vector2(0.6, 0.0)]]:
		assert_true(Controls.move(case[0], case[1], case[2]) == case[3], "move %s" % [case])


func test_vive_hand_frame_is_its_aim_pose() -> void:
	var aim := Transform3D(Basis(Vector3.UP, 0.7), Vector3(0.1, 1.2, -0.3))
	var grip := Transform3D(Basis(Vector3.RIGHT, 0.3), Vector3(1, 2, 3))
	assert_true(Controls.hand_frame(Controls.VIVE, aim, grip, true).is_equal_approx(aim), "vive keeps aim")
	assert_true(Controls.hand_frame("/interaction_profiles/valve/index_controller", aim, grip, false).is_equal_approx(aim),
			"no grip pose: aim")


# Any controller's grip pose, put where a wand's grip pose would be, gives that wand's frame.
func test_other_controllers_hold_a_virtual_wand_in_their_grip() -> void:
	var wand := Transform3D(Basis(Vector3(1, 1, 0).normalized(), 0.9), Vector3(0.2, 1.4, -0.5))
	var grip := wand * Controls.VIVE_GRIP
	for profile in PROFILES.slice(1):
		var got := Controls.hand_frame("/interaction_profiles/" + profile, Transform3D.IDENTITY, grip, true)
		assert_true(got.is_equal_approx(wand), "%s: %s" % [profile, got])


func bindings(profile: OpenXRInteractionProfile) -> Dictionary:
	var out := {}
	for b: OpenXRIPBinding in profile.bindings:
		out[b.binding_path] = out.get(b.binding_path, []) + [b.action.resource_name]
	return out


func profile(map: OpenXRActionMap, path: String) -> OpenXRInteractionProfile:
	return map.find_interaction_profile("/interaction_profiles/" + path)


# The headset in use: these exact input paths are what the wearer's wands are known to work with.
func test_vive_bindings_are_pinned() -> void:
	var got := bindings(profile(load(MAP), "htc/vive_controller"))
	var want := {}
	for hand in ["left", "right"]:
		var p := "/user/hand/%s/" % hand
		want.merge({p + "input/aim/pose": ["default_pose", "aim_pose"], p + "input/grip/pose": ["grip_pose"],
				p + "input/trigger/value": ["trigger"], p + "input/trigger/click": ["trigger_click"],
				p + "input/squeeze/click": ["grab_click"], p + "input/trackpad": ["pad"], p + "input/trackpad/click": ["pad_click"],
				p + "input/menu/click": ["menu"], p + "input/system/click": ["menu"], p + "output/haptic": ["haptic"]})
	assert_true(got == want, "vive bindings %s" % [got])


func test_every_profile_binds_poses_trigger_menu_and_haptics() -> void:
	var map: OpenXRActionMap = load(MAP)
	for path in PROFILES:
		var actions := {}
		for b: OpenXRIPBinding in profile(map, path).bindings:
			actions[b.action.resource_name + " " + b.binding_path.split("/")[3]] = true
		for action in ["default_pose", "grip_pose", "trigger_click", "menu", "haptic"]:
			for hand in ["left", "right"]:
				assert_true(actions.has(action + " " + hand), "%s binds %s on %s" % [path, action, hand])


func test_every_moving_profile_feeds_a_step_source() -> void:
	var map: OpenXRActionMap = load(MAP)
	for path in PROFILES.slice(0, 5):
		var names: Array = bindings(profile(map, path)).values().reduce(func(a: Array, b: Array) -> Array: return a + b, [])
		assert_true("pad" in names or "stick" in names, "%s feeds pad or stick" % path)


func test_flick_thresholds_are_tunable() -> void:
	var c := Controls.new()
	c.flick = 0.5
	c.back = 0.1
	var got := steps(c, [Vector2(0.6, 0), Vector2(0.2, 0), Vector2(0.6, 0), Vector2(0.05, 0), Vector2(0.6, 0)].map(
			func(s: Vector2) -> Array: return [Vector2.ZERO, false, s]))
	assert_true(got == [Vector2(1, 0), Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2(1, 0)], "steps %s" % [got])


# The controls tab shows the thumbstick group once a controller with a stick has been seen here, and the pistol grip
# only in apps that hold pistols.
func test_controls_tab_shows_what_applies() -> void:
	var path := "user://test_controllers.json"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var shown := func(pistols: bool) -> Array:
		return Controls.schema(pistols, Controls.stick_seen(path)).filter(func(e: Dictionary) -> bool: return not e.get("hidden", false)).map(
				func(e: Dictionary) -> String: return e.key)
	assert_true(shown.call(false) == ["dominant_hand"], "wands only, no pistols: the hand only")
	Controls.note_profile("/interaction_profiles/htc/vive_controller", path)
	assert_true(shown.call(true) == ["dominant_hand", "pistol_grip_deg"], "wands, pistols: the grip")
	Controls.note_profile("/interaction_profiles/valve/index_controller", path)
	assert_true(shown.call(false) == ["dominant_hand", "stick_flick", "stick_return"], "a stick seen: its thresholds")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
