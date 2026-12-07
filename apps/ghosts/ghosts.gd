extends App

const ClubScript := preload("res://ghosts/club.gd")
const BEST := "user://ghosts_best.json"
const BOARD_AT := Vector3(1.4, 1.6, -0.9)
const BOARD_REFRESH_S := 0.2
const FRAME_S := 1.0 / 90.0
# Round lengths in seconds: a timed round goes on through knockdowns (GhostWorld.KNOCKDOWN_POINTS).
const ROUNDS := {"2 min": 120.0, "3 min": 180.0, "5 min": 300.0, "endless": 0.0}
const PULSES :={"parry": 1.0, "banish": 0.8, "whack": 0.6, "pass": 0.15, "hurt": 1.0}
const SCHEMA := [
	{"key": "hand", "type": "choice", "options": ["right", "left"], "default": "dominant", "label": "club hand"},
	{"key": "missile_speed", "type": "float", "min": 5.0, "max": 14.0, "step": 0.5, "default": 8.0, "label": "wisp speed m/s"},
	{"key": "telegraph", "type": "float", "min": 0.3, "max": 1.2, "step": 0.05, "default": 0.6, "label": "telegraph s"},
	{"key": "round", "type": "choice", "options": ["2 min", "3 min", "5 min", "endless"], "default": "3 min", "label": "round (endless: until health runs out)"},
	{"key": "health", "type": "int", "min": 0, "max": 10, "step": 1, "default": 10, "label": "health (0 = practice)"},
	{"key": "haptics", "type": "bool", "default": true},
	GameFlow.ACTION,
]
const HOWTO := """HOW TO PLAY
The wand in your club hand is a club.
Parry a ghost's raised arm as it swings:
it reels and shows its core.
Swing hard through the core to banish it.
Bat wisps back at the ghosts."""
const HOWTO_AT := Vector3(-1.35, 1.5, -0.95)

@onready var view: Node3D = $View

var world := GhostWorld.new()
var club := ClubScript.new()
var lantern := Node3D.new()
var board := Label3D.new()
var board_age := 0.0
var head_override: Variant = null
var game: GameFlow
var howto := HowToCard.new(HOWTO)
var kcal_at := 0.0


func _ready() -> void:
	super()
	view.world = world
	view.lantern = lantern
	view.attach_flash(rig.camera)
	add_lantern()
	add_board()
	http.panel = "res://ghosts/panel.html"
	http.route("/world", func(_q: Dictionary) -> Dictionary: return world.state())
	http.route("/swing", swing)
	http.route("/head", head)
	declare(SCHEMA + [HowToCard.SETTING])
	game = GameFlow.adopt(self)
	howto.follow(settings, game)
	add_child(howto)
	howto.face_from(HOWTO_AT)
	game.started.connect(func() -> void:
		kcal_at = kcal()
		world.new_game()
		refresh_board())


func _physics_process(delta: float) -> void:
	club.sample(delta)
	if game.state != "playing":
		return
	advance(delta, club.motion())
	if world.over():
		howto.learned()
		var timed := world.round_s > 0.0
		var t := int(world.elapsed)
		game.finish("%s  score %d  %s\nwave %d   banished %d   knocked down %d\n%.0f kcal  %d:%02d" % [
				"ROUND OVER" if timed else "GAME OVER", world.score, Best.verdict(BEST, best_key(), world.score), world.wave,
				world.tally.get("banish", 0), world.tally.get("knockdown", 0), maxf(kcal() - kcal_at, 0.0), t / 60, t % 60])
		refresh_board()


# Endless keeps its old key; each round length has its own best.
func best_key() -> String:
	return "score" if world.round_s <= 0.0 else "score %s" % settings.values.round


func kcal() -> float:
	return workout.effort.kcal if workout else 0.0


func advance(delta: float, motion: Dictionary) -> Array:
	world.player = head_override if head_override != null else rig.camera.global_position
	world.step(delta, motion)
	for e: Dictionary in world.events:
		club.pulse(PULSES.get(e.kind, 0.0))
	view.play(world.events)
	var played := world.events.duplicate()
	world.events.clear()
	board_age += delta
	if board_age > BOARD_REFRESH_S:
		board_age = 0.0
		refresh_board()
	return played


# --- settings ---

func apply_settings() -> void:
	var v := settings.values
	world.missile_base = v.missile_speed
	world.telegraph_base = v.telegraph
	world.round_s = ROUNDS[v.round]
	if world.max_health != v.health:
		world.set_max_health(v.health)
	club.haptics = v.haptics
	attach()
	refresh_board()


func act(key: String, value: String) -> void:
	game.act(key, value)


func status() -> Dictionary:
	var s := world.state()
	return {"score": s.score, "combo": s.combo, "wave": s.wave,
			"health": "practice" if s.practice else "%d/%d%s" % [s.health, s.max_health, "  GAME OVER" if s.over else ""],
			"ghosts": s.ghosts.size(), "wisps": s.missiles.size()}.merged(game.status())


func attach() -> void:
	club.rig = rig
	var club_hand: XRController3D = rig.right if settings.values.hand == "right" else rig.left
	var lamp_hand: XRController3D = rig.left if settings.values.hand == "right" else rig.right
	if club.get_parent() == club_hand:
		return
	for node: Node3D in [club, lantern]:
		if node.get_parent():
			node.get_parent().remove_child(node)
	club.history.clear()
	club_hand.add_child(club)
	lamp_hand.add_child(lantern)
	for h in [rig.left, rig.right]:
		h.get_node("Mesh").visible = false


func add_lantern() -> void:
	var light := OmniLight3D.new()
	light.omni_range = GhostSim.LANTERN_M
	light.light_color = Color(1.0, 0.75, 0.4)
	light.light_energy = 2.0
	lantern.add_child(light)
	var glow := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = 0.05
	mesh.height = 0.1
	mesh.material = view.glow(Color(1.0, 0.8, 0.45))
	glow.mesh = mesh
	glow.position = Vector3(0.0, 0.0, -0.08)
	lantern.add_child(glow)


func puppet_cues(p: Puppet) -> void:
	GhostCues.run(p, self)


# --- routes ---

func vec(s: String) -> Vector3:
	var p := s.split(",")
	return Vector3(float(p[0]), float(p[1]), float(p[2])) if p.size() == 3 else Vector3.ZERO


# A club head moving from `from` to `to` in `ms`, one frame at a time; `across=1` lays the club along x.
func swing(q: Dictionary) -> Dictionary:
	var a := vec(q.get("from", ""))
	var b := vec(q.get("to", ""))
	var seconds := maxf(float(q.get("ms", 100)) / 1000.0, FRAME_S)
	var basis := Basis(Vector3.UP, PI / 2.0) if q.get("across", "") == "1" else Basis.IDENTITY
	var frames := roundi(seconds / FRAME_S)
	var kinds: Array = []
	for i in frames:
		var motion := {"from": Transform3D(basis, a.lerp(b, float(i) / frames)), "to": Transform3D(basis, a.lerp(b, float(i + 1) / frames)), "vel": (b - a) / seconds}
		kinds.append_array(advance(FRAME_S, motion).map(func(e: Dictionary) -> String: return e.kind))
	return {"frames": frames, "events": kinds, "score": world.score, "health": world.health}


func head(q: Dictionary) -> Dictionary:
	head_override = Vector3(float(q.x), float(q.get("y", 1.5)), float(q.get("z", 0.0))) if q.has("x") else null
	return {"head": head_override}


# --- scoreboard ---

func add_board() -> void:
	var panel := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.9, 0.7, 0.03)
	mesh.material = view.flat(Color(0.06, 0.07, 0.08))
	panel.mesh = mesh
	panel.transform = Transform3D(Basis.looking_at(BOARD_AT - Vector3(0, BOARD_AT.y, 0)), BOARD_AT)
	add_child(panel)
	board.pixel_size = 0.0017
	board.font_size = 40
	board.position = Vector3(0, 0, 0.02)
	board.modulate = Color(0.8, 0.9, 1.0)
	panel.add_child(board)


func refresh_board() -> void:
	var life := "practice" if world.max_health == 0 else "health %d / %d" % [world.health, world.max_health]
	var left := int(ceilf(maxf(world.round_s - world.elapsed, 0.0)))
	var clock := "   %d:%02d" % [left / 60, left % 60] if world.round_s > 0.0 else ""
	board.text = "GHOSTS%s\nscore %d   best %d\nwave %d  combo %d\n%s%s" % [clock, world.score, Best.of(BEST, best_key()), world.wave, world.combo, life,
			"\nOVER" if world.over() else ""]
