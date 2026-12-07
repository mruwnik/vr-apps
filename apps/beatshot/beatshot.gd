extends App

const PistolScript := preload("res://beatshot/pistol.gd")
const View := preload("res://beatshot/view.gd")
const MAPS := "res://beatshot/maps/"
const FORMAT := "beatshot/3"
# tools/addsong.py drops maps in while the game runs; the song list picks them up this often.
const RESCAN_S := 2.0
const STANCE := Vector3(0, 1.5, 0)
const DESK_HEAD := Vector3(0, 1.6, 0)
const HAND_X := 0.2
# Low in front, below where targets fly (gunners' chests are ~3 deg under the horizon, the board ~20), tilted to the eye.
const BOARD_AT := Vector3(0, 0.6, -2.5)
const BOARD_TILT_DEG := 25.0
const BOARD_REFRESH_S := 0.2
const PULSE_POWER := 4.0
const HOWTO := """HOW TO PLAY
A pistol in each hand: the trigger fires.
Shoot each target as it lands, on the beat:
on time scores most and builds the combo.
Dodge bolts, duck bars, lean round walls."""
const HOWTO_AT := Vector3(-1.35, 1.1, -1.1)

@onready var view: Node3D = $View

var world := BeatshotWorld.new()
var game: GameFlow
var howto := HowToCard.new(HOWTO)
var results: Results
var played := ""
var music := Music.new()
var pistols: Array[Node3D] = []
var board := Label3D.new()
var board_age := 0.0
var head_override: Variant = null
var rescan_age := 0.0
# Song time while a song plays; otherwise it keeps running from where it was, so shots between songs still fly.
var clock := 0.0


func _ready() -> void:
	super()
	holds_pistols = true
	add_child(music)
	view.world = world
	add_pistols()
	add_board()
	http.route("/world", func(_q: Dictionary) -> Dictionary: return world.state(clock))
	http.route("/shoot", shoot)
	http.route("/head", set_head)
	declare(schema())
	game = GameFlow.adopt(self)
	game.count_start = true
	howto.follow(settings, game)
	add_child(howto)
	howto.face_from(HOWTO_AT)
	howto.scale = Vector3.ONE * HowToCard.FAR_SCALE
	SongPicker.adopt(self, game)
	results = Results.adopt(self, game)
	game.started.connect(start)
	game.stopped.connect(music.stop)


static func schema() -> Array:
	return [
		GameFlow.action(),
		HowToCard.SETTING,
		{"key": "song", "type": "choice", "label": "song (next play)", "default": "warmup-100", "options": SongMaps.songs(DirAccess.get_files_at(MAPS)),
				"names": SongMaps.titles(SongMaps.songs(DirAccess.get_files_at(MAPS)))},
		{"key": "difficulty", "type": "choice", "label": "difficulty (next play)", "default": "normal", "options": SongMaps.DIFFICULTIES,
				"note": "easy: a target every 2nd to 4th beat · normal: every beat, doubles when loud · hard: off-beats and half beats at the peaks"},
		{"key": "no_fail", "type": "bool", "label": "no fail (health never runs out)", "default": true},
		{"key": "rail", "type": "float", "label": "rail speed m per beat (0 = stand still)", "min": 0.0, "max": 1.5, "step": 0.25, "default": 1.0},
		{"key": "challenge", "type": "bool", "label": "challenge: a target takes only the gun of its colour", "default": false},
		{"key": "bolt_speed", "type": "float", "label": "enemy bolt speed m/s", "min": 3.0, "max": 12.0, "step": 0.5, "default": 6.0},
		{"key": "latency_ms", "type": "float", "label": "latency ms (every rhythm game)", "min": -200.0, "max": 200.0, "step": 5.0, "default": 0.0, "shared": true},
	] + View.settings_schema()


func rescan() -> void:
	var songs := SongMaps.songs(DirAccess.get_files_at(MAPS))
	var e := settings.entry("song")
	if songs == e.options:
		return
	e.options = songs
	e.names = SongMaps.titles(songs)
	apply_settings()


func act(key: String, value: String) -> void:
	game.act(key, value)


func status() -> Dictionary:
	var t := music.time()
	return {"song": song_name(), "time": snappedf(t, 0.1),
			"beat": world.beats.bsearch(t, false) - 1, "score": world.score,
			"health": "no fail" if world.practice else "%d/%d" % [world.health, BeatshotWorld.START_HEALTH],
			"combo": "x%d (%d)" % [BeatJudge.combo_mult(world.streak), world.streak],
			"kills": world.kills, "escaped": world.escaped, "dodged": world.dodged, "rail": snappedf(world.rail, 0.01), "timing": world.last_timing, "over": world.over()}.merged(game.status())


func _process(delta: float) -> void:
	tick(delta)
	for p in pistols:
		p.pulse(pulse())
	rescan_age += delta
	if rescan_age > RESCAN_S:
		rescan_age = 0.0
		rescan()
	board_age += delta
	if board_age > BOARD_REFRESH_S:
		board_age = 0.0
		refresh_board()


func tick(delta: float) -> float:
	clock = music.time() if music.playing else clock + delta
	if music.playing:
		step(clock, delta)
	elif game and game.state == "playing":
		howto.learned()
		results.finish(world.tally().merged({"headline": "GAME OVER" if world.over() else "SONG COMPLETE", "failed": world.over(), "slug": settings.values.song,
				"song": song_name(), "difficulty": settings.values.difficulty,
				"seconds": minf(clock, music.duration)}))
	drain()
	view.sync(pulse(), clock, delta)
	return clock


func step(t: float, delta: float) -> void:
	if t > music.duration or world.over():
		music.stop()
		return
	world.step(t, delta, head())


# World events go to the view; it times effects itself (a kill's `at` is when the bullet arrives).
func drain() -> void:
	for e: Dictionary in world.happened:
		view.on_event(e)
	world.happened.clear()


func pulse() -> float:
	return pow(1.0 - music.beat_phase(), PULSE_POWER) if music.playing else 0.0


func head() -> Vector3:
	if head_override != null:
		return head_override
	return rig.camera.global_position if get_viewport().use_xr else DESK_HEAD


# --- settings ---

func apply_settings() -> void:
	var v := settings.values
	world.bolt_speed = v.bolt_speed
	world.practice = v.no_fail
	world.hands_matter = v.challenge
	world.rail_m_per_beat = v.rail
	music.latency_offset = v.latency_ms / 1000.0
	view.apply(v)
	refresh_board()


# --- play ---

func load_map(slug: String, difficulty: String) -> Dictionary:
	var file := SongMaps.file(slug, difficulty, DirAccess.get_files_at(MAPS))
	var map: Variant = JSON.parse_string(FileAccess.get_file_as_string(MAPS + file)) if file else null
	if not map is Dictionary or map.get("format") != FORMAT:
		push_error("beatshot: %s is not a %s map; regenerate it with tools/beatshotmap.py" % [file if file else slug, FORMAT])
		return {}
	return map


func start() -> void:
	var slug: String = settings.values.song
	var map := load_map(slug, settings.values.difficulty)
	if map.is_empty() or not music.load_song(slug):
		push_error("beatshot: no song or map for %s" % slug)
		return
	world.beats = music.beats
	played = SongMaps.shown(settings)
	apply_settings()
	world.new_game(map.events, music.bpm if music.bpm > 0.0 else map.bpm, head())
	game.beat_s = world.beat_s
	music.play(0.0)


# --- hands and headless stand-ins ---

func add_pistols() -> void:
	for hand: XRController3D in [rig.left, rig.right]:
		var p := PistolScript.new()
		hand.add_child(p)
		p.fired.connect(on_fired)
		pistols.append(p)
		hand.get_node("Mesh").visible = false


func on_fired(hand: XRController3D, origin: Vector3, dir: Vector3) -> Dictionary:
	for p in pistols:
		if p.get_parent() == hand:
			p.buzz()
	return fire("l" if hand == rig.left else "r", origin, dir)


# Every pull, playing or not, goes to the world, so the view shows the bullet and what it did.
func fire(side: String, origin: Vector3, dir: Vector3) -> Dictionary:
	var r := world.shoot(side, origin, dir, clock)
	print("shot %s t=%.3f %s from %s dir %s" % [side, clock, r, origin, dir])
	return r


# /shoot?hand=l|r&yaw=&pitch= fires from beside the stance; &at=next aims at that hand's nearest live target instead.
func shoot(q: Dictionary) -> Dictionary:
	var hand: String = "l" if str(q.get("hand", "r")).begins_with("l") else "r"
	var origin := world.centre + STANCE + Vector3(-HAND_X if hand == "l" else HAND_X, 0, 0)
	var dir := Basis.from_euler(Vector3(deg_to_rad(float(q.get("pitch", 0))), deg_to_rad(float(q.get("yaw", 0))), 0)) * Vector3.FORWARD
	if q.get("at", "") == "next":
		var mine := world.targets().filter(func(th: Dictionary) -> bool: return th.hand == hand or not world.hands_matter)
		mine.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.t < b.t)
		if not mine.is_empty():
			dir = (mine[0].pos - origin).normalized()
	return fire(hand, origin, dir).merged({"score": world.score, "time": clock})


func set_head(q: Dictionary) -> Dictionary:
	if q.has("clear"):
		head_override = null
	else:
		var h := head()
		head_override = Vector3(float(q.get("x", h.x)), float(q.get("y", h.y)), float(q.get("z", h.z)))
	return {"head": BeatshotWorld.arr(head())}


# --- scoreboard ---

func add_board() -> void:
	board.pixel_size = 0.0035
	board.font_size = 44
	board.outline_size = 16
	board.modulate = Color(1.0, 0.93, 0.8)
	board.outline_modulate = Color(0.17, 0.16, 0.42)
	add_child(board)
	HowToCard.back(board)


func refresh_board() -> void:
	board.transform = Transform3D(Basis(Vector3.RIGHT, -deg_to_rad(BOARD_TILT_DEG)), world.centre + BOARD_AT)
	var mult := BeatJudge.combo_mult(world.streak)
	var status := "GAME OVER" if world.over() else ("no fail" if world.practice else "health %d / %d" % [world.health, BeatshotWorld.START_HEALTH])
	board.text = "%s\nscore %d\ncombo x%d  (%d)  %s\n%s" % [song_name(), world.score, mult, world.streak, world.last_timing, status]


# The song played (it stays until the next play, as a HUD pick waits for it), else the one picked.
func song_name() -> String:
	return played if game and game.state != "idle" and played != "" else SongMaps.shown(settings)
