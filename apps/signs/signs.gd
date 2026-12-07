extends App

const TRAINED := "user://signs_templates.json"
const BEST := "user://signs_best.json"
const BOARD_REFRESH_S := 0.2
const HANDS := ["left", "right"]
const FALLBACK_AIM := {"left": Vector3(-0.3, 1.2, -0.4), "right": Vector3(0.3, 1.2, -0.4)}
const CANDIDATE_S := 0.15
const HOWTO := """HOW TO CAST
Hold a trigger and draw a sign from the book
(on your left) in the air, at least %d cm across.
Let go to cast. A spell that aims glows in the
hand: point it and click the trigger to throw."""
# Opposite the book, which stands on the left.
const HOWTO_AT := Vector3(1.35, 1.1, -1.1)
# Brighter than the reject red, which is hard to read at night.
const HINT := Color(1, 0.85, 0.3)

@onready var view: Node3D = $View

var world := SignsWorld.new()
var trained := {}
var templates: Array
var strokes := {}
var last := {}
var train_sign := ""
var stats := {}
var intent := {"left": "", "right": ""}
var head_override := {}
var game: GameFlow
var howto := HowToCard.new("")
var results: Results
var board_age := 0.0
var aims := {"left": {}, "right": {}}


func _ready() -> void:
	super()
	for side in HANDS:
		strokes[side] = {"active": false, "held": false, "points": PackedVector3Array(), "forward": Vector3.FORWARD,
				"pose": Transform3D.IDENTITY, "candidate": {}, "judged": 0.0}
	view.world = world
	SignsScenery.dress(rig.environment, $Moon)
	view.attach_flash(rig.camera)
	load_trained()
	reset_stats()
	declare(schema())
	game = GameFlow.adopt(self)
	game.count_start = true
	game.started.connect(new_game)
	results = Results.adopt(self, game)
	howto.follow(settings, game)
	add_child(howto)
	howto.face_from(HOWTO_AT)
	howto.scale = Vector3.ONE * HowToCard.FAR_SCALE
	http.panel = "res://signs/panel.html"
	http.route("/last", func(_q: Dictionary) -> Dictionary: return last)
	http.route("/stroke", stroke_route)
	http.route("/head", head_route)
	http.route("/spawn", spawn_route)
	http.route("/aim", func(_q: Dictionary) -> Dictionary: return {"left": jsonable(aims.left), "right": jsonable(aims.right)})


static func schema() -> Array:
	var f := func(key: String, label: String, lo: float, hi: float, step: float, default: float) -> Dictionary:
		return {"key": key, "type": "float", "label": label, "min": lo, "max": hi, "step": step, "default": default}
	return [
		GameFlow.action(["practice"]),
		{"key": "hand", "type": "choice", "label": "drawing hand", "options": ["both", "left", "right"], "default": "both"},
		{"key": "haptics", "type": "bool", "default": true},
		{"key": "aim_first", "type": "bool", "label": "aimed spells wait for a trigger click", "default": true},
		f.call("min_size", "minimum sign size m (the exercise knob)", 0.2, 1.2, 0.05, 0.5),
		f.call("accept", "strictness: how close to the book a sign must be", 0.5, 0.95, 0.01, 0.8),
		f.call("projectile_speed", "projectile speed m/s", 2, 12, 0.5, 6),
		{"key": "health", "type": "int", "label": "health (from the next game)", "min": 1, "max": 30, "default": 10},
		{"key": "train", "type": "action", "label": "train: pick a sign, then draw it once", "options": SignsSim.defs.keys() + ["forget training"], "group": "training"},
		HowToCard.SETTING,
		{"key": "quality", "type": "choice", "label": "graphics", "options": SignsScenery.QUALITIES, "default": "medium", "group": "look"},
		{"key": "cue_noise", "type": "float", "label": "tremor m", "min": 0.0, "max": 0.15, "step": 0.005, "default": 0.02, "group": "puppet", "hud": false},
	]


func apply_settings() -> void:
	world.health_max = settings.values.health
	world.projectile_speed = settings.values.projectile_speed
	howto.set_text(HOWTO % roundi(settings.values.min_size * 100.0))
	SignsScenery.set_quality(settings.values.quality, rig.environment, $Moon, get_viewport())


func act(key: String, value: String) -> void:
	match [key, value]:
		["game", "practice"]:
			game.start()
			world.practice()
			reset_stats()
		["game", _]: game.act(key, value)
		["train", "forget training"]:
			trained.clear()
			DirAccess.remove_absolute(TRAINED)
			templates = SignsSim.template_set(trained)
		["train", _] when SignsSim.defs.has(value): train_sign = value


func status() -> Dictionary:
	return {"health": world.health, "score": world.score, "combo": world.combo, "wave": world.wave, "kills": world.kills,
			"over": world.over, "enemies": world.enemies.size(), "strokes": stats.strokes, "accepted": stats.recognised,
			"correct": stats.correct, "unclear": stats.rejected, "ignored": stats.ignored,
			"training": "draw %s now" % train_sign if train_sign != "" else "",
			"trained": " ".join(trained.keys().map(func(k: String) -> String: return "%s %d" % [k, trained[k].size()]))}.merged(game.status())


func puppet_cues(p: Puppet) -> void:
	SignsCues.run(p, self)


func head() -> Vector3:
	if head_override.is_empty():
		return rig.camera.global_position
	return Vector3(head_override.x, head_override.y, head_override.z)


func hand_node(side: String) -> XRController3D:
	return rig.left if side == "left" else rig.right


# --- strokes ---

func _physics_process(delta: float) -> void:
	for side in HANDS:
		track(side)
		update_aim(side)
	var was_over := world.over
	if game.state == "playing":
		world.step(delta, head())
	view.react(world.events)
	for e in world.events:
		if e.kind == "hurt":
			buzz(1.0, 0.3, HANDS)
	world.events.clear()
	view.refresh(delta, head())
	if world.over and not was_over:
		view.show_result("game over", view.REJECT, head(), -rig.camera.global_basis.z)
		howto.learned()
		var verdict := Best.verdict(BEST, "score", world.score)
		results.finish_lines(over_lines(verdict), world.time, "success" if verdict == "NEW BEST" else "down")
	board_age += delta
	if board_age > BOARD_REFRESH_S:
		board_age = 0.0
		view.board.text = board_text()


func track(side: String) -> void:
	var hand := hand_node(side)
	var s: Dictionary = strokes[side]
	var down: bool = settings.values.hand in [side, "both"] and rig.tracking(hand) and rig.pressed(hand, "trigger_click")
	if s.held:
		s.held = down
		return
	if down and not s.active and world.primed.has(side):
		s.held = true
		var r := world.release_primed(side, hand.global_position, -hand.global_basis.z, head())
		last.effect = r.effect
		buzz(0.7, 0.1, [side])
		return
	if down and not s.active:
		s.active = true
		s.points = PackedVector3Array()
		s.forward = -rig.camera.global_basis.z
		s.candidate = {}
		s.judged = 0.0
	if down:
		s.points.append(hand.global_position)
		s.pose = hand.global_transform
		s.judged += get_physics_process_delta_time()
		if s.judged >= CANDIDATE_S:
			s.judged = 0.0
			s.candidate = SignsSim.judge(s.points, s.forward, templates, settings.values.min_size, settings.values.accept)
		view.draw_trail(side, s.points)
		return
	if not s.active:
		return
	s.active = false
	conclude(side, s.points, s.forward, s.pose)


# What the hand would cast now, for the preview: a ready spell, or the sign recognised so far while drawing.
func update_aim(side: String) -> void:
	var hand := hand_node(side)
	var s: Dictionary = strokes[side]
	var origin := hand.global_position
	var dir := -hand.global_basis.z
	var a := {}
	if world.primed.has(side):
		world.primed[side].pos = origin
		a = world.aim(world.primed[side].sign, origin, dir, head())
		a.merge({"state": "ready", "score": 1.0, "left_s": world.primed[side].until - world.time})
	elif s.active:
		var c: Dictionary = s.candidate
		a = world.aim(c.sign, origin, dir, head()) if c.get("ok", false) else {"sign": "", "origin": origin, "dir": dir}
		a.merge({"state": "drawing", "score": c.get("score", 0.0)})
	aims[side] = a
	view.aim(side, a)


static func jsonable(v: Variant) -> Variant:
	if v is Vector3:
		return SignsWorld.rounded(v)
	if v is Dictionary:
		var out := {}
		for k: Variant in v:
			out[k] = jsonable(v[k])
		return out
	if v is Array:
		return v.map(jsonable)
	return v


func conclude(side: String, pts: PackedVector3Array, forward: Vector3, pose: Transform3D) -> Dictionary:
	var r := SignsSim.judge(pts, forward, templates, settings.values.min_size, settings.values.accept)
	r.merge({"hand": side, "time": world.time, "points": pts.size()})
	if train_sign != "" and pts.size() >= SignsSim.MIN_POINTS:
		return train(r, pts, forward)
	last = r
	stats.strokes += 1
	var wanted: String = intent[side]
	if r.reason in ["ok", "unclear"]:
		stats.worst = minf(stats.worst, wanted_score(r, wanted))
	if r.ok:
		stats.recognised += 1
		stats.correct += 1 if wanted != "" and r.sign == wanted else 0
		world.note_stroke(true)
		if settings.values.aim_first and SignsWorld.SPELLS[r.sign].ready:
			world.prime(side, r.sign, pose.origin)
			r.effect = "ready"
		else:
			r.effect = world.cast(r.sign, side, pose.origin, -pose.basis.z, head()).effect
		buzz(0.5, 0.08, [side])
		view.end_trail(side, view.COLORS[r.sign], r.sign)
		view.show_result(r.sign, view.COLORS[r.sign], head(), forward)
		return r
	view.end_trail(side, view.REJECT)
	if r.reason == "unclear":
		stats.rejected += 1
		world.note_stroke(false)
	else:
		stats.ignored += 1
	view.show_result(SignsSim.feedback(r), HINT, head(), forward)
	return r


func wanted_score(r: Dictionary, wanted: String) -> float:
	for c: Dictionary in r.ranked:
		if c.sign == wanted:
			return c.score
	return r.score


func buzz(amplitude: float, seconds: float, sides: Array) -> void:
	if not settings.values.haptics:
		return
	for side in sides:
		rig.pulse(hand_node(side), amplitude, seconds)


func reset_stats() -> void:
	stats = {"strokes": 0, "recognised": 0, "correct": 0, "rejected": 0, "ignored": 0, "worst": 1.0}


# --- training ---

func train(r: Dictionary, pts: PackedVector3Array, forward: Vector3) -> Dictionary:
	var kept: Array = trained.get(train_sign, [])
	kept.append(SignsSim.normalize(SignsSim.project(pts, forward)))
	trained[train_sign] = kept
	r.trained = train_sign
	train_sign = ""
	last = r
	save_trained()
	templates = SignsSim.template_set(trained)
	view.end_trail(r.hand, Color.WHITE)
	view.show_result("learned", Color.WHITE, head(), forward)
	return r


func save_trained() -> void:
	var out := {}
	for sign: String in trained:
		out[sign] = trained[sign].map(func(pts: PackedVector2Array) -> Array: return Array(pts).map(func(p: Vector2) -> Array: return [p.x, p.y]))
	FileAccess.open(TRAINED, FileAccess.WRITE).store_string(JSON.stringify(out))


func load_trained() -> void:
	templates = SignsSim.template_set()
	if not FileAccess.file_exists(TRAINED):
		return
	var saved: Variant = JSON.parse_string(FileAccess.get_file_as_string(TRAINED))
	if not saved is Dictionary:
		return
	for sign: String in saved:
		if not SignsSim.defs.has(sign):
			continue
		trained[sign] = saved[sign].map(func(pts: Array) -> PackedVector2Array: return PackedVector2Array(pts.map(func(p: Array) -> Vector2: return Vector2(p[0], p[1]))))
	templates = SignsSim.template_set(trained)


# --- routes ---

func new_game() -> void:
	world.new_game()
	reset_stats()


func head_route(q: Dictionary) -> Dictionary:
	if q.has("clear"):
		head_override = {}
	elif q.has("x") or q.has("z"):
		var cam: Vector3 = rig.camera.global_position
		head_override = {"x": float(q.get("x", cam.x)), "y": float(q.get("y", cam.y)), "z": float(q.get("z", cam.z))}
	return {"head": head_override}


func spawn_route(q: Dictionary) -> Dictionary:
	if not SignsWorld.KINDS.has(q.get("kind", "")):
		return {"error": "unknown kind", "kinds": SignsWorld.KINDS.keys()}
	var kind: String = q.kind
	var e := world.spawn(kind, Vector3(float(q.get("x", 0)), SignsWorld.KINDS[kind].y, float(q.get("z", -12))))
	return {"id": e.id}


func parse_vec(s: String) -> Vector3:
	var p := s.split(",")
	return Vector3(float(p[0]), float(p[1]), float(p[2])) if p.size() == 3 else Vector3.ZERO


# /stroke?hand=r&pts=x,y,z;x,y,z;...[&from=x,y,z][&dir=x,y,z][&ready=1]: feeds one finished stroke as if drawn, then
# casts (with ready=1 an aimed spell stays on the hand for the next trigger click instead).
func stroke_route(q: Dictionary) -> Dictionary:
	var side := "left" if str(q.get("hand", "r")).begins_with("l") else "right"
	var pts := PackedVector3Array()
	for chunk in str(q.get("pts", "")).split(";", false):
		pts.append(parse_vec(chunk))
	var origin: Vector3 = parse_vec(q.from) if q.has("from") else FALLBACK_AIM[side]
	var dir: Vector3 = parse_vec(q.dir).normalized() if q.has("dir") else Vector3.FORWARD
	var pose := Transform3D(Basis.looking_at(dir, Vector3.UP), origin)
	var r := conclude(side, pts, -rig.camera.global_basis.z, pose)
	if r.get("effect") == "ready" and not q.has("ready"):
		r.effect = world.release_primed(side, origin, dir, head()).effect
	return r


func board_text() -> String:
	return ("TRAINING: draw %s now\n\n" % train_sign if train_sign != "" else "") + "health %d/%d   wave %d\nscore %d   combo %d" % [world.health, world.health_max, world.wave, world.score, world.combo]


func over_lines(verdict: String) -> String:
	var read := "\nsigns read %d%% of %d" % [roundi(100.0 * stats.recognised / stats.strokes), stats.strokes] if stats.strokes > 0 else ""
	return "GAME OVER\nwave %d · %d kills\nscore %d   %s%s" % [world.wave, world.kills, world.score, verdict, read]
