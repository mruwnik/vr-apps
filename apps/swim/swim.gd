extends App

# Swim with your arms: each hand is a paddle (sim.gd), the body glides and floats (water.gd), strokes are recognised
# and coached (strokes.gd). Places: a 25 m pool with lap times and interval sets (pool.gd), or a reef to explore
# with things to find on the bottom (reef.gd). The room rides with the swimmer, shoulders at the water line.

const INSTRUMENTS_AT := Vector3(-0.38, -0.2, -0.9)
const LESSON_AT := Vector3(0.0, 0.3, -1.4)
const INSTRUMENTS_EVERY_S := 0.1
const MESSAGE_S := 4.0
const CATCH_PULSE := 0.25
const HORIZON_R := 4.0
const PLACES := ["pool", "reef"]
const FACE_MIN_Y := 0.5
const SCHEMA := [
	{"key": "swim", "type": "action", "options": ["restart", "lesson", "end lesson"], "label": "swim"},
	{"key": "place", "type": "choice", "default": "pool", "options": PLACES, "label": "place", "group": "swim"},
	{"key": "set", "type": "choice", "default": "free swim", "options": [], "label": "pool set", "group": "swim"},
	{"key": "breath_s", "type": "float", "default": 30.0, "min": 10.0, "max": 90.0, "step": 5.0, "label": "breath hold s", "group": "swim"},
	{"key": "paddle", "type": "choice", "default": "palm", "options": ["palm", "flat"], "label": "paddle face (palm: wand's side, flat: its top)", "group": "hands"},
	{"key": "hand_area", "type": "float", "default": 1.0, "min": 0.3, "max": 3.0, "step": 0.1, "label": "paddle size x", "group": "hands"},
	{"key": "puppet_stroke", "type": "choice", "default": "crawl", "options": ["crawl", "breast", "fly"], "label": "puppet swims", "group": "hands"},
	{"key": "speed_cap", "type": "float", "default": 2.0, "min": 0.5, "max": 3.0, "step": 0.1, "label": "speed cap m/s", "group": "comfort", "tab": "comfort"},
	{"key": "vignette", "type": "float", "default": 0.5, "min": 0.0, "max": 1.0, "step": 0.1, "label": "vignette on turns and pushes", "group": "comfort", "tab": "comfort"},
	{"key": "horizon", "type": "bool", "default": true, "label": "horizon ring", "group": "comfort", "tab": "comfort"},
	{"key": "snap_deg", "type": "float", "default": 30.0, "min": 0.0, "max": 90.0, "step": 15.0, "label": "snap turn deg (reef, pad left/right)", "group": "comfort", "tab": "comfort"},
]

var sim := SwimSim.new()
var pool := SwimPool.new()
var reef := SwimReef.new()
var lesson := SwimLesson.new()
var ghost := SwimGhost.new()
var comfort := SoarComfort.new()
var surface := MeshInstance3D.new()
var horizon := MeshInstance3D.new()
var instruments := Label3D.new()
var coach := Label3D.new()
var place_name := ""
var message := ""
var message_s := 0.0
var since_instruments := 0.0
var last_vel := Vector3.ZERO
var triggering := false
var wet := {"left": false, "right": false}
var env: Environment
# The shoulders were taken from a real head pose (not the origin before tracking starts).
var faced := false


func _ready() -> void:
	super()
	env = $WorldEnvironment.environment
	pool.build()
	reef.build()
	add_child(pool)
	add_child(reef)
	add_surface()
	add_horizon()
	rig.camera.add_child(comfort)
	rig.origin.add_child(ghost)
	add_labels()
	# Recenter re-takes the floating pose (where your shoulders meet the water) without restarting the swim.
	rig.on_home = func() -> void: sim.face(rig.camera.transform)
	rig.puppet.room_frame = true
	rig.step.connect(snap_turn)
	http.route("/swim", func(_q: Dictionary) -> Dictionary: return swim_state())
	if not SwimLesson.finished_before():
		lesson.begin(sim)
	var schema := SCHEMA.duplicate(true)
	schema[2].options = SwimPool.SETS.keys()
	declare(schema)


func apply_settings() -> void:
	var v := settings.values
	var measures := Settings.new(Body.SCHEMA, "user://body.json").values
	sim.shoulder_drop = measures.shoulder_drop
	sim.strokes.arm = measures.upper_arm + measures.forearm
	sim.paddle = v.paddle
	sim.area = v.hand_area
	sim.body.hold_s = v.breath_s
	sim.body.speed_cap = v.speed_cap
	comfort.strength = v.vignette
	horizon.visible = v.horizon
	pool.set_name = v.set
	var want: String = "pool" if lesson.running() else v.place
	if want != place_name:
		place_name = want
		restart()


func act(key: String, value: String) -> void:
	if key != "swim":
		return
	match value:
		"restart":
			restart()
		"lesson":
			lesson.begin(sim)
			place_name = ""
			apply_settings()
		"end lesson":
			lesson.end()
			apply_settings()


func restart(head := Transform3D()) -> void:
	var pose: Transform3D = head if head != Transform3D() else rig.camera.transform
	sim.face(pose)
	faced = pose.origin.y > FACE_MIN_Y
	sim.body.breath = 1.0
	sim.body.surfacing = false
	pool.visible = place_name == "pool"
	reef.visible = place_name == "reef"
	if place_name == "reef":
		reef.start(sim)
	else:
		pool.start(sim)
	last_vel = sim.body.vel
	rig.origin.global_transform = sim.place()


func snap_turn(_hand: XRController3D, dir: Vector2) -> void:
	if place_name != "reef" or dir.x == 0.0 or settings.values.snap_deg <= 0.0:
		return
	var turn: float = -signf(dir.x) * deg_to_rad(settings.values.snap_deg)
	var keep := sim.place() * sim.anchor
	sim.room_yaw = wrapf(sim.room_yaw + turn, -PI, PI)
	sim.turned += absf(turn)
	sim.body.pos = keep


func _physics_process(delta: float) -> void:
	if not faced and rig.camera.transform.origin.y > FACE_MIN_Y:
		sim.face(rig.camera.transform)
		faced = true
	var dive := gripping()
	sim.step(delta, rig.camera.transform, rig.left.transform, rig.right.transform, dive)
	rig.origin.global_transform = sim.place()
	var touch := [sim.eye] + ["left", "right"].map(func(s: String) -> Vector3: return sim.place() * (rig.left.transform if s == "left" else rig.right.transform).origin)
	if place_name == "reef":
		var got := reef.update(sim, delta, touch)
		if got != "":
			say("Found %s! +%d" % [got, SwimReef.FIND_SCORE])
	else:
		pool.update(sim, delta)
	for s in sim.completed:
		stroked(s)
	sim.completed.clear()
	for side in wet:
		var now: bool = sim.hands[side].wet
		if now and not wet[side]:
			rig.pulse(rig.left if side == "left" else rig.right, CATCH_PULSE, 0.03)
		wet[side] = now
	var trigger: bool = rig.pressed(rig.left, "trigger_click") or rig.pressed(rig.right, "trigger_click")
	lesson.update(sim, delta, trigger and not triggering, dive)
	triggering = trigger
	if not lesson.running() and place_name == "pool" and settings.values.place != "pool":
		apply_settings()
	ghost.show_stroke(lesson.ghost(), sim.time, sim)
	feel(delta)
	underwater()
	message_s -= delta
	since_instruments += delta
	if since_instruments >= INSTRUMENTS_EVERY_S:
		since_instruments = 0.0
		show_instruments()


func gripping() -> bool:
	return rig.pressed(rig.left, "grab_click") or rig.pressed(rig.right, "grab_click")


func stroked(s: Dictionary) -> void:
	if s.tip == "":
		sim.body.score += 1.0
	report_stroke(s)


# Counts only: the water's resistance is virtual, so the effort is the arms' real motion, which the workout layer
# already measures. A met_hint from the work done on the water would overstate it several times.
func report_stroke(s: Dictionary) -> void:
	if workout:
		workout.count(s.kind)


func say(text: String) -> void:
	message = text
	message_s = MESSAGE_S
	print("swim: %s" % text)


func feel(delta: float) -> void:
	var accel := (sim.body.vel - last_vel).length() / maxf(delta, 1e-4)
	last_vel = sim.body.vel
	comfort.feel(sim.turned / maxf(delta, 1e-4), accel, delta)
	sim.turned = 0.0
	horizon.global_position = rig.camera.global_position
	horizon.global_basis = Basis.IDENTITY


func underwater() -> void:
	var under: bool = rig.camera.global_position.y < 0.0
	env.fog_enabled = under
	env.fog_light_color = Color(0.1, 0.35, 0.45) if place_name == "reef" else Color(0.3, 0.6, 0.75)
	env.fog_density = 0.07 if place_name == "reef" else 0.04
	$Sun.light_energy = 0.55 if under else 1.1


func show_instruments() -> void:
	var turn := Basis(Vector3.UP, sim.face_yaw)
	var head := sim.anchor + Vector3.UP * sim.shoulder_drop
	var at := head + turn * INSTRUMENTS_AT
	instruments.transform = Transform3D(Basis.looking_at(at - head), at)
	var coach_at := head + turn * LESSON_AT
	coach.transform = Transform3D(Basis.looking_at(coach_at - head), coach_at)
	var st := swim_state()
	var bars := roundi(sim.body.breath * 10.0)
	var lines := ["%.2f m/s   %s %.0f/min" % [st.speed, SwimStrokes.NAMES.get(st.stroke, "-"), st.rate],
			"breath [%s%s]%s" % ["#".repeat(bars), "-".repeat(10 - bars), "  SURFACING" if sim.body.surfacing else ""],
			"depth %.1f m   score %d" % [st.depth, st.score],
			pool.status() if place_name == "pool" else reef.status()]
	if st.tip != "":
		lines.append("tip: " + st.tip)
	instruments.text = "\n".join(lines)
	instruments.modulate = Color(1.0, 0.5, 0.4) if sim.body.breath < 0.3 else Color(0.9, 1.0, 1.0)
	coach.text = lesson.text() if lesson.text() != "" else (message if message_s > 0.0 else "")


func swim_state() -> Dictionary:
	var last := sim.strokes.last()
	return {"place": place_name, "speed": snappedf(sim.speed(), 0.01), "depth": snappedf(sim.depth(), 0.01),
			"breath": snappedf(sim.body.breath, 0.01), "surfacing": sim.body.surfacing, "score": roundi(sim.body.score),
			"stroke": last.get("kind", ""), "tip": last.get("tip", "") if last.get("t", -INF) > sim.time - 4.0 else "",
			"rate": snappedf(sim.strokes.rate(), 0.1), "strokes": sim.strokes.counts(), "pos": sim.body.pos.snappedf(0.1),
			"eye_y": snappedf(sim.eye.y, 0.01), "lengths": pool.lengths, "length_times": pool.times.map(func(t: float) -> float: return snappedf(t, 0.1)),
			"set": pool.status().replace("\n", " | "), "found": reef.found, "lesson": lesson.current().get("id", ""),
			"lesson_feedback": lesson.feedback}


func status() -> Dictionary:
	var s := swim_state()
	return {"place": s.place, "speed": s.speed, "stroke": s.stroke, "rate": s.rate, "breath": s.breath, "depth": s.depth,
			"score": s.score, "lengths": s.lengths, "lesson": s.lesson, "tip": s.tip}


func add_labels() -> void:
	for l: Label3D in [instruments, coach]:
		l.pixel_size = 0.0011
		l.font_size = 36
		l.outline_size = 10
		l.no_depth_test = true
		l.render_priority = 50
		rig.origin.add_child(l)
	instruments.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	coach.modulate = Color(1.0, 0.95, 0.75)
	coach.font_size = 44
	coach.pixel_size = 0.0014


func add_surface() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(600.0, 600.0)
	plane.subdivide_width = 1
	plane.subdivide_depth = 1
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://swim/water.gdshader")
	plane.material = mat
	surface.mesh = plane
	surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(surface)


# A faint level ring around the head: a horizon that holds still when the water is out of sight.
func add_horizon() -> void:
	var ring := TorusMesh.new()
	ring.inner_radius = HORIZON_R - 0.01
	ring.outer_radius = HORIZON_R + 0.01
	ring.rings = 64
	ring.ring_segments = 4
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(1.0, 1.0, 1.0, 0.25)
	ring.material = mat
	horizon.mesh = ring
	horizon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(horizon)


func puppet_cues(p: Puppet) -> void:
	SwimCues.run(p, self)
