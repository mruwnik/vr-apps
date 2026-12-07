extends App

const BatScript := preload("res://siege/bat.gd")
const BOARD_AT := Vector3(1.4, 1.6, -0.9)
const BOARD_REFRESH_S := 0.2
const SCHEMA := [
	{"key": "game", "type": "action", "options": ["lob", "new game"], "label": "game"},
	{"key": "bat_radius", "type": "float", "default": 0.05, "min": 0.02, "max": 0.15, "step": 0.005, "label": "bat radius m", "group": "bat"},
	{"key": "bat_length", "type": "float", "default": 0.7, "min": 0.3, "max": 1.2, "step": 0.05, "label": "bat length m", "group": "bat"},
	{"key": "hand", "type": "choice", "default": "right", "options": ["left", "right"], "label": "bat hand", "group": "bat"},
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


func _ready() -> void:
	super()
	atmosphere = SiegeAtmosphere.new(rig.environment, $Sun)
	add_child(atmosphere)
	view.build(world)
	add_board()
	http.panel = "res://siege/panel.html"
	http.route("/hit", hit)
	declare(SCHEMA + [SiegeAtmosphere.setting(), SiegeAtmosphere.quality_setting()])


func _physics_process(delta: float) -> void:
	bat.sample(delta)
	world.player = rig.camera.global_position
	world.step(delta, bat.motion())
	for e: Dictionary in world.events:
		log_event(e)
	view.play(world.events)
	world.events.clear()
	board_age += delta
	if board_age > BOARD_REFRESH_S:
		board_age = 0.0
		refresh_board()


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
	refresh_board()


func act(key: String, value: String) -> void:
	if key != "game":
		return
	if value == "lob":
		world.lob()
	elif value == "new game":
		world.new_game()
		refresh_board()


func status() -> Dictionary:
	return {"score": world.score, "hits": world.hits, "kills": world.kills, "wall": world.wall_alive(), "over": world.over(),
			"catapults": "%d / %d" % [world.alive().size(), world.catapults.size()], "time": snappedf(world.time, 1.0), "barrels": world.barrels.filter(func(b: Dictionary) -> bool: return b.alive).size(),
			"bombs": world.bombs.size()}.merged(atmosphere.status())


# For the next session's evidence: every contact, and how close each unhit bomb came to the bat.
func log_event(e: Dictionary) -> void:
	match e.kind:
		"hit":
			bat.pulse()
			print("siege hit bomb %d at %.0f%% along the bat, bat %.1f m/s, out %.1f m/s %s" % [e.id, 100.0 * e.u, e.bat_ms, e.out.length(), SiegeWorld.arr(e.out)])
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
	board.font_size = 40
	board.position = Vector3(0, 0, 0.02)
	board.modulate = Color(0.85, 0.95, 0.8)
	panel.add_child(board)


func refresh_board() -> void:
	var foe := "catapults %d standing" % world.alive().size()
	board.text = "SIEGE\nscore %d\nwall %d / %d\n%s\n%s" % [
			world.score, world.wall_alive(), SiegeWorld.WALL_SEGMENTS, foe, "GAME OVER\nnew game on the page" if world.over() else "hits %d" % world.hits]
