class_name Puppet
extends Node

# Drives the rig's head, hands and button state in place of a person: a recorded session (REPLAY) or a
# humanly limited virtual player (PUPPET) that apps steer through `puppet_cues(p: Puppet)`.
# Also records real sessions, and films the spectator view. Routes are added by http.gd.
enum Mode { OFF, PUPPET, REPLAY }

const REC_DIR := "user://rec"
const NOISE_TAU_S := 0.2
const MIN_HORIZON_S := 0.03
const PLAN_SAMPLES := 24
const LIMIT_SLACK := 1.01
const MAX_HORIZON_S := 600.0
const FRAME_W := 480
const CLIP_COLUMNS := 4
const AXES := {"trigger": 0, "grab": 1}
const REST := {"left": Vector3(-0.25, 1.1, -0.3), "right": Vector3(0.25, 1.1, -0.3)}
const SHOULDER_DROP := 0.2
const BASIS_COLUMNS := ["xx", "xy", "xz", "yx", "yy", "yz", "zx", "zy", "zz"]

var rig: Node3D
var mode := Mode.OFF
var time := 0.0

var reaction_s := 0.25
var arm_m := 1.2
var aim_noise_deg := 1.5
var pos_noise_mm := 5.0
var lean_m := 0.4
var duck_m := 0.5
var home := Vector3(0.0, 1.5, 0.0)

var hands := {"left": Limb.new(), "right": Limb.new()}
var head := Limb.new()
var out := {"head": Transform3D.IDENTITY, "left": Transform3D.IDENTITY, "right": Transform3D.IDENTITY}
var inputs := {"left": [0.0, 0.0], "right": [0.0, 0.0]}
var presses: Array[Dictionary] = []
var first_seen := {}
var memo := {}
var rng := RandomNumberGenerator.new()
var noise := {}
var last_button := "none"

# Poses (played, replayed and recorded) in the room's frame instead of the world's: for apps that move the play space
# through the world (soar flies it), where world-frame limbs would be left behind.
var room_frame := false
var replay_frames: Array = []
var replay_t := 0.0
var replay_speed := 1.0
var replay_loop := false
var replay_name := ""

var rec_file: FileAccess
var rec_name := ""
var rec_until := 0.0
var rec_t0 := 0


# A point mass flown on minimum-jerk quintics: each step replans from the current position, velocity and
# acceleration to the goal at rest. The horizon stretches until speed and acceleration fit the limits, so an
# unreachable arrive time becomes a late arrival.
class Limb:
	var pos := Vector3.ZERO
	var vel := Vector3.ZERO
	var acc := Vector3.ZERO
	var goal := Vector3.ZERO
	var rot := Quaternion.IDENTITY
	var goal_rot := Quaternion.IDENTITY
	var arrive := 0.0
	var max_speed := 6.0
	var max_accel := 60.0
	var max_turn := 12.0

	func place(p: Vector3) -> void:
		pos = p
		goal = p
		vel = Vector3.ZERO
		acc = Vector3.ZERO

	func coefficients(horizon: float) -> Array[Vector3]:
		var r := goal - pos - vel * horizon - acc * horizon * horizon / 2.0
		var rv := -(vel + acc * horizon)
		var ra := -acc
		var h2 := horizon * horizon
		var h3 := h2 * horizon
		return [(20.0 * r - 8.0 * rv * horizon + ra * h2) / (2.0 * h3),
				(-30.0 * r + 14.0 * rv * horizon - 2.0 * ra * h2) / (2.0 * h3 * horizon),
				(12.0 * r - 6.0 * rv * horizon + ra * h2) / (2.0 * h3 * h2)]

	func fits(horizon: float) -> bool:
		var c := coefficients(horizon)
		for i in range(1, PLAN_SAMPLES + 1):
			var t := horizon * i / PLAN_SAMPLES
			var v := vel + acc * t + 3.0 * c[0] * t * t + 4.0 * c[1] * t * t * t + 5.0 * c[2] * t * t * t * t
			var a := acc + 6.0 * c[0] * t + 12.0 * c[1] * t * t + 20.0 * c[2] * t * t * t
			if v.length() > max_speed * LIMIT_SLACK or a.length() > max_accel * LIMIT_SLACK:
				return false
		return true

	func horizon_for(wanted: float) -> float:
		if fits(wanted):
			return wanted
		var lo := wanted
		var hi := wanted
		while not fits(hi):
			if hi > MAX_HORIZON_S:
				return INF
			lo = hi
			hi *= 1.5
		for i in 8:
			var mid := (lo + hi) / 2.0
			if fits(mid):
				hi = mid
			else:
				lo = mid
		return hi

	func step(now: float, dt: float) -> void:
		var remaining := maxf(arrive - now, MIN_HORIZON_S)
		turn(maxf(arrive - now, dt), dt)
		if (goal - pos).length() < 1e-4 and vel.length() < 5e-3:
			place(goal)
			return
		var horizon := horizon_for(remaining)
		if is_inf(horizon):
			steer(dt)
			return
		if dt >= horizon:
			place(goal)
			return
		var c := coefficients(horizon)
		var t := dt
		var p := pos + vel * t + acc * t * t / 2.0 + c[0] * t * t * t + c[1] * t * t * t * t + c[2] * t * t * t * t * t
		var v := vel + acc * t + 3.0 * c[0] * t * t + 4.0 * c[1] * t * t * t + 5.0 * c[2] * t * t * t * t
		var a := acc + 6.0 * c[0] * t + 12.0 * c[1] * t * t + 20.0 * c[2] * t * t * t
		pos = p
		vel = v
		acc = a

	# No smooth plan keeps within the limits from here (moving fast with the acceleration still pushing on, which
	# a plan without a jerk limit can't undo in time): head for the goal at the fastest speed that can still stop
	# there, changing velocity no faster than max_accel, until a plan fits again.
	func steer(dt: float) -> void:
		var to := goal - pos
		var want := to.normalized() * minf(max_speed, sqrt(2.0 * max_accel * to.length()))
		var dv := (want - vel).limit_length(max_accel * dt)
		acc = dv / dt
		vel += dv
		pos += vel * dt

	func turn(remaining: float, dt: float) -> void:
		var angle := rot.angle_to(goal_rot)
		if angle < 1e-5:
			rot = goal_rot
			return
		var moved := minf(angle * minf(dt / remaining, 1.0), max_turn * dt)
		rot = rot.slerp(goal_rot, moved / angle)


# --- recording format ---

static func csv_header() -> String:
	var cols := ["ms"]
	for n in ["h", "l", "r"]:
		cols.append_array(["%sx" % n, "%sy" % n, "%sz" % n])
		cols.append_array(BASIS_COLUMNS.map(func(c: String) -> String: return n + "b" + c))
	cols.append_array(["ltrig", "lgrip", "rtrig", "rgrip", "button"])
	return ",".join(cols)


static func csv_cells(t: Transform3D) -> Array:
	var b := t.basis
	return [t.origin.x, t.origin.y, t.origin.z, b.x.x, b.x.y, b.x.z, b.y.x, b.y.y, b.y.z, b.z.x, b.z.y, b.z.z]


static func csv_row(ms: int, h: Transform3D, l: Transform3D, r: Transform3D, ins: Dictionary, button: String) -> String:
	var cells: Array = [ms]
	for t in [h, l, r]:
		cells.append_array(csv_cells(t))
	cells.append_array([ins.left[0], ins.left[1], ins.right[0], ins.right[1]])
	return ",".join(cells.map(func(c: Variant) -> String: return "%.5f" % c if c is float else str(c))) + "," + button


static func cells_transform(c: PackedFloat64Array, at: int) -> Transform3D:
	return Transform3D(Basis(Vector3(c[at + 3], c[at + 4], c[at + 5]), Vector3(c[at + 6], c[at + 7], c[at + 8]),
			Vector3(c[at + 9], c[at + 10], c[at + 11])), Vector3(c[at], c[at + 1], c[at + 2]))


static func parse_recording(text: String) -> Array:
	var frames := []
	var lines := text.strip_edges().split("\n")
	for i in range(1, lines.size()):
		var parts := lines[i].split(",")
		if parts.size() < 42:
			continue
		var c := PackedFloat64Array()
		for j in 41:
			c.append(float(parts[j]))
		frames.append({"t": c[0] / 1000.0, "head": cells_transform(c, 1), "left": cells_transform(c, 13), "right": cells_transform(c, 25),
				"inputs": {"left": [c[37], c[38]], "right": [c[39], c[40]]}, "button": parts[41]})
	return frames


static func recording_length(frames: Array) -> float:
	return frames[-1].t - frames[0].t if not frames.is_empty() else 0.0


static func sample_recording(frames: Array, t: float) -> Dictionary:
	var at: float = frames[0].t + clampf(t, 0.0, recording_length(frames))
	var i := 0
	while i < frames.size() - 2 and frames[i + 1].t <= at:
		i += 1
	var a: Dictionary = frames[i]
	var b: Dictionary = frames[mini(i + 1, frames.size() - 1)]
	var f := clampf((at - a.t) / (b.t - a.t), 0.0, 1.0) if b.t > a.t else 0.0
	return {"head": a.head.interpolate_with(b.head, f), "left": a.left.interpolate_with(b.left, f), "right": a.right.interpolate_with(b.right, f),
			"inputs": {"left": [lerpf(a.inputs.left[0], b.inputs.left[0], f), lerpf(a.inputs.left[1], b.inputs.left[1], f)],
					"right": [lerpf(a.inputs.right[0], b.inputs.right[0], f), lerpf(a.inputs.right[1], b.inputs.right[1], f)]},
			"button": a.button}


# --- input hooks, read through the rig ---

func drives() -> bool:
	return mode != Mode.OFF


func axis(hand: String, name: String) -> float:
	return inputs[hand][AXES[name]] if AXES.has(name) else 0.0


func pressed(hand: String, action: String) -> bool:
	return action.ends_with("_click") and axis(hand, action.trim_suffix("_click")) > 0.5


func press(hand: String, action: String, at_s: float, hold_s: float) -> void:
	presses.append({"hand": hand, "action": action, "from": at_s, "to": at_s + hold_s})


func release(hand: String, action: String) -> void:
	presses = presses.filter(func(p: Dictionary) -> bool: return p.hand != hand or p.action != action)
	update_inputs()


func update_inputs() -> void:
	for h in inputs:
		inputs[h] = [0.0, 0.0]
	presses = presses.filter(func(p: Dictionary) -> bool: return p.to > time)
	for p in presses:
		if p.from <= time and p.action.ends_with("_click"):
			inputs[p.hand][AXES[p.action.trim_suffix("_click")]] = 1.0


# --- the virtual player ---

func shoulder() -> Vector3:
	return head.goal + Vector3(0.0, -SHOULDER_DROP, 0.0)


func move_hand(hand: String, target: Transform3D, arrive_at_s: float) -> void:
	var limb: Limb = hands[hand]
	var reach := target.origin - shoulder()
	limb.goal = shoulder() + reach.limit_length(arm_m)
	limb.goal_rot = target.basis.get_rotation_quaternion()
	limb.arrive = arrive_at_s


func move_head(offset: Vector3, at_s: float) -> void:
	var flat := Vector3(offset.x, 0.0, offset.z).limit_length(lean_m)
	head.goal = home + flat + Vector3(0.0, clampf(offset.y, -duck_m, 0.1), 0.0)
	head.arrive = at_s


func settled(hand: String, tolerance := 0.02) -> bool:
	return hands[hand].pos.distance_to(hands[hand].goal) < tolerance and hands[hand].vel.length() < 0.2


func noticed(key: Variant) -> bool:
	if not first_seen.has(key):
		first_seen[key] = time
	return time - first_seen[key] >= reaction_s


# A random small rotation with RMS angle aim_noise_deg, for a shot's aim error.
func aim_jitter() -> Basis:
	var v := Vector3(rng.randfn(), rng.randfn(), rng.randfn()) * deg_to_rad(aim_noise_deg) / sqrt(3.0)
	return Basis(v.normalized(), v.length()) if v.length() > 0.0 else Basis.IDENTITY


func start_puppet() -> void:
	mode = Mode.PUPPET
	time = 0.0
	presses.clear()
	first_seen.clear()
	memo.clear()
	noise.clear()
	head.place(home)
	head.rot = Quaternion.IDENTITY
	head.goal_rot = Quaternion.IDENTITY
	head.max_speed = 1.5
	head.max_accel = 8.0
	for h in hands:
		var limb: Limb = hands[h]
		limb.place(REST[h])
		limb.rot = Quaternion.IDENTITY
		limb.goal_rot = Quaternion.IDENTITY
	update_inputs()
	step(0.0)


func stop() -> void:
	mode = Mode.OFF
	for h in inputs:
		inputs[h] = [0.0, 0.0]


func start_replay(name: String, speed: float, loop: bool) -> bool:
	var path := "%s/%s.csv" % [REC_DIR, name]
	if not FileAccess.file_exists(path):
		return false
	replay_frames = parse_recording(FileAccess.get_file_as_string(path))
	if replay_frames.is_empty():
		return false
	mode = Mode.REPLAY
	replay_name = name
	replay_t = 0.0
	replay_speed = speed
	replay_loop = loop
	step(0.0)
	return true


func wobble(key: String, deg_or_mm: float, scale: float, dt: float) -> Vector3:
	var n: Vector3 = noise.get(key, Vector3.ZERO)
	var sigma := deg_or_mm * scale / sqrt(3.0)
	n += -n * dt / NOISE_TAU_S + Vector3(rng.randfn(), rng.randfn(), rng.randfn()) * sigma * sqrt(2.0 * dt / NOISE_TAU_S)
	noise[key] = n
	return n


func shaken(limb: Limb, key: String, dt: float) -> Transform3D:
	var shift := wobble(key + "p", pos_noise_mm, 0.001, dt)
	var tilt := wobble(key + "r", aim_noise_deg, PI / 180.0, dt)
	var q := Quaternion(tilt.normalized(), tilt.length()) if tilt.length() > 0.0 else Quaternion.IDENTITY
	return Transform3D(Basis(q * limb.rot), limb.pos + shift)


func step(dt: float) -> void:
	time += dt
	match mode:
		Mode.PUPPET:
			head.step(time, dt)
			for h in hands:
				hands[h].step(time, dt)
			update_inputs()
			out.head = shaken(head, "head", dt)
			out.left = shaken(hands.left, "left", dt)
			out.right = shaken(hands.right, "right", dt)
		Mode.REPLAY:
			step_replay(dt)


func step_replay(dt: float) -> void:
	var length := recording_length(replay_frames)
	replay_t += dt * replay_speed
	if replay_loop and length > 0.0:
		replay_t = fposmod(replay_t, length)
	var f := sample_recording(replay_frames, replay_t)
	out.head = f.head
	out.left = f.left
	out.right = f.right
	inputs = f.inputs
	last_button = f.button


func apply() -> void:
	if not rig.is_inside_tree():
		return
	var place: Transform3D = Transform3D.IDENTITY if room_frame else rig.origin.global_transform.affine_inverse()
	rig.camera.transform = place * out.head
	rig.left.transform = place * out.left
	rig.left_grip.transform = place * out.left
	rig.right.transform = place * out.right
	rig.right_grip.transform = place * out.right


func _init() -> void:
	process_physics_priority = -100


func _ready() -> void:
	rig.button.connect(func(hand: XRController3D, action: String) -> void: last_button = "%s:%s" % [hand.name, action])


func _physics_process(delta: float) -> void:
	if mode == Mode.PUPPET:
		var app := rig.get_parent()
		if app.has_method("puppet_cues"):
			app.puppet_cues(self)
	if mode != Mode.OFF:
		step(delta)
		apply()
	record(delta)


# --- recorder ---

func record(_delta: float) -> void:
	if rec_file == null:
		return
	var elapsed := Time.get_ticks_msec() - rec_t0
	if elapsed > rec_until * 1000.0:
		rec_file.close()
		rec_file = null
		return
	var ins := {"left": [rig.axis(rig.left, "trigger"), rig.axis(rig.left, "grab")],
			"right": [rig.axis(rig.right, "trigger"), rig.axis(rig.right, "grab")]}
	var place: Transform3D = Transform3D.IDENTITY if room_frame else rig.origin.global_transform
	rec_file.store_line(csv_row(elapsed, place * rig.camera.transform, place * rig.left.transform, place * rig.right.transform, ins, last_button))


func start_record(name: String, seconds: float) -> Dictionary:
	var clean := name.validate_filename().replace(" ", "_")
	if clean == "":
		return {"error": "name needed"}
	DirAccess.make_dir_recursive_absolute(REC_DIR)
	rec_file = FileAccess.open("%s/%s.csv" % [REC_DIR, clean], FileAccess.WRITE)
	rec_file.store_line(csv_header())
	rec_name = clean
	rec_until = seconds
	rec_t0 = Time.get_ticks_msec()
	return {"recording": clean, "seconds": seconds}


func recordings() -> Array:
	var list := []
	for f in DirAccess.get_files_at(REC_DIR):
		if not f.ends_with(".csv"):
			continue
		var frames := parse_recording(FileAccess.get_file_as_string("%s/%s" % [REC_DIR, f]))
		list.append({"name": f.get_basename(), "frames": frames.size(), "seconds": recording_length(frames)})
	return list


# --- spectator contact sheet ---

func clip(seconds: float, fps: float, view_pose: Variant) -> PackedByteArray:
	var count := maxi(int(seconds * fps), 1)
	var shots: Array[Image] = []
	rig.snap = view_pose
	for i in count:
		await get_tree().create_timer(1.0 / fps).timeout
		var img: Image = await rig.render()
		img.resize(FRAME_W, FRAME_W * img.get_height() / img.get_width())
		shots.append(img)
	rig.snap = null
	var w := shots[0].get_width()
	var h := shots[0].get_height()
	var rows := ceili(float(count) / CLIP_COLUMNS)
	var sheet := Image.create(w * mini(count, CLIP_COLUMNS), h * rows, false, shots[0].get_format())
	for i in count:
		sheet.blit_rect(shots[i], Rect2i(0, 0, w, h), Vector2i((i % CLIP_COLUMNS) * w, (i / CLIP_COLUMNS) * h))
	return sheet.save_jpg_to_buffer(0.8)


# --- routes ---

func status() -> Dictionary:
	return {"mode": Mode.keys()[mode], "time": time, "reaction": reaction_s, "speed": hands.right.max_speed, "accel": hands.right.max_accel,
			"aim": aim_noise_deg, "pos": pos_noise_mm, "lean": lean_m, "duck": duck_m, "arm": arm_m, "last_button": last_button,
			"recording": rec_name if rec_file != null else "", "replaying": replay_name if mode == Mode.REPLAY else ""}


func configure(q: Dictionary) -> Dictionary:
	reaction_s = float(q.get("reaction", reaction_s))
	for h in hands:
		hands[h].max_speed = float(q.get("speed", hands[h].max_speed))
		hands[h].max_accel = float(q.get("accel", hands[h].max_accel))
	aim_noise_deg = float(q.get("aim", aim_noise_deg))
	pos_noise_mm = float(q.get("pos", pos_noise_mm))
	lean_m = float(q.get("lean", lean_m))
	duck_m = float(q.get("duck", duck_m))
	arm_m = float(q.get("arm", arm_m))
	if q.has("seed"):
		rng.seed = int(q.seed)
	if q.get("on", "") == "1":
		start_puppet()
	elif q.get("on", "") == "0":
		stop()
	return status()


func view_pose(q: Dictionary) -> Variant:
	if not q.has("x"):
		return null
	var basis := Basis.from_euler(Vector3(deg_to_rad(float(q.get("pitch", 0))), deg_to_rad(float(q.get("yaw", 0))), 0))
	return Transform3D(basis, Vector3(float(q.x), float(q.get("y", 1.5)), float(q.get("z", 0))))


func add_routes(http: Node) -> void:
	http.route("/puppet", func(q: Dictionary) -> Dictionary: return configure(q))
	http.route("/record", func(q: Dictionary) -> Dictionary: return start_record(q.get("name", ""), float(q.get("s", 10))))
	http.route("/recordings", func(_q: Dictionary) -> Array: return recordings())
	http.route("/replay", func(q: Dictionary) -> Dictionary:
		if q.has("off"):
			stop()
		elif not start_replay(q.get("name", ""), float(q.get("speed", 1)), q.get("loop", "") == "1"):
			return {"error": "no such recording"}
		return status())
	http.route("/clip", func(q: Dictionary) -> PackedByteArray: return await clip(float(q.get("s", 5)), float(q.get("fps", 4)), view_pose(q)), "image/jpeg")
