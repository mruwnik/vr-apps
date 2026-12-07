extends App

const BatScript := preload("res://siege/bat.gd")
# About 35 degrees right of straight ahead, beside the bombs' arc rather than in it.
const BOARD_AT := Vector3(1.6, 1.75, -1.4)
const BEST_PATH := "user://siege_best.json"
const HOWTO := """HOW TO PLAY
The wand is a bat from its ring out: hold it like a club.
Swing through incoming bombs to send them back
at the catapults and their powder barrels.
A bomb that blows up near you crumbles the wall.
Bat the practice bomb back to start."""
const BOARD_REFRESH_S := 0.2
const SCHEMA := [
	{"key": "bat_radius", "type": "float", "default": 0.05, "min": 0.02, "max": 0.15, "step": 0.005, "label": "bat radius m", "group": "bat"},
	{"key": "bat_length", "type": "float", "default": 0.7, "min": 0.3, "max": 1.2, "step": 0.05, "label": "bat length m", "group": "bat"},
	{"key": "hand", "type": "choice", "default": "dominant", "options": ["left", "right"], "label": "bat hand", "group": "bat"},
	{"key": "haptics", "type": "bool", "default": true, "label": "haptics", "group": "bat"},
	{"key": "period", "type": "float", "default": 4.0, "min": 1.5, "max": 8.0, "step": 0.5, "label": "each catapult lobs every s", "group": "bombs"},
	{"key": "scatter", "type": "float", "default": 0.9, "min": 0.0, "max": 2.0, "step": 0.05, "label": "aim scatter m", "group": "bombs"},
	{"key": "flight", "type": "float", "default": 2.0, "min": 1.0, "max": 3.5, "step": 0.1, "label": "flight s", "group": "bombs"},
	{"key": "flight_spread", "type": "float", "default": 0.6, "min": 0.0, "max": 1.5, "step": 0.1, "label": "flight spread +-s", "group": "bombs"},
	{"key": "wild", "type": "float", "default": 0.15, "min": 0.0, "max": 1.0, "step": 0.05, "label": "share of wild lobs", "group": "bombs"},
	{"key": "fuse_extra", "type": "float", "default": 1.5, "min": 0.5, "max": 4.0, "step": 0.1, "label": "extra fuse s", "group": "bombs"},
	{"key": "distance", "type": "float", "default": 30.0, "min": 15.0, "max": 60.0, "step": 1.0, "label": "catapult m (+-30%)", "group": "catapults"},
	{"key": "catapults", "type": "int", "default": 1, "min": 1, "max": 8, "step": 1, "label": "catapults at start", "group": "catapults"},
	{"key": "catapults_max", "type": "int", "default": 5, "min": 1, "max": 8, "step": 1, "label": "catapults at most", "group": "catapults"},
	{"key": "ramp_s", "type": "float", "default": 40.0, "min": 10.0, "max": 300.0, "step": 5.0, "label": "one more catapult every s", "group": "catapults"},
	{"key": "spread_deg", "type": "float", "default": 45.0, "min": 0.0, "max": 90.0, "step": 5.0, "label": "catapults within +-deg", "group": "catapults"},
]

@onready var view: Node3D = $View

var world := SiegeWorld.new()
var bat := BatScript.new()
var board := Label3D.new()
var board_age := 0.0
var atmosphere: SiegeAtmosphere
var best := 0
var new_best := false
var game: GameFlow
var howto := HowToCard.new(HOWTO)
var results: Results


func _ready() -> void:
	super()
	atmosphere = SiegeAtmosphere.new(rig.environment, $Sun)
	add_child(atmosphere)
	view.build(world)
	add_board()
	add_child(howto)
	howto.face_from(Vector3(-1.7, 1.8, -1.3))
	http.panel = "res://siege/panel.html"
	http.route("/hit", hit)
	best = Best.of(BEST_PATH, "score")
	declare([GameFlow.action(["lob"])] + SCHEMA + [SiegeAtmosphere.setting(), SiegeAtmosphere.quality_setting(), HowToCard.SETTING])
	game = GameFlow.adopt(self, "play")
	game.started.connect(start)
	game.stopped.connect(new_game)
	results = Results.adopt(self, game)
	# A circuit's break or end card: no practice bomb inviting a round.
	game.quiet_changed.connect(func(on: bool) -> void:
		howto.visible = settings.values.howto and not on
		if on and not world.started:
			world.bombs.clear())


func _physics_process(delta: float) -> void:
	bat.sample(delta)
	board_age += delta
	if board_age > BOARD_REFRESH_S:
		board_age = 0.0
		refresh_board()
	if paused() or (game.quiet and not world.started):
		return
	world.player = rig.camera.global_position
	var was_over := world.over()
	world.step(delta, bat.motion())
	# Batting a practice bomb back starts the game too.
	if world.started and not world.over() and game.state != "playing":
		game.start()
	if world.over() and not was_over:
		new_best = Best.offer(BEST_PATH, "score", world.score)
		best = maxi(best, world.score)
		results.finish_lines("GAME OVER\nscore %d   %s\nheld %d s, %d returned\n%d catapults wrecked" % [world.score,
				"NEW BEST" if new_best else "best %d" % best, roundi(world.time), world.hits, world.kills], world.time,
				"success" if new_best else "down")
	for e: Dictionary in world.events:
		log_event(e)
	view.play(world.events)
	world.events.clear()


# --- settings ---

func apply_settings() -> void:
	var v := settings.values
	world.set_distance(v.distance)
	world.period = v.period
	world.scatter = v.scatter
	world.flight = v.flight
	world.flight_spread = v.flight_spread
	world.wild = v.wild
	world.fuse_extra = v.fuse_extra
	world.catapults_start = v.catapults
	world.catapults_max = maxi(v.catapults_max, v.catapults)
	world.ramp_s = v.ramp_s
	world.spread_deg = v.spread_deg
	bat.haptics = v.haptics
	bat.resize(v.bat_radius, v.bat_length)
	atmosphere.select(v.sky)
	atmosphere.set_quality(v.quality, get_viewport())
	attach_bat()
	howto.visible = v.howto
	refresh_board()


func act(key: String, value: String) -> void:
	if game.act(key, value):
		return
	if key == "game" and value == "lob":
		world.lob()


func start() -> void:
	if world.over():
		new_game()
	world.start()
	refresh_board()


func new_game() -> void:
	world.new_game()
	new_best = false
	refresh_board()


# Nothing flies while the headset is off the head or the session is in the background.
func paused() -> bool:
	if not rig.xr_on:
		return false
	var head := XRServer.get_tracker(&"head") as XRPositionalTracker
	var pose: XRPose = head.get_pose(&"default") if head else null
	return rig.session != "focussed" or pose == null or not pose.has_tracking_data


func status() -> Dictionary:
	return game.status().merged({"started": world.started, "paused": paused(), "best": best, "score": world.score, "hits": world.hits, "kills": world.kills, "wall": world.wall_alive(), "over": world.over(),
			"catapults": "%d / %d" % [world.alive().size(), world.catapults.size()], "time": snappedf(world.time, 1.0), "barrels": world.barrels.filter(func(b: Dictionary) -> bool: return b.alive).size(),
			"bombs": world.bombs.size()}).merged(atmosphere.status())


# For the next session's evidence: every contact, and how close each unhit bomb came to the bat.
func log_event(e: Dictionary) -> void:
	match e.kind:
		"hit":
			bat.pulse()
			sfx.play("thud", e.pos, 0.6)
			if settings.values.howto:
				settings.change({"howto": false})
			print("siege hit bomb %d at %.0f%% along the bat, bat %.1f m/s, out %.1f m/s %s" % [e.id, 100.0 * e.u, e.bat_ms, e.out.length(), SiegeWorld.arr(e.out)])
		"near_miss":
			print("siege near miss bomb %d: %s" % [e.id, e.words])
		"miss":
			print("siege miss bomb %d, closest %s" % [e.id, "%.3f m" % e.gap if e.gap < INF else "bat untracked"])


func attach_bat() -> void:
	bat.rig = rig
	var hand: XRController3D = rig.right if settings.values.hand == "right" else rig.left
	if bat.get_parent() == hand:
		return
	if bat.get_parent():
		bat.get_parent().remove_child(bat)
		bat.sampled = false
	hand.add_child(bat)
	for h in [rig.left, rig.right]:
		h.get_node("Mesh").visible = h != hand


func puppet_cues(p: Puppet) -> void:
	SiegeCues.run(p, self)


# Headless: bats the nearest bomb back as if the bat moved at (vx, vy, vz).
func hit(q: Dictionary) -> Dictionary:
	return world.hit_nearest(Vector3(float(q.get("vx", 0)), float(q.get("vy", 0)), float(q.get("vz", 0))))


# --- scoreboard ---

func add_board() -> void:
	var panel := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.9, 0.7, 0.03)
	mesh.material = SiegeLook.dark_timber()
	panel.mesh = mesh
	panel.transform = Transform3D(Basis.looking_at(BOARD_AT - Vector3(0, BOARD_AT.y, 0)), BOARD_AT)
	add_child(panel)
	board.pixel_size = 0.0017
	board.font_size = 44
	board.position = Vector3(0, 0, 0.02)
	board.modulate = Color(1.0, 0.97, 0.85)
	board.outline_size = 8
	panel.add_child(board)


func refresh_board() -> void:
	board.text = board_text()


func board_text() -> String:
	if world.over():
		return "GAME OVER\nscore %d   best %d" % [world.score, best]
	if not world.started:
		return "SIEGE\nbest %d" % best if game and game.quiet else "SIEGE\nbat the practice bomb\nback to start\nbest %d" % best
	return "score %d   best %d\nwall %d / %d\ncatapults %d standing\nreturned %d%s" % [world.score, best, world.wall_alive(), SiegeWorld.WALL_SEGMENTS,
			world.alive().size(), world.hits, "\nPAUSED" if paused() else ""]
