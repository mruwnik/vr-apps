class_name LullApp
extends App

# Time follows movement. The clock (clock.gd) turns head and hand speed into a time scale; the world (world.gd) is
# stepped with real dt times that scale, while hands and held weapons stay in real time.

const LEVEL_DIR := "res://lull/levels"
const BOARD_AT := Vector3(-1.3, 1.9, -2.2)
const LOGGED := ["hit", "kill", "sever", "dead", "clear", "shatter", "wave", "score"]
const PULSE_S := {"shot": 0.04, "deflect": 0.05, "grab": 0.02, "parry": 0.08}
# Weakest hit pulse, as a share of full strength.
const HIT_PULSE_MIN := 0.15
const CLEAR_BEAT_S := 0.8

@onready var view: Node3D = $View

var world := LullWorld.new(LullCatalog.shared())
var clock := LullClock.new()
var meter := LullMeter.new()
var board := Label3D.new()
var last := {}
var veil := LullVeil.new()
# The campaign being played, or null in free play (the "level" setting).
var run: LullCampaign = null
var chosen_level := ""
# The end of this attempt (death or clear) has been acted on.
var settled := false
# Real seconds since the scene was cleared: a beat to see the last one fall before the wipe.
var cleared_for := 0.0


static func levels() -> Array:
	return Array(DirAccess.get_files_at(LEVEL_DIR)).filter(func(f: String) -> bool: return f.ends_with(".json")).map(func(f: String) -> String: return f.get_basename())


func schema() -> Array:
	var names := levels()
	return [
		{"key": "game", "type": "action", "options": ["restart"], "label": "game"},
		{"key": "play", "type": "action", "options": play_options(), "label": "campaign (scenes once unlocked)"},
		{"key": "level", "type": "choice", "default": "first_light" if "first_light" in names else names[0], "options": names, "label": "level"},
		{"key": "time_min", "type": "float", "default": 0.04, "min": 0.0, "max": 0.5, "step": 0.01, "label": "time when still", "group": "time"},
		{"key": "time_max", "type": "float", "default": 1.0, "min": 0.2, "max": 2.0, "step": 0.05, "label": "time when moving", "group": "time"},
		{"key": "full_speed", "type": "float", "default": 1.2, "min": 0.2, "max": 4.0, "step": 0.1, "label": "m/s for full time", "group": "time"},
		{"key": "deadzone", "type": "float", "default": 0.05, "min": 0.0, "max": 0.5, "step": 0.01, "label": "still below m/s", "group": "time"},
		{"key": "gamma", "type": "float", "default": 1.3, "min": 0.3, "max": 3.0, "step": 0.1, "label": "curve (1 linear, >1 slow start)", "group": "time"},
		{"key": "hand_weight", "type": "float", "default": 0.4, "min": 0.0, "max": 1.0, "step": 0.05, "label": "hand speed counts", "group": "time"},
		{"key": "rise_s", "type": "float", "default": 0.05, "min": 0.0, "max": 1.0, "step": 0.01, "label": "speed-up smoothing s", "group": "time"},
		{"key": "fall_s", "type": "float", "default": 0.25, "min": 0.0, "max": 2.0, "step": 0.05, "label": "slow-down smoothing s", "group": "time"},
		{"key": "throw_gain", "type": "float", "default": 1.5, "min": 0.5, "max": 3.0, "step": 0.1, "label": "throw speed x", "group": "play"},
		{"key": "throw_floor", "type": "float", "default": 0.3, "min": 0.0, "max": 1.0, "step": 0.05, "label": "time while a throw flies, at least", "group": "play"},
		{"key": "aim_assist_deg", "type": "float", "default": 2.5, "min": 0.0, "max": 6.0, "step": 0.5, "label": "aim assist °", "group": "play"},
		{"key": "reload_s", "type": "float", "default": 1.0, "min": 0.2, "max": 4.0, "step": 0.1, "label": "reload s (real time)", "group": "play"},
		{"key": "fire_cooldown_s", "type": "float", "default": 0.12, "min": 0.03, "max": 1.0, "step": 0.01, "label": "gun cooldown s (real time)", "group": "play"},
		{"key": "desaturate", "type": "bool", "default": true, "label": "slow time drains colour", "group": "time"},
		{"key": "meter", "type": "choice", "default": "left", "options": ["left", "right", "off"], "label": "time meter on wrist", "group": "time"},
		{"key": "haptics", "type": "bool", "default": true, "label": "haptics", "group": "play"},
		LullView.quality_setting(),
	]


# Each campaign, then its scenes.
static func play_options() -> Array:
	return LullCampaign.names().reduce(func(acc: Array, n: String) -> Array:
		return acc + [n] + LullCampaign.read(n).scenes.map(func(s: Dictionary) -> String: return s.level), [])


func _ready() -> void:
	super()
	holds_pistols = true
	view.build(world)
	add_board()
	declare(schema())
	var hands: Hands = get_tree().get_first_node_in_group("hands")
	hands.grab.connect(on_trigger)
	rig.step.connect(func(_hand: XRController3D, _dir: Vector2) -> void:
		if world.over != "clear" or (run and not run.finished()):
			return
		if run:
			play(run.name)
		else:
			restart())
	rig.on_home = func() -> void: rig.recenter()
	rig.camera.add_child(veil)
	http.route("/lull/do", remote)


func _physics_process(delta: float) -> void:
	var head: Transform3D = rig.camera.global_transform
	var poses := {"left": rig.left.global_transform, "right": rig.right.global_transform}
	# Speeds in tracking space, so a recenter (the origin jumping) is not movement.
	var room_head: Vector3 = rig.camera.position
	var head_speed: float = room_head.distance_to(last.get("head", room_head)) / delta
	var hand_speed := 0.0
	for side in poses:
		var hand: XRController3D = rig.left if side == "left" else rig.right
		var was: Transform3D = last.get(side, poses[side])
		if rig.tracking(hand):
			hand_speed = maxf(hand_speed, hand.position.distance_to(last.get(side + "_room", hand.position)) / delta)
			last[side + "_room"] = hand.position
		else:
			poses[side] = was
	last.head = room_head
	last.left = poses.left
	last.right = poses.right
	var scale := clock.update(delta, head_speed, hand_speed, LullClock.throw_in_flight(world.items))
	world.set_player(head, poses.left, poses.right)
	# The grip lets go on its press, polled so the puppet's grip works too.
	for side in poses:
		var grip: bool = rig.pressed(rig.left if side == "left" else rig.right, "grab_click")
		if grip and not last.get(side + "_grip", false):
			world.release(side)
		last[side + "_grip"] = grip
	world.step(delta * scale, delta)
	for e in world.events:
		react(e)
	view.sync(world, world.events, delta * scale, delta, scale)
	world.events.clear()
	settle(delta)
	meter.show_scale(scale)
	refresh_board(scale)


# Trigger: fires a held gun, else grabs what is in reach. The grip (squeeze) lets go, throwing with the hand's swing.
func on_trigger(side: String, closed: bool) -> void:
	if not closed:
		return
	if not world.fire(side):
		world.grab(side)


func react(e: Dictionary) -> void:
	if e.kind in LOGGED:
		print("lull %s %s" % [e.kind, e])
	if not settings.values.haptics or not e.has("side"):
		return
	var hand: XRController3D = rig.left if e.side == "left" else rig.right
	if e.kind == "hit":
		var u := clampf(e.energy / LullWorld.ENERGY_FULL, HIT_PULSE_MIN, 1.0)
		rig.pulse(hand, u, 0.02 + 0.1 * u)
	elif PULSE_S.has(e.kind):
		rig.pulse(hand, 1.0, PULSE_S[e.kind])


func apply_settings() -> void:
	var v := settings.values
	clock.min_scale = v.time_min
	clock.max_scale = v.time_max
	clock.full_speed = v.full_speed
	clock.deadzone = v.deadzone
	clock.gamma = v.gamma
	clock.hand_weight = v.hand_weight
	clock.rise_s = v.rise_s
	clock.throw_floor = v.throw_floor
	clock.fall_s = v.fall_s
	world.fire_cooldown_s = v.fire_cooldown_s
	world.throw_gain = v.throw_gain
	world.aim_assist_deg = v.aim_assist_deg
	world.reload_s = v.reload_s
	world.pistol_grip_deg = v.pistol_grip_deg
	place_meter(v.meter)
	view.drain = v.desaturate
	view.set_quality(v.quality)
	if world.level.is_empty() or chosen_level != v.level:
		chosen_level = v.level
		run = null
		restart()


func place_meter(side: String) -> void:
	if meter.get_parent():
		meter.get_parent().remove_child(meter)
	if side != "off":
		(rig.left if side == "left" else rig.right).add_child(meter)


func act(key: String, value: String) -> void:
	if key == "game":
		restart()
	elif key == "play":
		play(value)


# A campaign from its first scene, or one of its scenes once unlocked (the run goes on from there).
func play(what: String) -> void:
	for n in LullCampaign.names():
		var c := LullCampaign.new(n)
		var i: int = c.def.scenes.map(func(s: Dictionary) -> String: return s.level).find(what)
		if n != what and i < 0:
			continue
		if not c.can_start(maxi(i, 0)):
			print("lull scene %s is locked" % what)
			return
		run = c
		run.start(maxi(i, 0))
		veil.wipe(run.scene().line, restart)
		return


# Death restarts the scene at once; a clear, after a beat, wipes to the next scene of a campaign or ends it.
func settle(delta: float) -> void:
	if world.over == "" or settled or veil.busy():
		return
	if world.over == "dead":
		settled = true
		if run:
			run.died()
		veil.wipe("", restart, 0.15, 0.1, 0.35)
		return
	cleared_for += delta
	if run == null or cleared_for < CLEAR_BEAT_S:
		return
	settled = true
	run.cleared(world.score)
	print("lull campaign %s scene %d cleared, score %d" % [run.name, run.index, world.score])
	if run.finished():
		veil.wipe(run.def.get("outro", ""), func() -> void: pass, 0.5, 1.2, 0.8)
	else:
		veil.wipe(run.scene().line, restart)


func restart() -> void:
	var path := run.path() if run else LEVEL_DIR.path_join(settings.values.level + ".json")
	var l := LullLevel.read(path)
	var errs := LullLevel.validate(l, LullCatalog.shared())
	if not errs.is_empty():
		push_error("lull: %s does not validate: %s" % [path, errs])
		return
	l.file = path.get_file().get_basename()
	settled = false
	cleared_for = 0.0
	world.load_level(l)
	view.build(world)
	rig.spawn = world.spawn_point()
	rig.recenter()
	print("lull level %s" % l.file)


func status() -> Dictionary:
	return {"level": world.level.get("name", ""), "campaign": "%s %d/%d" % [run.def.name, run.index + 1, run.size()] if run and not run.finished() else "-",
			"unlocked": "%d / %d" % [run.unlocked, run.size()] if run else "-", "time": snappedf(clock.scale, 0.01), "over": world.over,
			"score": world.score, "kills": world.kills, "misses": world.misses,
			"alive": world.alive().size(), "waves": "%d / %d" % [world.waves.filter(func(w: Dictionary) -> bool: return w.spawned).size(), world.waves.size()],
			"held": "%s / %s" % [world.hands.left.item.get("weapon", "-"), world.hands.right.item.get("weapon", "-")],
			"shots": world.projectiles.size()}


# Headless play: /lull/do?grab=right, ?fire=left, ?release=right, ?kill=<enemy index>.
func remote(q: Dictionary) -> Dictionary:
	if q.has("grab"):
		world.grab(q.grab)
	if q.has("fire"):
		world.fire(q.fire)
	if q.has("release"):
		world.release(q.release)
	if q.has("kill") and int(q.kill) < world.enemies.size():
		world.kill_enemy(world.enemies[int(q.kill)], 0, Vector3(0, 1, 3))
	return status()


func puppet_cues(p: Puppet) -> void:
	LullCues.run(p, self)


func add_board() -> void:
	board.pixel_size = 0.0018
	board.font_size = 44
	board.outline_size = 10
	board.modulate = Color(1.0, 0.93, 0.84)
	board.outline_modulate = Color(0.1, 0.08, 0.16)
	add_child(board)


func refresh_board(scale: float) -> void:
	var w := world
	var line := "time %3d%%   score %d" % [roundi(scale * 100.0), w.score]
	var tally := "score %d   %d down, %d missed" % [w.score, w.kills, w.misses]
	match w.over:
		"dead":
			line = "struck down\n%s" % tally
		"clear":
			line = "all still\n%s%s" % [tally, "" if run and not run.finished() else "\npad or stick: again"]
	var title := "LULL  %s" % w.level.get("name", "")
	if run and run.finished():
		title = "%s\n%s" % [run.def.name.to_upper(), run.summary()]
	elif run:
		title = "%s  %d/%d  %s" % [run.def.name.to_upper(), run.index + 1, run.size(), w.level.get("name", "")]
	board.text = "%s\n%s" % [title, line]
	var at: Vector3 = LullGeom.vec3(w.level.board) if w.level.has("board") else BOARD_AT
	board.global_transform = rig.spawn * Transform3D(Basis(Vector3.UP, atan2(-at.x, -at.z)), at)
