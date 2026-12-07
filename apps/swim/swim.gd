extends App

# Swim with your arms: each hand is a paddle (sim.gd), the body glides and floats (water.gd), strokes are recognised
# and coached (strokes.gd). Places: a 25 m pool with lap times and interval sets (pool.gd), or a reef to explore
# with things to find on the bottom (reef.gd). The room rides with the swimmer, shoulders at the water line.
# A swim is a session (both triggers, GameFlow) toward a goal (session.gd), summed up at the end.

const INSTRUMENTS_AT := Vector3(-0.42, -0.26, -0.9)
const COACH_AT := Vector3(0.0, 0.12, -1.4)
const BAR_BELOW := 0.09
const INSTRUMENTS_EVERY_S := 0.1
const MESSAGE_S := 4.0
const CATCH_PULSE := 0.25
const HORIZON_R := 4.0
const PLACES := ["pool", "reef"]
const FACE_MIN_Y := 0.5
# The text panels follow the head's pitch lazily, within these limits, once it is DEADBAND off.
const PITCH_MIN := deg_to_rad(-60.0)
const PITCH_MAX := deg_to_rad(25.0)
const PITCH_DEADBAND := deg_to_rad(12.0)
const PITCH_S := 0.8
# Effort: standing arm strokes are arm ergometry, not whole-body swimming (Compendium: arm ergometer ~3-6 MET); the
# house cap for unloaded arm work (common README, Workout) is MET_CAP.
const MET_REST := 2.5
const MET_SPAN := 3.0
const MET_RATE := 80.0
const MET_CAP := 6.0
const HINT_EVERY_S := 1.0
const BEST := "user://swim_best.json"
const HOWTO_AT := Vector3(0.0, 0.3, -1.9)
const HOWTO := "SWIM\nHands under the water pull you along;\nbring them forward over it, through the air.\nYou swim the way you face.\nGrip: dive, then look where you want to go.\nBoth triggers held: start a swim."
const SCHEMA := [
	{"key": "swim", "type": "action", "options": ["lesson", "end lesson"], "label": "lesson"},
	{"key": "place", "type": "choice", "default": "pool", "options": PLACES, "label": "place", "group": "swim"},
	{"key": "goal", "type": "choice", "default": "open", "options": SwimSession.GOALS, "label": "session goal", "group": "swim"},
	{"key": "set", "type": "choice", "default": "free swim", "options": [], "label": "pool set", "group": "swim"},
	{"key": "breath_s", "type": "float", "default": 30.0, "min": 10.0, "max": 90.0, "step": 5.0, "label": "breath hold s", "group": "swim"},
	HowToCard.SETTING,
	{"key": "paddle", "type": "choice", "default": "palm", "options": ["palm", "flat"], "label": "paddle face (palm: wand's side, flat: its top)", "group": "hands"},
	{"key": "hand_area", "type": "float", "default": 1.0, "min": 0.3, "max": 3.0, "step": 0.1, "label": "paddle size x", "group": "hands"},
	{"key": "speed_cap", "type": "float", "default": 2.0, "min": 0.5, "max": 3.0, "step": 0.1, "label": "speed cap m/s", "group": "comfort", "tab": "comfort"},
	{"key": "vignette", "type": "float", "default": 0.5, "min": 0.0, "max": 1.0, "step": 0.1, "label": "vignette on turns and pushes", "group": "comfort", "tab": "comfort"},
	{"key": "horizon", "type": "bool", "default": true, "label": "horizon ring", "group": "comfort", "tab": "comfort"},
	{"key": "snap_deg", "type": "float", "default": 30.0, "min": 0.0, "max": 90.0, "step": 15.0, "label": "snap turn deg (reef, pad left/right)", "group": "comfort", "tab": "comfort"},
]

var sim := SwimSim.new()
var pool := SwimPool.new()
var reef := SwimReef.new()
var lesson := SwimLesson.new()
var session := SwimSession.new()
var ghost := SwimGhost.new()
var waterline := SwimWaterline.new()
var comfort := SoarComfort.new()
var surface := MeshInstance3D.new()
var horizon := MeshInstance3D.new()
var instruments := Label3D.new()
var coach := Label3D.new()
var breath_bar := MeshInstance3D.new()
var paddles: SwimHands
var howto := HowToCard.new(HOWTO)
var flow: GameFlow
var place_name := ""
var message := ""
var message_s := 0.0
var since_instruments := 0.0
var since_hint := 0.0
var last_vel := Vector3.ZERO
var triggering := false
var wet := {"left": false, "right": false}
var view_pitch := 0.0
var env: Environment
# The shoulders were taken from a real head pose (not the origin before tracking starts).
var faced := false
# Set from /swim?puppet=crawl|breast|fly: what the puppet swims outside the lesson.
var puppet_stroke := "crawl"
var shoulder_width := 0.4


func _ready() -> void:
	super()
	env = $WorldEnvironment.environment
	pool.build()
	reef.build()
	add_child(pool)
	add_child(reef)
	add_child(waterline)
	add_surface()
	add_horizon()
	rig.camera.add_child(comfort)
	rig.origin.add_child(ghost)
	add_labels()
	rig.origin.add_child(howto)
	paddles = SwimHands.new(rig)
	add_child(paddles)
	# Recenter re-takes the floating pose (where your shoulders meet the water) without restarting the swim.
	rig.on_home = func() -> void: sim.face(rig.camera.transform)
	rig.puppet.room_frame = true
	rig.step.connect(snap_turn)
	http.route("/swim", func(q: Dictionary) -> Dictionary:
		puppet_stroke = q.get("puppet", puppet_stroke)
		return swim_state())
	var schema := SCHEMA.duplicate(true)
	schema[3].options = SwimPool.SETS.keys()
	declare([GameFlow.action(["finish"])] + schema)
	flow = GameFlow.adopt(self, "swim")
	flow.started.connect(start_session)
	howto.follow(settings, flow)
	if not SwimLesson.finished_before():
		begin_lesson()


func apply_settings() -> void:
	var v := settings.values
	var measures := Settings.new(Body.SCHEMA, "user://body.json").values
	sim.shoulder_drop = measures.shoulder_drop
	shoulder_width = measures.shoulder_width
	sim.strokes.arm = measures.upper_arm + measures.forearm
	sim.paddle = v.paddle
	if paddles:
		paddles.set_paddle(v.paddle)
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
	if key == "game" and value == "finish":
		end_session()
		return
	if flow and flow.act(key, value):
		return
	if key != "swim":
		return
	match value:
		"lesson":
			begin_lesson()
		"end lesson":
			lesson.end()
			flow.stop()
			apply_settings()


func begin_lesson() -> void:
	lesson.begin(sim)
	apply_settings()
	flow.start()


# A fresh swim: place, breath, score, strokes and clocks back to the start.
func restart(head := Transform3D()) -> void:
	var pose: Transform3D = head if head != Transform3D() else rig.camera.transform
	sim.face(pose)
	faced = pose.origin.y > FACE_MIN_Y
	sim.body.breath = 1.0
	sim.body.surfacing = false
	sim.body.score = 0.0
	sim.strokes.reset()
	pool.visible = place_name == "pool"
	reef.visible = place_name == "reef"
	if place_name == "reef":
		reef.start(sim)
	else:
		pool.start(sim)
	fit_surface()
	last_vel = sim.body.vel
	rig.origin.global_transform = sim.place()


func start_session() -> void:
	restart()
	session.start(settings.values.goal if not lesson.running() else "open")


func end_session() -> void:
	if flow.state != "playing" or lesson.running():
		return
	var pooled := place_name == "pool"
	var score := roundi(sim.body.score)
	var text := session.summary(score, pool.times if pooled else [], 0 if pooled else reef.found.size())
	var key := "%s %s" % [place_name, session.goal]
	var best := Best.of(BEST, key)
	text += "\nNEW BEST SCORE" if Best.offer(BEST, key, score) else "\nbest score %d" % best
	howto.learned()
	print("swim: %s" % text.replace("\n", " | "))
	flow.finish(text)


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
	if place_name == "reef":
		var got := reef.update(sim, delta, [sim.eye, sim.hands.left.at, sim.hands.right.at])
		if got != "":
			say("Found %s! +%d" % [got, SwimReef.FIND_SCORE])
	else:
		pool.update(sim, delta)
	for s in sim.completed:
		stroked(s)
	sim.completed.clear()
	arms_in_water()
	var trigger: bool = rig.pressed(rig.left, "trigger_click") or rig.pressed(rig.right, "trigger_click")
	lesson.update(sim, delta, trigger and not triggering, dive, pool.lengths)
	triggering = trigger
	if lesson.finished:
		lesson.finished = false
		flow.finish(SwimLesson.DONE_TEXT)
		apply_settings()
	if flow.state == "playing" and not lesson.running():
		session.update(delta, sim.speed())
		if place_name == "pool":
			session.distance = pool.distance(sim)
		var set_done: bool = pool.spec()[0] > 0 and pool.rep >= pool.spec()[0] and place_name == "pool"
		if session.done() or set_done:
			end_session()
	ghost.show_stroke(lesson.ghost(), sim.time, sim)
	hint_effort(delta)
	feel(delta)
	underwater()
	message_s -= delta
	since_instruments += delta
	if since_instruments >= INSTRUMENTS_EVERY_S:
		since_instruments = 0.0
		show_instruments(INSTRUMENTS_EVERY_S)


func gripping() -> bool:
	return rig.pressed(rig.left, "grab_click") or rig.pressed(rig.right, "grab_click")


# Foam rings where the arms cross the surface, a splash and a pulse as a hand goes in.
func arms_in_water() -> void:
	var to_world := sim.place()
	var head: Transform3D = rig.camera.transform
	var shoulders := Body.shoulders(head.origin, sim.face_yaw, sim.shoulder_drop, shoulder_width)
	for i in 2:
		var side: String = ["left", "right"][i]
		var h: Dictionary = sim.hands[side]
		waterline.show_arm(side, to_world * shoulders[i], h.at)
		if h.wet and not wet[side]:
			rig.pulse(rig.left if side == "left" else rig.right, CATCH_PULSE, 0.03)
			waterline.splash(side, h.at, h.speed)
		wet[side] = h.wet


func stroked(s: Dictionary) -> void:
	if s.tip == "":
		sim.body.score += 1.0
	session.strokes += 1
	if workout:
		workout.count(s.kind)


# While strokes are coming, the effort is set from their rate and the arms' measured motion, whichever is more, but
# capped: the water's resistance is virtual and the arms swing through air, so motion alone reads it as harder.
func hint_effort(delta: float) -> void:
	since_hint += delta
	if since_hint < HINT_EVERY_S or workout == null:
		return
	since_hint = 0.0
	var rate := sim.strokes.rate(sim.time)
	if rate > 0.0:
		workout.met_hint(minf(maxf(workout.motion_met(), MET_REST + MET_SPAN * clampf(rate / MET_RATE, 0.0, 1.2)), MET_CAP))


func say(text: String) -> void:
	message = text
	message_s = MESSAGE_S
	print("swim: %s" % text)


func feel(delta: float) -> void:
	var accel := (sim.body.vel - last_vel).length() / maxf(delta, 1e-4)
	last_vel = sim.body.vel
	# A rise you didn't choose (out of breath) closes the vignette too.
	var rising := SoarComfort.ACCEL_FULL * 0.6 if sim.body.surfacing else 0.0
	comfort.feel(sim.turned / maxf(delta, 1e-4), maxf(accel, rising), delta)
	sim.turned = 0.0
	horizon.global_position = rig.camera.global_position
	horizon.global_basis = Basis.IDENTITY


func underwater() -> void:
	var under: bool = rig.camera.global_position.y < 0.0
	env.fog_enabled = under
	env.fog_light_color = Color(0.12, 0.42, 0.5) if place_name == "reef" else Color(0.35, 0.65, 0.8)
	env.fog_density = 0.035 if place_name == "reef" else 0.025
	$Sun.light_energy = 0.8 if under else 1.1


# The panels sit in front of the head at its smoothed pitch, so diving (looking down) keeps them in view.
func show_instruments(dt: float) -> void:
	var head: Transform3D = rig.camera.transform
	var pitch := clampf(asin(clampf(-head.basis.z.y, -1.0, 1.0)), PITCH_MIN, PITCH_MAX)
	if absf(pitch - view_pitch) > PITCH_DEADBAND:
		view_pitch = lerpf(view_pitch, pitch, 1.0 - exp(-dt / PITCH_S))
	var turn := Basis(Vector3.UP, sim.face_yaw) * Basis(Vector3.RIGHT, view_pitch)
	var at := head.origin + turn * INSTRUMENTS_AT
	instruments.transform = Transform3D(Basis.looking_at(at - head.origin, turn.y), at)
	var coach_at := head.origin + turn * COACH_AT
	coach.transform = Transform3D(Basis.looking_at(coach_at - head.origin, turn.y), coach_at)
	breath_bar.transform = Transform3D(instruments.basis.scaled_local(Vector3(maxf(sim.body.breath, 0.02), 1.0, 1.0)), at - turn.y * BAR_BELOW)
	breath_bar.visible = sim.body.breath < 0.999 or sim.eye.y < 0.0
	(breath_bar.mesh.material as StandardMaterial3D).albedo_color = Color(1.0, 0.3, 0.2).lerp(Color(0.4, 0.9, 1.0), clampf(sim.body.breath * 2.0 - 0.2, 0.0, 1.0))
	instruments.text = "\n".join(readout())
	var ahead := Basis(Vector3.UP, sim.face_yaw)
	howto.transform = Transform3D(ahead, head.origin + ahead * HOWTO_AT)
	coach.text = lesson.text() if lesson.running() else (message if message_s > 0.0 else "")


# Two or three glanceable lines: where you are in the swim, the stroke, and a tip or the depth.
func readout() -> Array:
	var lines := [pool.status() if place_name == "pool" else reef.status()]
	var rate := sim.strokes.rate(sim.time)
	var stroke := "%s %.0f/min" % [SwimStrokes.NAMES[sim.strokes.last().kind], rate] if rate > 0.0 else "floating"
	lines.append("%s   %.1f m/s" % [stroke, sim.speed()])
	if flow and flow.state == "playing" and session.goal != "open" and not lesson.running():
		lines.append("goal %s  %d%%" % [session.goal, roundi(session.progress() * 100.0)])
	if sim.eye.y < 0.0:
		lines.append("depth %.1f m%s" % [sim.depth(), "  SURFACING" if sim.body.surfacing else ""])
	var tip: String = swim_state().tip
	if tip != "":
		lines.append(tip)
	return lines


func swim_state() -> Dictionary:
	var last := sim.strokes.last()
	return {"place": place_name, "speed": snappedf(sim.speed(), 0.01), "depth": snappedf(sim.depth(), 0.01),
			"breath": snappedf(sim.body.breath, 0.01), "surfacing": sim.body.surfacing, "score": roundi(sim.body.score),
			"stroke": last.get("kind", ""), "tip": last.get("tip", "") if last.get("t", -INF) > sim.time - 4.0 else "",
			"rate": snappedf(sim.strokes.rate(sim.time), 0.1), "strokes": sim.strokes.counts(), "pos": sim.body.pos.snappedf(0.1),
			"eye_y": snappedf(sim.eye.y, 0.01), "lengths": pool.lengths if place_name == "pool" else 0,
			"length_times": pool.times.map(func(t: float) -> float: return snappedf(t, 0.1)) if place_name == "pool" else [],
			"set": pool.status() if place_name == "pool" else "", "resting": pool.resting and place_name == "pool",
			"found": reef.found if place_name == "reef" else [], "lesson": lesson.current().get("id", ""),
			"lesson_feedback": lesson.feedback, "game": flow.state if flow else "", "goal": session.goal,
			"session_s": snappedf(session.clock, 0.1), "distance": snappedf(session.distance, 0.1),
			"summary": flow.result if flow else "", "puppet": puppet_stroke}


func status() -> Dictionary:
	var s := swim_state()
	return {"place": s.place, "game": s.game, "speed": s.speed, "stroke": s.stroke, "rate": s.rate, "breath": s.breath,
			"depth": s.depth, "score": s.score, "lengths": s.lengths, "distance": s.distance, "lesson": s.lesson, "tip": s.tip}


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
	var bar := QuadMesh.new()
	bar.size = Vector2(0.3, 0.018)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.no_depth_test = true
	mat.render_priority = 50
	bar.material = mat
	breath_bar.mesh = bar
	breath_bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rig.origin.add_child(breath_bar)


func add_surface() -> void:
	var plane := PlaneMesh.new()
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://swim/water.gdshader")
	plane.material = mat
	surface.mesh = plane
	surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(surface)


# The pool's water stays inside the pool; the reef's runs to the horizon.
func fit_surface() -> void:
	var plane := surface.mesh as PlaneMesh
	if place_name == "pool":
		plane.size = Vector2(SwimPool.LANES * SwimPool.LANE_W, SwimPool.LENGTH)
		surface.position = Vector3(pool.lane_x, 0.0, -SwimPool.LENGTH / 2)
	else:
		plane.size = Vector2(600.0, 600.0)
		surface.position = Vector3.ZERO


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
