extends Testing

const DT := 1.0 / 60.0
const RIG := preload("res://common/rig.tscn")


func run_limb(goal: Vector3, arrive: float, seconds: float, track: Callable = Callable()) -> Puppet.Limb:
	var limb := Puppet.Limb.new()
	limb.max_speed = 6.0
	limb.max_accel = 60.0
	limb.goal = goal
	limb.arrive = arrive
	var t := 0.0
	while t < seconds:
		limb.step(t, DT)
		t += DT
		if track.is_valid():
			track.call(t, limb)
	return limb


func test_mover_never_exceeds_max_speed() -> void:
	var peak := [0.0]
	run_limb(Vector3(3, 1, -2), 0.1, 2.0, func(_t: float, l: Puppet.Limb) -> void: peak[0] = maxf(peak[0], l.vel.length()))
	assert_true(peak[0] <= 6.0 * 1.02, "peak speed %s" % peak[0])
	assert_true(peak[0] > 3.0, "it did move fast")


func test_mover_never_exceeds_max_accel() -> void:
	var peak := [0.0]
	var prev := [Vector3.ZERO]
	run_limb(Vector3(0.6, 0, 0), 0.15, 1.0, func(_t: float, l: Puppet.Limb) -> void:
		peak[0] = maxf(peak[0], (l.vel - prev[0]).length() / DT)
		prev[0] = l.vel)
	assert_true(peak[0] <= 60.0 * 1.1, "peak accel %s" % peak[0])


func test_mover_arrives_on_time_when_feasible() -> void:
	var goal := Vector3(0.5, 0.2, -0.3)
	var l := run_limb(goal, 1.0, 1.0)
	assert_near(l.pos.distance_to(goal), 0.0, 0.001, "at goal at arrive_at")


func test_mover_arrives_late_when_infeasible() -> void:
	var goal := Vector3(6, 0, 0)
	var at_request := run_limb(goal, 0.5, 0.5)
	assert_true(at_request.pos.distance_to(goal) > 1.0, "not there yet at the requested time")
	var later := run_limb(goal, 0.5, 3.0)
	assert_near(later.pos.distance_to(goal), 0.0, 0.002, "there eventually")


func test_mover_holds_still_at_goal() -> void:
	var l := run_limb(Vector3(0.3, 0, 0), 0.5, 2.0)
	assert_near(l.vel.length(), 0.0, 1e-3, "at rest")


# Regression (review 3): slow limbs (accel 15, speed 2.5) chasing goals that change faster than they can arrive
# diverged to kilometres within minutes.
func test_a_slow_limb_chasing_quick_goals_stays_near_them() -> void:
	var limb := Puppet.Limb.new()
	limb.max_speed = 2.5
	limb.max_accel = 15.0
	limb.place(Vector3(0.25, 1.1, -0.3))
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var t := 0.0
	var far := 0.0
	var fastest := 0.0
	for i in 800:
		limb.goal = Vector3(rng.randf_range(-0.6, 0.6), rng.randf_range(0.6, 2.2), rng.randf_range(-0.9, 0.1))
		limb.arrive = t + rng.randf_range(0.05, 0.4)
		for k in 22:
			limb.step(t, 1.0 / 90.0)
			t += 1.0 / 90.0
			far = maxf(far, limb.pos.distance_to(Vector3(0, 1.4, -0.4)))
			fastest = maxf(fastest, limb.vel.length())
	assert_true(far < 2.0, "strayed %.1f m from the goals' box" % far)
	assert_true(fastest < 2.5 * 1.05, "peak speed %.2f" % fastest)


func make_rows() -> String:
	var rows := [Puppet.csv_header()]
	for i in 11:
		var t := i * 0.1
		var right := Transform3D(Basis(Vector3.UP, t), Vector3(t, 1.0 + t, -t))
		rows.append(Puppet.csv_row(int(t * 1000), Transform3D(Basis.IDENTITY, Vector3(0, 1.5, 0)),
				Transform3D(Basis.IDENTITY, Vector3(-0.3, 1, -0.3)), right, {"left": [0.0, 0.0], "right": [t, 0.0]}, "none"))
	return "\n".join(rows)


func test_replay_interpolates_between_samples() -> void:
	var frames := Puppet.parse_recording(make_rows())
	assert_true(frames.size() == 11, "frames parsed")
	for t in [0.0, 0.25, 0.5, 0.77, 1.0]:
		var f := Puppet.sample_recording(frames, t)
		assert_near(f.right.origin.distance_to(Vector3(t, 1.0 + t, -t)), 0.0, 0.001, "right at %s" % t)
		assert_near(f.inputs.right[0], t, 0.001, "trigger at %s" % t)


func test_replay_rotation_interpolates() -> void:
	var f := Puppet.sample_recording(Puppet.parse_recording(make_rows()), 0.55)
	assert_near(f.right.basis.get_euler().y, 0.55, 0.01, "yaw")


func test_replay_loops_and_clamps() -> void:
	var frames := Puppet.parse_recording(make_rows())
	assert_near(Puppet.sample_recording(frames, 5.0).right.origin.x, 1.0, 0.001, "clamped to the end")
	assert_near(Puppet.recording_length(frames), 1.0, 1e-6, "length")


func test_press_drives_axes_and_expires() -> void:
	var p := Puppet.new()
	p.mode = Puppet.Mode.PUPPET
	p.press("right", "trigger_click", 0.1, 0.2)
	p.step(0.05)
	assert_true(not p.pressed("right", "trigger_click"), "not yet")
	p.step(0.1)
	assert_true(p.pressed("right", "trigger_click"), "down")
	assert_near(p.axis("right", "trigger"), 1.0, 1e-6, "trigger axis follows the click")
	assert_near(p.axis("left", "trigger"), 0.0, 1e-6, "other hand untouched")
	p.step(0.25)
	assert_true(not p.pressed("right", "trigger_click"), "released")
	p.free()


func test_noticed_waits_for_reaction_time() -> void:
	var p := Puppet.new()
	p.reaction_s = 0.25
	assert_true(not p.noticed("bomb"), "first sight")
	p.time = 0.2
	assert_true(not p.noticed("bomb"), "too soon")
	p.time = 0.3
	assert_true(p.noticed("bomb"), "reacted")
	p.free()


func test_rig_input_hook_returns_puppet_values_when_driven() -> void:
	var rig: Node3D = RIG.instantiate()
	var hand := XRController3D.new()
	hand.tracker = &"right_hand"
	rig.puppet.mode = Puppet.Mode.PUPPET
	rig.puppet.press("right", "trigger_click", 0.0, 1.0)
	rig.puppet.step(0.1)
	assert_true(rig.pressed(hand, "trigger_click"), "pressed through the rig")
	assert_near(rig.axis(hand, "trigger"), 1.0, 1e-6, "axis through the rig")
	hand.tracker = &"left_hand"
	assert_true(not rig.pressed(hand, "trigger_click"), "left hand not pressed")
	assert_true(rig.tracking(hand), "driven hands count as tracked")
	hand.free()
	rig.free()
