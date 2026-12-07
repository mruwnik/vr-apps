extends App

const ArrowScript := preload("res://archery/arrow.gd")
const BowScript := preload("res://archery/bow.gd")
const Lane := preload("res://archery/lane.gd")
const MAX_ARROWS := 60
const STANCE := Vector3(0, 1.5, 0)
const BOARD_AT := Vector3(1.5, 1.6, -1.5)
const BOARD_REFRESH_S := 0.2
const KEY_PITCH_STEP := 0.5
const RECENT_SCORES := 6
const GRIP_SAVE := "user://grip.json"
# How far the arrow rests off the bow's centre plane: a longbow's handle width, a recurve cut past centre, a compound's window.
const SIDE := {"longbow": 0.012, "horsebow": 0.012, "recurve": 0.005, "compound": 0.0}

@onready var lane: Node3D = $Lane
@onready var arrows: Node3D = $Arrows

var bow: Dictionary
var arrow: Dictionary
var types := {}
var wind := ArcheryPhysics.Wind.new()
var bow_node := BowScript.new()
var shots: Array[Node3D] = []
var last := {}
var last_arrow: Node3D
var scores: Array[int] = []
var trail := ImmediateMesh.new()
var trail_drawn := 0
var board := Label3D.new()
var board_age := 0.0
var key_pitch := 0.0
var anchor_after_shot := -1.0


func _ready() -> void:
	super()
	lane.wind = wind
	add_trail()
	add_board()
	bow_node.released.connect(fire)
	load_grip()
	bow_node.calibrated.connect(save_grip)
	declare(schema())
	body.regrip.connect(attach_bow)
	attach_bow()
	http.panel = "res://archery/panel.html"
	http.route("/hold", func(_q: Dictionary) -> Dictionary: return last_hold)
	http.route("/shoot", shoot)
	http.route("/last", func(_q: Dictionary) -> Dictionary: return last)


func _physics_process(delta: float) -> void:
	wind.step(delta)
	if last_arrow and trail_drawn != last_arrow.trail.size():
		draw_trail()
	board_age += delta
	if board_age > BOARD_REFRESH_S:
		board_age = 0.0
		refresh_board()


func _unhandled_input(e: InputEvent) -> void:
	if not (e is InputEventKey and e.pressed):
		return
	match e.keycode:
		KEY_SPACE:
			var yaw: float = rig.camera.global_basis.get_euler().y
			fire(STANCE, aim_dir(key_pitch, rad_to_deg(yaw)), bow.power_stroke_m)
		KEY_BRACKETRIGHT: key_pitch += KEY_PITCH_STEP
		KEY_BRACKETLEFT: key_pitch -= KEY_PITCH_STEP


func puppet_cues(p: Puppet) -> void:
	ArcheryCues.run(p, self)


# --- settings ---

static func schema() -> Array:
	var f := func(key: String, label: String, lo: float, hi: float, step: float, default: float, group: String) -> Dictionary:
		return {"key": key, "type": "float", "label": label, "min": lo, "max": hi, "step": step, "default": default, "group": group}
	return [
		{"key": "clear", "type": "action", "options": ["clear arrows"]},
		{"key": "bow", "type": "choice", "options": Bows.names(), "default": "recurve", "group": "bow"},
		f.call("peak_lb", "peak lb", 20, 80, 1, 40, "bow"),
		f.call("draw_in", "draw in", 24, 32, 0.25, 28, "bow"),
		f.call("length_in", "bow length in", 30, 80, 1, 68, "bow"),
		{"key": "bow_hand", "type": "choice", "label": "bow hand", "options": ["left", "right"], "default": "right", "group": "bow"},
		{"key": "haptics", "type": "bool", "default": true, "group": "bow"},
		{"key": "arrow", "type": "choice", "options": Arrows.names(), "default": "carbon_target", "group": "arrow"},
		f.call("mass_gr", "arrow gr", 250, 700, 5, 350, "arrow"),
		f.call("arrow_in", "arrow length in", 26, 40, 0.5, 32, "arrow"),
		f.call("wind", "wind m/s", 0, 15, 0.5, 2, "wind"),
		f.call("from", "from deg", 0, 360, 5, 0, "wind"),
		f.call("gust", "gust", 0, 1, 0.05, 0.25, "wind"),
		{"key": "grip", "type": "action", "label": "grip: how the bow sits in the wand", "options": ["at next shot", "reset"], "group": "calibration"},
		f.call("my_draw_in", "your draw length in", 24, 32, 0.5, 28, "calibration"),
		{"key": "anchor", "type": "action", "label": "anchor: draw and hold after the next shot", "options": ["at next shot"], "group": "calibration"},
		f.call("draw_offset_in", "draw offset in (anchor sets it)", -6, 6, 0.01, 0, "calibration"),
		{"key": "hold", "type": "action", "label": "tracking noise while holding (10 s)", "options": ["at next shot"], "group": "calibration"},
		{"key": "target_m", "type": "choice", "label": "target m", "options": Lane.LANES.keys().map(func(d: float) -> String: return str(int(d))), "default": "70", "group": "puppet"},
	]


# A new bow or arrow type brings its own weight, draw, length and mass. `was` is empty when loading saved values.
static func type_defaults(was: Dictionary, now: Dictionary) -> Dictionary:
	var out := {}
	if was.is_empty():
		return out
	if now.bow != was.bow:
		for key in ["peak_lb", "draw_in", "length_in"]:
			out[key] = Bows.TYPES[now.bow][key]
	if now.arrow != was.arrow:
		out.mass_gr = Arrows.TYPES[now.arrow].mass_gr
	return out


func apply_settings() -> void:
	var s := settings.values
	var reset := type_defaults(types, s)
	types = {"bow": s.bow, "arrow": s.arrow}
	if not reset.is_empty():
		settings.change(reset)
		return
	bow = Bows.get_bow(s.bow, s.peak_lb, s.draw_in, s.length_in)
	arrow = Arrows.get_arrow(s.arrow, s.mass_gr)
	# Arrows are cut to taste, but never shorter than the draw plus an inch or the point leaves the rest.
	arrow.length_m = maxf(s.arrow_in, s.draw_in + 1.0) * ArcheryPhysics.IN_TO_M
	wind.mean = ArcheryPhysics.wind_vector(s.wind, s.from)
	wind.gust_ratio = s.gust
	attach_bow()
	bow_node.configure(bow, arrow)
	refresh_board()


func act(key: String, value: String) -> void:
	match [key, value]:
		["clear", _]: clear()
		["grip", "reset"]:
			bow_node.calibrate_on_release = false
			bow_node.grip = bow_node.GRIP
			DirAccess.remove_absolute(GRIP_SAVE)
		["grip", _]: bow_node.calibrate_on_release = true
		["anchor", _]: anchor_after_shot = settings.values.my_draw_in
		["hold", _]: hold_after_shot = true


func status() -> Dictionary:
	var out := {"armed": " ".join([["grip", bow_node.calibrate_on_release], ["anchor", anchor_after_shot > 0.0], ["hold", hold_after_shot]]
			.filter(func(a: Array) -> bool: return a[1]).map(func(a: Array) -> String: return a[0]))}
	if last.is_empty():
		return out
	out.merge({"last": last.hit, "score": last.score, "v0 m/s": last.v0_mps, "draw in": last.draw_in, "flight s": last.flight_s})
	if last.landing != null:
		out.merge({"drop m": last.drop_m, "drift m": last.drift_m})
	return out


func set_anchor(draw_in: float) -> Dictionary:
	if not bow_node.solve_anchor(draw_in * ArcheryPhysics.IN_TO_M):
		return {"anchor": "unreachable", "draw_in": draw_in}
	settings.change({"draw_offset_in": bow_node.draw_offset_m / ArcheryPhysics.IN_TO_M})
	rig.status.text = "anchor set"
	return {"anchor": "set", "draw_offset_in": settings.values.draw_offset_in}


# A sign 10 m down the lane at eye height, big enough to read while aiming, for countdowns and results.
func bow_label() -> Label3D:
	var label := Label3D.new()
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.pixel_size = 0.01
	label.font_size = 96
	label.outline_size = 24
	label.position = Vector3(0, 1.8, -10)
	add_child(label)
	return label


func count(label: Label3D, prompt: String) -> void:
	for t in [prompt, "3", "2", "1"]:
		label.text = t
		await get_tree().create_timer(2.0 if t == prompt else 1.0).timeout


func countdown(draw_in: float) -> void:
	var label := bow_label()
	await count(label, "nock and draw")
	var r := set_anchor(draw_in)
	label.text = "anchor set" if r.anchor == "set" else "no anchor: draw and retry"
	await get_tree().create_timer(3.0).timeout
	label.queue_free()


# After the next shot, count down, then sample tracking noise while the archer holds still in the shooting posture;
# the result goes on the bow and to /hold.
var hold_after_shot := false
var last_hold := {}


func hold_measure() -> void:
	var label := bow_label()
	await count(label, "draw and hold")
	label.text = "measuring 10 s"
	last_hold = await rig.jitter(10.0)
	label.text = "max step  L %.0f  R %.0f  head %.0f mm\njumps  L %d  R %d  head %d" % [last_hold.LeftHand.max_step_mm, last_hold.RightHand.max_step_mm, last_hold.XRCamera3D.max_step_mm, last_hold.LeftHand.jumps, last_hold.RightHand.jumps, last_hold.XRCamera3D.jumps]
	await get_tree().create_timer(6.0).timeout
	label.queue_free()


func save_grip(g: Basis) -> void:
	FileAccess.open(GRIP_SAVE, FileAccess.WRITE).store_string(JSON.stringify([g.x, g.y, g.z].map(func(v: Vector3) -> Array: return [v.x, v.y, v.z])))
	rig.status.text = "grip calibrated"


func load_grip() -> void:
	if not FileAccess.file_exists(GRIP_SAVE):
		return
	var rows: Variant = JSON.parse_string(FileAccess.get_file_as_string(GRIP_SAVE))
	if not rows is Array or rows.size() != 3:
		return
	var axes: Array = rows.map(func(r: Array) -> Vector3: return Vector3(r[0], r[1], r[2]))
	bow_node.grip = Basis(axes[0], axes[1], axes[2])


# The bow goes on whichever wand is in the bow hand (body.gd tells the wands apart; before it has, by their names).
func attach_bow() -> void:
	var bow_side: String = settings.values.bow_hand
	var string_side := "left" if bow_side == "right" else "right"
	var bow_hand: XRController3D = body.wand(bow_side) if body else rig.get(bow_side)
	bow_node.rig = rig
	bow_node.string_hand = rig.right if bow_hand == rig.left else rig.left
	# The arrow rests on the riser's near side: right of the bow in a right hand, left in a left hand.
	bow_node.side = SIDE[settings.values.bow] * (1.0 if bow_side == "right" else -1.0)
	bow_node.hold(bow_side == "right")
	bow_node.haptics = settings.values.haptics
	bow_node.draw_offset_m = settings.values.draw_offset_in * ArcheryPhysics.IN_TO_M
	for hand in [rig.left, rig.right]:
		hand.get_node("Mesh").visible = false
	if body:
		body.wrists = {bow_side: bow_node.fist.get_node("Wrist"), string_side: bow_node.hook.get_node("Wrist")}
	if bow_node.get_parent() == bow_hand:
		return
	bow_node.drawing = false
	if bow_node.get_parent():
		bow_node.get_parent().remove_child(bow_node)
	bow_hand.add_child(bow_node)


# --- shooting ---

func aim_dir(pitch_deg: float, yaw_deg: float) -> Vector3:
	return Basis.from_euler(Vector3(deg_to_rad(pitch_deg), deg_to_rad(yaw_deg), 0)) * Vector3.FORWARD


func shoot(q: Dictionary) -> Dictionary:
	var draw_in := float(q.get("draw", bow.draw_in))
	var x := maxf(draw_in * ArcheryPhysics.IN_TO_M - bow.brace_m, 0.0)
	var a := fire(STANCE, aim_dir(float(q.get("pitch", 0)), float(q.get("yaw", 0))), x)
	await a.landed
	return last


func clear() -> void:
	for a in shots:
		a.queue_free()
	shots.clear()
	scores.clear()
	last_arrow = null
	trail.clear_surfaces()
	refresh_board()


func fire(origin: Vector3, dir: Vector3, x: float) -> Node3D:
	var v0 := ArcheryPhysics.launch_speed(bow, x, arrow.mass_kg)
	var a: Node3D = ArrowScript.new()
	arrows.add_child(a)
	a.launch(arrow, origin, dir * v0, wind, lane)
	shots.append(a)
	while shots.size() > MAX_ARROWS:
		shots.pop_front().queue_free()
	last = {
		"v0_mps": v0, "v0_fps": v0 / ArcheryPhysics.FPS_TO_MS,
		"draw_in": (x + bow.brace_m) / ArcheryPhysics.IN_TO_M,
		"force_lb": ArcheryPhysics.force(bow, x) / ArcheryPhysics.LB_TO_N,
		"flight_s": 0.0, "landing": null, "drop_m": null, "drift_m": null, "hit": "flying", "score": 0, "is_x": false,
		"origin": origin, "dir": dir, "head": rig.camera.global_position, "head_dir": -rig.camera.global_basis.z,
	}
	last_arrow = a
	a.landed.connect(on_landed.bind(last, origin, dir))
	refresh_board()
	if anchor_after_shot > 0.0:
		countdown(anchor_after_shot)
		anchor_after_shot = -1.0
	if hold_after_shot:
		hold_measure()
		hold_after_shot = false
	return a


# Drop and drift are measured from the line of aim (the launch direction) at the landing distance.
func on_landed(r: Dictionary, shot: Dictionary, origin: Vector3, dir: Vector3) -> void:
	var pos: Vector3 = r.pos
	var flat := Vector3(dir.x, 0, dir.z).normalized()
	var reach := (pos - origin).dot(flat)
	var slope := dir.y / Vector2(dir.x, dir.z).length() if Vector2(dir.x, dir.z).length() > 0.0 else 0.0
	var hit_name: String = r.hit
	var face_score := 0
	if r.hit == "butt":
		var face: float = lane.face_for(r.distance)
		face_score = ArcheryPhysics.score(face, r.offset)
		shot["is_x"] = ArcheryPhysics.is_x(face, r.offset) and face_score == 10
		hit_name = "butt %d" % r.distance
	shot.merge({
		"flight_s": r.flight_s, "hit": hit_name, "score": face_score,
		"landing": {"x": pos.x, "y": pos.y, "z": pos.z},
		"drop_m": origin.y + reach * slope - pos.y, "drift_m": (pos - origin).dot(flat.cross(Vector3.UP)),
	}, true)
	scores.append(face_score)
	print("archery shot ", JSON.stringify({"hit": hit_name, "score": face_score, "origin": vec(origin), "dir": vec(dir), "landing": vec(pos),
			"head": vec(shot.head), "head_dir": vec(shot.head_dir), "bow_hand": settings.values.bow_hand, "draw_in": shot.draw_in}))
	refresh_board()


func vec(v: Vector3) -> Array:
	return [snappedf(v.x, 0.001), snappedf(v.y, 0.001), snappedf(v.z, 0.001)]


# --- scoreboard and trail ---

func add_trail() -> void:
	var n := MeshInstance3D.new()
	n.mesh = trail
	n.top_level = true
	n.material_override = ArrowScript.flat(Color(1, 1, 1, 0.35))
	n.material_override.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	n.material_override.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	add_child(n)


func draw_trail() -> void:
	trail_drawn = last_arrow.trail.size()
	trail.clear_surfaces()
	if trail_drawn < 2:
		return
	trail.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
	for p in last_arrow.trail:
		trail.surface_add_vertex(p)
	trail.surface_end()


func add_board() -> void:
	var panel := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(1.3, 0.9, 0.03)
	mesh.material = ArrowScript.flat(Color(0.06, 0.07, 0.08))
	panel.mesh = mesh
	panel.transform = Transform3D(Basis.looking_at(BOARD_AT - Vector3(0, BOARD_AT.y, 0)), BOARD_AT)
	add_child(panel)
	board.pixel_size = 0.0017
	board.font_size = 36
	board.position = Vector3(0, 0, 0.02)
	board.modulate = Color(0.85, 0.95, 0.8)
	panel.add_child(board)


func last_line() -> String:
	if last.is_empty():
		return "no shots yet"
	var shot := "%.1f m/s (%.0f fps)  draw %.1f in  %.1f lb\nflight %.2f s" % [
			last.v0_mps, last.v0_fps, last.draw_in, last.force_lb, last.flight_s]
	if last.hit == "flying":
		return shot + "\nin flight"
	var d := absf(last.landing.z)
	match last.hit:
		"ground": return shot + "\nground at %.0f m" % d
		"none": return shot + "\nlost"
	return shot + "\n%.0f m: %s" % [d, ("%d%s" % [last.score, " X" if last.is_x else ""]) if last.score > 0 else "miss"]


func refresh_board() -> void:
	var w := wind.value()
	var s := settings.values
	var recent := scores.slice(maxi(0, scores.size() - RECENT_SCORES))
	var total: int = recent.reduce(func(a: int, b: int) -> int: return a + b, 0)
	board.text = "%s %.0f lb @ %.0f in\n%s %.0f gr\nwind %.1f m/s (mean %.1f from %.0f)\n\n%s\n\nlast %d: %s = %d" % [
			s.bow, s.peak_lb, s.draw_in, s.arrow, s.mass_gr, w.length(), s.wind, s.from, last_line(), recent.size(), " ".join(recent.map(str)), total]
