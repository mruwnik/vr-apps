extends Node3D

# The play space: tracked head and hands, OpenXR start-up, origin moves, spectator camera.
# Apps instance this scene and react to `button` (the action map's semantic names: trigger_click, grab_click, menu,
# pad_click) and `step`; they never touch the hands' signals.
signal button(hand: XRController3D, action: String)
# A 4-way step from a trackpad click or a thumbstick flick: (0, 1) away from the wearer, (1, 0) to the right.
signal step(hand: XRController3D, direction: Vector2)
# A short press of menu or system (the HUD opens or closes); held for HOLD seconds it is on_home instead.
signal menu_pressed(hand: XRController3D)

const HOLD := 0.8

const SAVE := "user://rig.json"

# Set by the app scene; without it brightness is remembered but has no visible effect.
@export var environment: Environment

@onready var origin: XROrigin3D = $XROrigin3D
@onready var camera: XRCamera3D = $XROrigin3D/XRCamera3D
@onready var left: XRController3D = $XROrigin3D/LeftHand
@onready var right: XRController3D = $XROrigin3D/RightHand
# Grip poses sit in the palm; the default (aim) pose of a Vive wand is out at the ring.
@onready var left_grip: XRController3D = $XROrigin3D/LeftGrip
@onready var right_grip: XRController3D = $XROrigin3D/RightGrip
@onready var status: Label3D = $Status
@onready var view: SubViewport = $Spectator
@onready var spectator: Camera3D = $Spectator/Camera3D

var brightness := 1.0
var snap: Variant = null
var puppet := Puppet.new()
var xr_on := false
# The OpenXR session's last state change: the hub waits for "focussed" before calling a switch done.
var session := "none"
var controls := {"left": Controls.new(), "right": Controls.new()}
# The room (room.gd): where floor, centre and forward are in the runtime's stage, and the boundary the chaperone draws.
var room := Room.load_config(Room.path())
var chaperone: Chaperone
var hints: Hints

func _init() -> void:
	puppet.rig = self
	add_child(puppet)

func _ready() -> void:
	restore()
	chaperone = Chaperone.new(self)
	origin.add_child(chaperone)
	set_room(room)
	hints = Hints.new(self)
	add_child(hints)
	for hand in [left, right]:
		hand.button_pressed.connect(on_button.bind(hand))
	var xr := XRServer.find_interface("OpenXR")
	# Started through the loading screen (boot.gd), the session already runs and its signals have gone by.
	var adopted: bool = xr != null and xr.is_initialized()
	if xr == null or not (adopted or xr.initialize()):
		status.text = "OpenXR init FAILED"
		push_error("OpenXR init failed")
		return
	get_viewport().use_xr = true
	xr_on = true
	for state in ["session_begun", "session_synchronized", "session_visible", "session_focussed", "session_stopping",
			"session_loss_pending", "instance_exiting"]:
		xr.connect(state, func() -> void: session = state.trim_prefix("session_"); print("openxr ", session))
	xr.session_begun.connect(match_refresh.bind(xr))
	xr.session_begun.connect(show_chaperone)
	if adopted:
		session = Engine.get_meta("openxr_session", session)
		match_refresh(xr)
		show_chaperone.call_deferred()
	XRServer.tracker_added.connect(func(_name: StringName, _type: int) -> void: follow_trackers())
	follow_trackers()
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	status.text = "OpenXR up"

# Where in the world the floor under the wearer (recenter) or the room centre (home) goes, facing its -Z.
var spawn := Transform3D.IDENTITY

# A long press of menu or system calls this, then says home_note at that hand. Recentering is what it means in every
# app (an app may recenter somewhere of its own); restarts belong to GameFlow.
var on_home: Callable = recenter
var home_note := "recentered"
# hand -> {action, held seconds}; held < 0 once the long press fired.
var menu := {}

func on_button(action: String, hand: XRController3D) -> void:
	status.text = "%s: %s" % [hand.name, action]
	var pad := vector(hand, "pad")
	print("button %s %s pad %.2f %.2f" % [side(hand), action, pad.x, pad.y])
	if hints:
		hints.on_button(action)
	if action == "menu":
		menu[hand] = {"action": action, "held": 0.0}
	button.emit(hand, action)

func _process(delta: float) -> void:
	for hand: XRController3D in [left, right]:
		var dir: Vector2 = controls[side(hand)].step(vector(hand, "pad"), pressed(hand, "pad_click"), vector(hand, "stick"))
		if dir != Vector2.ZERO:
			step.emit(hand, dir)
	for hand: XRController3D in menu.keys():
		var m: Dictionary = menu[hand]
		if not pressed(hand, m.action):
			if m.held >= 0:
				menu_pressed.emit(hand)
			menu.erase(hand)
		elif m.held >= 0:
			m.held += delta
			if m.held >= HOLD:
				m.held = -1.0
				on_home.call()
				if hints:
					hints.flash(hand, home_note)

# Apps read controllers through these so a puppet or a replay can stand in for the hands.
func side(hand: XRController3D) -> String:
	return "left" if hand.tracker == &"left_hand" else "right"

# A side whose trigger belongs to something else (the HUD, set by it): the app sees it released; `raw` is the HUD's view.
var captured: Callable = func(_side: String) -> bool: return false

func axis(hand: XRController3D, name: String) -> float:
	if name == "trigger" and captured.call(side(hand)):
		return 0.0
	return puppet.axis(side(hand), name) if puppet.drives() else hand.get_float(name)

func pressed(hand: XRController3D, action: String, raw := false) -> bool:
	if action == "trigger_click" and not raw and captured.call(side(hand)):
		return false
	return puppet.pressed(side(hand), action) if puppet.drives() else hand.is_button_pressed(action)

func tune_controls(values: Dictionary) -> void:
	for c: Controls in controls.values():
		c.flick = values.stick_flick
		c.back = values.stick_return

func vector(hand: XRController3D, name: String) -> Vector2:
	return Vector2.ZERO if puppet.drives() else hand.get_vector2(name)

# Gliding: the pad while clicked or the stick past its deadzone.
func move(hand: XRController3D) -> Vector2:
	return Controls.move(vector(hand, "pad"), pressed(hand, "pad_click"), vector(hand, "stick"))

func tracking(hand: XRController3D) -> bool:
	return puppet.drives() or hand.get_has_tracking_data()

func pulse(hand: XRController3D, amplitude: float, seconds: float) -> void:
	if xr_on:
		hand.trigger_haptic_pulse("haptic", 0.0, amplitude, seconds, 0.0)

# Each hand node is the controller's frame as the apps know it (controls.gd hand_frame), set after the tracker moves it.
var followed := {}
var profiles := {}

func follow_trackers() -> void:
	for pair in [[left, left_grip], [right, right_grip]]:
		var tracker := XRServer.get_tracker(pair[0].tracker) as XRPositionalTracker
		if tracker == null or followed.has(tracker):
			continue
		followed[tracker] = true
		tracker.pose_changed.connect(func(_pose: XRPose) -> void: fit_hand(pair[0], tracker, pair[1].pose))

func fit_hand(hand: XRController3D, tracker: XRPositionalTracker, grip_name: StringName) -> void:
	if not profiles.has(tracker.profile):
		profiles[tracker.profile] = true
		Controls.note_profile(tracker.profile)
	var aim := tracker.get_pose(hand.pose)
	if aim == null or puppet.drives():
		return
	var grip := tracker.get_pose(grip_name)
	var tracked := grip != null and grip.has_tracking_data
	hand.transform = Controls.hand_frame(tracker.profile, aim.get_adjusted_transform(),
			grip.get_adjusted_transform() if tracked else Transform3D.IDENTITY, tracked)

# Physics steps once per displayed frame (siege's bat, slash's blade sample the hands per tick), within the range their
# tests cover; without a reported rate the project's 90 Hz stays.
const PHYSICS_HZ := Vector2i(72, 144)

func match_refresh(xr: XRInterface) -> void:
	var hz := roundi((xr as OpenXRInterface).display_refresh_rate)
	if hz > 0:
		Engine.physics_ticks_per_second = clampi(hz, PHYSICS_HZ.x, PHYSICS_HZ.y)
	print("display %d Hz, physics %d Hz" % [hz, Engine.physics_ticks_per_second])

func aim_spectator() -> void:
	spectator.global_transform = camera.global_transform if snap == null else snap
	# The node passes its transform on at the next frame's flush, too late for a draw forced now.
	RenderingServer.camera_set_transform(spectator.get_camera_rid(), spectator.global_transform)


# One spectator frame, read back synchronously: for requests, not for every frame (the stream reads asynchronously).
func render() -> Image:
	aim_spectator()
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	# Without a headset the window never draws on its own, so force one; in XR the runtime paces frames.
	if get_viewport().use_xr:
		await RenderingServer.frame_post_draw
	else:
		RenderingServer.force_draw()
	return view.get_texture().get_image()

func frame() -> PackedByteArray:
	return (await render()).save_jpg_to_buffer(0.7)

# The left eye, re-rendered by the spectator with the headset's own view transform and (asymmetric) projection, about
# 1024 px wide; without a headset, the spectator's view. Not the swapchain image: reading the XR viewport back
# returned black and took the app down.
func eye() -> Image:
	var xr := XRServer.primary_interface
	if not get_viewport().use_xr or xr == null:
		return await render()
	var n := spectator.near
	var p: Projection = xr.get_projection_for_view(0, 1.0, n, spectator.far)
	var keep := [view.size, spectator.projection, spectator.keep_aspect, spectator.size, spectator.frustum_offset]
	spectator.projection = Camera3D.PROJECTION_FRUSTUM
	spectator.keep_aspect = Camera3D.KEEP_HEIGHT
	spectator.size = 2 * n / p.y.y
	spectator.frustum_offset = Vector2(n * p.z.x / p.x.x, n * p.z.y / p.y.y)
	view.size = Vector2i(1024, roundi(1024 * p.x.x / p.y.y))
	snap = xr.get_transform_for_view(0, origin.global_transform)
	var img := await render()
	snap = null
	view.size = keep[0]
	spectator.projection = keep[1]
	spectator.keep_aspect = keep[2]
	spectator.size = keep[3]
	spectator.frustum_offset = keep[4]
	return img

# Render one spectator frame from an arbitrary world pose, without moving the play space.
func snapshot(x: float, y: float, z: float, yaw_deg: float, pitch_deg: float, size := Vector2i.ZERO,
		clean := false) -> PackedByteArray:
	snap = Transform3D(Basis.from_euler(Vector3(deg_to_rad(pitch_deg), deg_to_rad(yaw_deg), 0)), Vector3(x, y, z))
	var keep := [view.size, status.visible, chaperone.visible]
	if size.x > 0 and size.y > 0:
		view.size = size
	if clean:
		status.visible = false
		chaperone.visible = false
	var bytes := await frame()
	snap = null
	view.size = keep[0]
	status.visible = keep[1]
	chaperone.visible = keep[2]
	return bytes

func set_brightness(b: float) -> void:
	brightness = clampf(b, 0.05, 1.0)
	apply_brightness()
	FileAccess.open(SAVE, FileAccess.WRITE).store_string(JSON.stringify({"bright": brightness}))

func apply_brightness() -> void:
	if environment:
		# Godot ignores the adjustment unless it is enabled, and not every app's scene enables it.
		environment.adjustment_enabled = true
		environment.adjustment_brightness = brightness

func set_room(config: Dictionary) -> void:
	room = config
	show_chaperone()
	home()

# Without a boundary of its own the chaperone shows the runtime's play area, if it reports one.
func show_chaperone() -> void:
	var stage_area: Array = Array(XRServer.primary_interface.get_play_area()) if xr_on else []
	var to_room := Room.stage_from_room(room).affine_inverse()
	chaperone.show_room(room, stage_area.map(func(p: Vector3) -> Vector2:
		var r := to_room * p
		return Vector2(r.x, r.z)))

func home() -> void:
	origin.global_transform = Room.home(spawn, room)

# Puts the floor under the wearer at `at`, facing its -Z.
func recenter(at := spawn) -> void:
	origin.global_transform = Room.recenter(at, room, camera.transform)

func trackers() -> Dictionary:
	var d := {"head": camera.position}
	for hand in [left, right, left_grip, right_grip]:
		var tracker := XRServer.get_tracker(hand.tracker) as XRPositionalTracker
		d[hand.name] = {"tracking": hand.get_has_tracking_data(), "active": hand.get_is_active(), "pos": hand.position,
				"profile": tracker.profile if tracker else "",
				"x": hand.basis.x, "y": hand.basis.y, "z": hand.basis.z}
	return d

# Tracking noise: sample the hands and head for `seconds`; rms_mm is the spread about the mean (includes sway),
# step_mm the RMS frame-to-frame move, max_step_mm the largest, jumps how many frames moved more than 5 mm.
# The raw series goes to user://jitter.csv for a closer look.
const JUMP_MM := 5.0

func jitter(seconds := 1.0) -> Dictionary:
	var samples := {}
	var t0 := Time.get_ticks_msec()
	var csv := FileAccess.open("user://jitter.csv", FileAccess.WRITE)
	csv.store_line("ms,tracker,x,y,z")
	while Time.get_ticks_msec() - t0 < seconds * 1000:
		for n in [left, right, camera]:
			samples[n.name] = samples.get(n.name, []) + [n.position]
			csv.store_line("%d,%s,%.5f,%.5f,%.5f" % [Time.get_ticks_msec() - t0, n.name, n.position.x, n.position.y, n.position.z])
		await get_tree().process_frame
	var out := {}
	for n in samples:
		var pts: Array = samples[n]
		var mean: Vector3 = pts.reduce(func(a: Vector3, b: Vector3) -> Vector3: return a + b, Vector3.ZERO) / pts.size()
		var sq: float = pts.reduce(func(a: float, p: Vector3) -> float: return a + p.distance_squared_to(mean), 0.0) / pts.size()
		var steps := 0.0
		var biggest := 0.0
		var jumps := 0
		for i in range(1, pts.size()):
			var d: float = pts[i].distance_to(pts[i - 1])
			steps += d * d
			biggest = maxf(biggest, d)
			jumps += 1 if d * 1000.0 > JUMP_MM else 0
		out[n] = {"rms_mm": sqrt(sq) * 1000.0, "step_mm": sqrt(steps / maxi(pts.size() - 1, 1)) * 1000.0,
				"max_step_mm": biggest * 1000.0, "jumps": jumps, "samples": pts.size()}
	return out

func state() -> Dictionary:
	var p := origin.global_position
	var h := camera.position
	return {"x": p.x, "y": p.y, "z": p.z, "yaw": rad_to_deg(origin.global_basis.get_euler().y), "bright": brightness,
			"head": [h.x, h.y, h.z], "fps": Engine.get_frames_per_second(), "session": session}

# hub.py waits for the exit before it starts the next app, so the runtime tears this client down while nothing else
# is connecting.
func quit() -> void:
	shut_down(get_tree(), func() -> void: OS.kill(OS.get_process_id()))


# Godot 4.7's own teardown aborts in some apps ("double free or corruption", then systemd-coredump holds the exit for
# seconds), so an app ends here instead: nodes that save on exit get NOTIFICATION_WM_CLOSE_REQUEST, the OpenXR session
# and instance end (the runtime tears this client down in-band), and `end` kills the process.
static func shut_down(tree: SceneTree, end: Callable) -> void:
	tree.root.propagate_notification(NOTIFICATION_WM_CLOSE_REQUEST)
	var xr := XRServer.find_interface("OpenXR")
	if xr != null and xr.is_initialized():
		xr.uninitialize()
	end.call()

func restore() -> void:
	if not FileAccess.file_exists(SAVE):
		return
	var s: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SAVE))
	brightness = s.get("bright", 1.0)
	apply_brightness()
