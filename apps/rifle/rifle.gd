extends App
# The rifle range. The trigger hand's wand is the pistol grip; the other hand supports the fore-end (two-handed,
# steady) or is free (one-handed, swaying), works the straight-pull bolt and reloads at the magazine. The world
# (world.gd) owns targets, bullets and score; view.gd draws it; gun.gd is the drawn rifle on the same frame the
# ray is taken from.

# The best score per level: the range adapts its level, so scores at different levels don't compare.
const BEST := "user://rifle_best.json"
const BOARD_AT := Vector3(-1.1, 1.25, -1.0)
const BOARD_REFRESH_S := 0.15
const RELOAD_S := 0.6
const SHOULDER := Vector3(0.17, -0.24, 0.06)
const SHOULDER_R := 0.16
const SHOULDER_STEADY := 0.35
const SWAY_RATE := 5.0
const SETTLE_S := 0.15
const HOWTO := """HOW TO SHOOT
Trigger hand: the wand's handle is the pistol grip.
Front hand on the fore-end steadies the rifle.
Bolt: grab the knob, pull it back, let go.
Empty: hold the front hand under the magazine.
Both triggers or the START gong: start a round."""
const SCHEMA := [
	{"key": "trigger_hand", "type": "choice", "default": "dominant", "options": ["right", "left"], "label": "trigger hand", "group": "rifle"},
	{"key": "sights", "type": "choice", "default": "irons", "options": ["irons", "scope"], "label": "sights", "group": "rifle"},
	{"key": "power", "type": "float", "default": 4.0, "min": 2.0, "max": 8.0, "step": 0.5, "label": "scope power x", "group": "rifle"},
	{"key": "action", "type": "choice", "default": "bolt", "options": ["bolt", "semi"], "label": "action", "group": "rifle"},
	{"key": "support", "type": "choice", "default": "near", "options": ["near", "hold"], "label": "front hand holds the fore-end when", "group": "rifle"},
	{"key": "zero_m", "type": "float", "default": 50.0, "min": 15.0, "max": 150.0, "step": 5.0, "label": "sights zeroed at m", "group": "rifle"},
	{"key": "haptics", "type": "bool", "default": true, "label": "haptics", "group": "rifle"},
	{"key": "muzzle_ms", "type": "float", "default": 340.0, "min": 150.0, "max": 900.0, "step": 10.0, "label": "bullet speed m/s", "group": "ballistics"},
	{"key": "clay_margin", "type": "float", "default": 0.05, "min": 0.0, "max": 0.3, "step": 0.01, "label": "clay hit margin m", "group": "ballistics"},
	{"key": "sway_one", "type": "float", "default": 1.2, "min": 0.0, "max": 4.0, "step": 0.1, "label": "one-hand sway deg", "group": "ballistics"},
	{"key": "sway_two", "type": "float", "default": 0.15, "min": 0.0, "max": 2.0, "step": 0.05, "label": "two-hand sway deg", "group": "ballistics"},
	{"key": "tracers", "type": "bool", "default": true, "label": "tracers", "group": "ballistics"},
	{"key": "volume", "type": "float", "default": 0.7, "min": 0.0, "max": 1.0, "step": 0.05, "label": "volume", "group": "look"},
]

@onready var view: RifleView = $View

var world := RifleWorld.new()
var action := RifleAction.new("bolt")
var gun: RifleGun
var atmosphere: RifleAtmosphere
var board := Label3D.new()
var board_age := 0.0
var empty_tag := Label3D.new()
var game: GameFlow
var kcal_at := 0.0
var howto := HowToCard.new(HOWTO)

var theta := 0.0
var frame := Transform3D.IDENTITY
var offset := RifleFrame.default_offset(PistolPose.DEFAULT_DEG)
# What the front hand is doing: free, support, bolt, reload.
var front_state := "free"
var front_held := false
var bolt_grab_z := 0.0
var reload_t := 0.0
var trigger_was := false
var sway_amp := 0.0
var shouldered := false
var sway_t := 0.0
# 0..1 while the front hand takes the fore-end: the barrel swings to it over SETTLE_S rather than snapping.
var settle := 0.0


func _ready() -> void:
	super()
	atmosphere = RifleAtmosphere.new(rig.environment, $Sun)
	add_child(atmosphere)
	view.build(world)
	add_board()
	add_empty_tag()
	add_child(howto)
	# Above eye height, clear of the start prompt in front.
	howto.face_from(Vector3(1.1, 1.85, -1.0))
	http.route("/shoot", shoot_route)
	http.route("/aim", func(_q: Dictionary) -> Dictionary: return auto_shot())
	http.route("/sight", sight_pose)
	http.route("/still", still, "image/jpeg")
	declare([GameFlow.action(["skip stage", "auto shot"])] + SCHEMA + [RifleAtmosphere.setting(), RifleAtmosphere.quality_setting(), HowToCard.SETTING])
	game = GameFlow.adopt(self, "start the round")
	game.quiet_changed.connect(func(on: bool) -> void: view.quiet = on)
	game.started.connect(start_round)
	game.stopped.connect(func() -> void:
		world.new_game()
		reload())
	view.warm_up()


func apply_settings() -> void:
	var v := settings.values
	world.muzzle_ms = v.muzzle_ms
	world.clay_margin = v.clay_margin
	theta = RifleSim.zero_angle(RifleFrame.sight_y(v.sights == "scope") - RifleFrame.BORE_Y, v.zero_m, v.muzzle_ms)
	if action.kind != v.action:
		action = RifleAction.new(v.action)
	if front_state != "support":
		offset = RifleFrame.default_offset(v.pistol_grip_deg)
	build_gun()
	view.tracers = v.tracers
	view.sound.volume = v.volume
	view.sound.listener = rig.camera
	atmosphere.select(v.sky)
	var q := atmosphere.set_quality(v.quality, get_viewport())
	gun.set_scope_resolution([384, 512, 768][q])
	howto.visible = v.howto
	refresh_board()


func build_gun() -> void:
	var v := settings.values
	var left: bool = v.trigger_hand == "left"
	if gun == null or gun.theta != theta or gun.trigger_left != left:
		if gun:
			gun.queue_free()
		gun = RifleGun.new(theta, left)
		gun.eye = rig.camera
		add_child(gun)
	gun.set_sights(v.sights == "scope", v.power)


func act(key: String, value: String) -> void:
	if game.act(key, value) or key != "game":
		refresh_board()
		return
	match value:
		"skip stage":
			if world.phase == "stage":
				world.end_stage()
		"auto shot":
			auto_shot()
	refresh_board()


func kcal() -> float:
	return workout.effort.kcal if workout else 0.0


# Both triggers or the START gong; the gong starts the round in the world, so the flow only follows.
func start_round() -> void:
	if world.phase == "idle":
		world.start_round()
	reload()


func status() -> Dictionary:
	return game.status().merged({"level": world.level, "phase": world.phase, "stage": RifleWorld.STAGES[world.stage] if world.stage >= 0 else "-",
			"score": world.score, "best": world.best, "hits": "%d / %d" % [world.hits, world.launched], "shots": world.shots,
			"ammo": action.rounds(), "hold": hold_name(), "front": front_state}).merged(atmosphere.status())


func hold_name() -> String:
	if front_state != "support":
		return "one hand"
	return "shouldered" if shouldered else "two hands"


func rear() -> XRController3D:
	return rig.left if settings.values.trigger_hand == "left" else rig.right


func front() -> XRController3D:
	return rig.right if settings.values.trigger_hand == "left" else rig.left


func _physics_process(delta: float) -> void:
	hold(delta)
	pull_trigger()
	world.step(delta)
	for e: Dictionary in world.events:
		feel(e)
	view.play(world.events)
	world.events.clear()
	board_age += delta
	if board_age > BOARD_REFRESH_S:
		board_age = 0.0
		refresh_board()


# --- handling ---

func hold(delta: float) -> void:
	var r := rear().global_transform
	var f := front().global_transform
	var palm := f * RifleFrame.PALM
	var held: bool = rig.pressed(front(), "grab_click") or rig.pressed(front(), "trigger_click")
	var local := frame.affine_inverse() * palm
	if held and not front_held:
		grasp(local)
	elif not held and front_held:
		let_go()
	front_held = held
	if front_state == "free" and settings.values.support == "near" and on_fore_end(r, local, palm):
		front_state = "support"
	elif front_state == "support" and (not RifleFrame.on_fore_end(local, RifleFrame.RELEASE_R) or not rig.tracking(front())):
		front_state = "free"
	if front_state == "support":
		settle = minf(settle + delta / SETTLE_S, 1.0)
		var held_by_both := RifleFrame.two_hand(r, f, settings.values.pistol_grip_deg)
		var kept := RifleFrame.one_hand(r, offset)
		frame = Transform3D(kept.basis.orthonormalized().slerp(held_by_both.basis, smoothstep(0.0, 1.0, settle)), held_by_both.origin)
		offset = RifleFrame.offset_from(r, frame)
	else:
		settle = 0.0
		frame = RifleFrame.one_hand(r, offset)
	if front_state == "bolt":
		var back := clampf((frame.affine_inverse() * palm).z - bolt_grab_z, 0.0, RifleFrame.BOLT_TRAVEL) / RifleFrame.BOLT_TRAVEL
		work_bolt(back)
	if front_state == "reload":
		reload_t += delta
		if reload_t >= RELOAD_S:
			action.refill()
			buzz(front(), 0.5, 0.05)
			front_state = "free"
	shouldered = front_state == "support" and (frame * RifleFrame.BUTT).distance_to(shoulder()) < SHOULDER_R
	var want: float = deg_to_rad(settings.values.sway_two if front_state == "support" else settings.values.sway_one)
	want *= SHOULDER_STEADY if shouldered else 1.0
	sway_amp += (want - sway_amp) * (1.0 - exp(-SWAY_RATE * delta))
	sway_t += delta
	frame = RifleFrame.swayed(frame, RifleSim.sway(sway_t, sway_amp))
	gun.global_transform = frame
	empty_tag.visible = action.rounds() == 0 and front_state != "reload"
	empty_tag.global_position = frame * (RifleFrame.MAG + Vector3(0, -0.1, 0))


func grasp(local: Vector3) -> void:
	if action.kind == "bolt" and local.distance_to(RifleFrame.bolt_knob(settings.values.trigger_hand == "left") + gun.bolt.position) < RifleFrame.BOLT_REACH:
		front_state = "bolt"
		bolt_grab_z = local.z - gun.bolt.position.z
	elif local.distance_to(RifleFrame.MAG) < RifleFrame.MAG_REACH:
		front_state = "reload"
		reload_t = 0.0
	elif settings.values.support == "hold" and on_fore_end(rear().global_transform, local, front().global_transform * RifleFrame.PALM):
		front_state = "support"


# Near the fore-end as drawn, or as it would be in the wand's own pose: an odd one-hand pose left over from a
# brushed support never locks the front hand out.
func on_fore_end(r: Transform3D, local: Vector3, palm: Vector3) -> bool:
	var natural := (RifleFrame.one_hand(r, RifleFrame.default_offset(settings.values.pistol_grip_deg))).affine_inverse() * palm
	return RifleFrame.on_fore_end(local, RifleFrame.SUPPORT_R) or RifleFrame.on_fore_end(natural, RifleFrame.SUPPORT_R)


# Letting go of the bolt lets its spring shut it (feeding the next round); letting go of the fore-end in "hold".
func let_go() -> void:
	if front_state == "bolt":
		work_bolt(0.0)
	if front_state in ["bolt", "reload"] or settings.values.support == "hold":
		front_state = "free"


func work_bolt(back: float) -> void:
	action.work(back)
	gun.set_bolt(action.bolt)
	if action.did != "":
		view.sound.play("clack", frame * RifleFrame.bolt_knob(settings.values.trigger_hand == "left"))
	if action.did == "eject":
		buzz(front(), 0.35, 0.02)
		view.eject(gun, settings.values.trigger_hand == "left")
	elif action.did == "feed":
		buzz(front(), 0.45, 0.03)


func shoulder() -> Vector3:
	var head: Transform3D = rig.camera.global_transform
	var yaw := Basis(Vector3.UP, head.basis.get_euler().y)
	var side := -1.0 if settings.values.trigger_hand == "left" else 1.0
	return head.origin + yaw * Vector3(SHOULDER.x * side, SHOULDER.y, SHOULDER.z)


func pull_trigger() -> void:
	var pulled: bool = rig.pressed(rear(), "trigger_click")
	var edge := pulled and not trigger_was
	trigger_was = pulled
	if not edge:
		return
	var hud := get_tree().get_first_node_in_group("hud")
	if hud and hud.captures(rig.side(rear())):
		return
	# A circuit's end card: the gun is down, so a shot at the gong can't start a round.
	if game.quiet:
		return
	if not action.fire():
		buzz(rear(), 0.15, 0.01)
		view.sound.play("dry", frame.origin)
		return
	var ray := RifleFrame.ray(frame, theta)
	world.shoot(ray[0], ray[1])
	gun.fire()
	buzz(rear(), 0.9, 0.06)
	if front_state == "support":
		buzz(front(), 0.6, 0.05)
	if action.kind == "semi":
		view.eject(gun, settings.values.trigger_hand == "left")


func buzz(hand: XRController3D, amp: float, seconds: float) -> void:
	if settings.values.haptics:
		rig.pulse(hand, amp, seconds)


# The world's news felt in the hands: steel rings back as a tick when the bullet lands on it.
func feel(e: Dictionary) -> void:
	match e.kind:
		"hit":
			buzz(rear(), 0.3, 0.02)
			if settings.values.howto:
				settings.change({"howto": false})
		"stage":
			if e.index == 0:
				kcal_at = kcal()
			if game.state != "playing":
				game.start()
			reload()
			print("rifle stage %s level %d (%d targets)" % [e.name, e.level, e.count])
		"round_end":
			reload()
			var next := "level up: level %d next" % (e.level + 1) if e.up else "level %d again: hit half to go up" % e.level
			game.finish("ROUND OVER  score %d  %s\n%d of %d hit   %s\n%.0f kcal  %d:%02d" % [e.score, Best.verdict(BEST, "level %d" % e.level, e.score),
					e.hits, e.count, next, maxf(kcal() - kcal_at, 0.0), int(e.seconds) / 60, int(e.seconds) % 60])
			print("rifle round end: score %d, %d of %d, level %d%s" % [e.score, e.hits, e.count, e.level, " (level up)" if e.up else ""])
		"near":
			print("rifle near %s: lead %.2f m, rise %.2f m" % [e.target, e.lead, e.off.y])


# A full magazine for every stage and between rounds: running dry is for within a stage.
func reload() -> void:
	action.refill()
	gun.set_bolt(action.bolt)


# --- headless ---

# /shoot?yaw=&pitch= from the eye at the stand (degrees, yaw 0 = -Z, positive left).
func shoot_route(q: Dictionary) -> Dictionary:
	var dir := Basis.from_euler(Vector3(deg_to_rad(float(q.get("pitch", 0))), deg_to_rad(float(q.get("yaw", 0))), 0)) * Vector3.FORWARD
	world.shoot(Vector3(0, 1.6, 0), dir)
	return state()


# Where an eye on the sight line sits, `back` m behind the rear sight (or the ocular): a pose for /snap.
func sight_pose(q: Dictionary) -> Dictionary:
	var scoped: bool = settings.values.sights == "scope"
	var behind := float(q.get("back", 0.08 if scoped else 0.3))
	var at := frame * Vector3(0, RifleFrame.sight_y(scoped), (RifleGun.OCULAR_Z if scoped else RifleFrame.REAR_SIGHT_Z) + behind)
	var look := -frame.basis.z
	return {"x": at.x, "y": at.y, "z": at.z, "yaw": rad_to_deg(atan2(-look.x, -look.z)), "pitch": rad_to_deg(asin(clampf(look.y, -1, 1)))}


# /snap at another size (the hub's screenshot is 960x540): /still?w=&h=&x=&y=&z=&yaw=&pitch=
func still(q: Dictionary) -> PackedByteArray:
	var keep: Vector2i = rig.view.size
	rig.view.size = Vector2i(int(q.get("w", 960)), int(q.get("h", 540)))
	rig.status.visible = false
	var bytes: PackedByteArray = await http.snap(q)
	rig.status.visible = true
	rig.view.size = keep
	return bytes


# Shoots the most urgent live target with a perfect intercept.
func auto_shot() -> Dictionary:
	var live := world.targets.filter(func(t: Dictionary) -> bool: return t.alive and world.time >= t.t0)
	if live.is_empty():
		return state()
	var t: Dictionary = live[0]
	var from := Vector3(0, 1.6, 0)
	world.shoot(from, RifleSim.intercept(from, world.muzzle_ms, func(s: float) -> Vector3: return world.target_at(t, s), world.time))
	return state()


func puppet_cues(p: Puppet) -> void:
	RifleCues.run(p, self)


# --- scoreboard ---

func add_board() -> void:
	var panel := RifleLook.box(Vector3(0.78, 0.56, 0.025), RifleLook.timber())
	panel.transform = Transform3D(Basis.looking_at(-(Vector3(0, BOARD_AT.y + 0.6, 0) - BOARD_AT)), BOARD_AT)
	add_child(panel)
	var face := RifleLook.box(Vector3(0.74, 0.52, 0.004), RifleLook.paint(Color(0.1, 0.13, 0.12)), Vector3(0, 0, 0.0135))
	panel.add_child(face)
	board.pixel_size = 0.0012
	board.font_size = 40
	board.outline_size = 0
	board.position = Vector3(0, 0, 0.017)
	board.modulate = Color(0.95, 0.93, 0.85)
	panel.add_child(board)


func add_empty_tag() -> void:
	empty_tag.text = "empty: hold front hand here"
	empty_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	empty_tag.font_size = 32
	empty_tag.outline_size = 8
	empty_tag.pixel_size = 0.0007
	empty_tag.modulate = Color(1.0, 0.8, 0.4)
	empty_tag.visible = false
	add_child(empty_tag)


func ammo_line() -> String:
	if action.rounds() == 0 and front_state != "reload":
		return "EMPTY: hold the front hand\nunder the magazine"
	var bolt := action.kind == "bolt" and not action.chambered and action.mag > 0
	return "ammo %d+%d%s" % [action.mag, 1 if action.chambered else 0, "  (work the bolt)" if bolt else ""]


func refresh_board() -> void:
	var lines := ["RANGE   level %d" % world.level, "score %d   best %d" % [world.score, world.best]]
	match world.phase:
		"idle":
			if not (game and game.quiet):
				lines.append("both triggers or the START gong" if not world.played else "round over: %d of %d\nboth triggers or the gong again" % [world.hits, world.launched])
		"stage":
			lines.append("%s   %d / %d" % [RifleWorld.STAGES[world.stage].to_upper(), world.stage_hits, world.stage_count])
		"break":
			lines.append("next: %s" % RifleWorld.STAGES[world.stage + 1].to_upper())
	lines.append(ammo_line())
	if world.last.has("lead"):
		lines.append("last: " + RifleWorld.miss_words(world.last))
	elif world.last.has("points"):
		lines.append("last: %s +%d" % [world.last.target, world.last.points])
	board.text = "\n".join(lines)
