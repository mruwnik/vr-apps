extends App
# Weave: a rhythm shooter on a rail where the dodging is the dance. Enemies land on the beat and fire glowing bullets
# that arrive on later beats; lean, duck and weave through them and the bars and walls, and shoot back with a pistol
# in each hand. Rules in README.md; the level format and generator in tools/weavemap.py.

const MET_CAP := 8.5
const View := preload("res://weave/view.gd")
const MAPS := "res://weave/maps/"
const RESCAN_S := 2.0
const DESK_HEAD := Vector3(0, 1.6, 0)
const BOARD_AT := Vector3(0, -1.0, -2.4)
const BOARD_TILT_DEG := 30.0
const BOARD_REFRESH_S := 0.2
const PULSE_POWER := 4.0
const HOWTO := """HOW TO PLAY
A pistol in each hand: the trigger fires.
Shoot enemies as they land, on the beat.
Lean, duck and weave out of their slow bullets,
under bars and round walls."""
const HOWTO_AT := Vector3(-1.35, 1.1, -1.1)

@onready var view: Node3D = $View

var world := WeaveWorld.new()
var music := Music.new()
var game: GameFlow
var howto := HowToCard.new(HOWTO)
var results: Results
var played := ""
var guns: Array[WeaveGun] = []
var board := Label3D.new()
var board_age := 0.0
var head_override: Variant = null
var rescan_age := 0.0
var map: Dictionary = {}
# Song time while a song plays; otherwise it keeps running from where it was, so shots between songs still fly.
var clock := 0.0


func _ready() -> void:
	super()
	holds_pistols = true
	add_child(music)
	view.world = world
	add_guns()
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
				"note": "easy: slow bullets, leans of 35 cm, ducks of 40 cm · normal: 42 cm leans, 50 cm ducks · hard: fast bullets, quick 50 cm leans, 60 cm ducks"},
		{"key": "no_fail", "type": "bool", "label": "no fail (an empty shield never ends the song)", "default": true},
		{"key": "rail", "type": "float", "label": "rail speed m per beat (0 = stand still)", "min": 0.0, "max": 1.5, "step": 0.25, "default": 1.0},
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
	return {"song": song_name(), "time": snappedf(t, 0.1), "score": world.score,
			"shield": "%d/%d" % [world.shield, WeaveWorld.SHIELD], "downs": world.downs,
			"combo": "x%d (%d)" % [BeatJudge.combo_mult(world.streak), world.streak], "kills": world.kills, "escaped": world.escaped,
			"dodged": world.dodged, "hurts": world.hurts, "accuracy": "%d%%" % roundi(world.accuracy() * 100.0),
			"timing": world.last_timing, "rail": snappedf(world.rail, 0.01), "over": world.over()}.merged(game.status())


func _process(delta: float) -> void:
	tick(delta)
	for g in guns:
		g.pulse(pulse())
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
		results.finish(world.tally().merged({"headline": "SHIELD DOWN" if world.over() else "SONG COMPLETE", "failed": world.over(), "slug": settings.values.song,
				"song": song_name(), "difficulty": settings.values.difficulty,
				"seconds": minf(clock, music.duration)}))
	for e: Dictionary in world.happened:
		view.on_event(e)
	world.happened.clear()
	view.sync(pulse(), clock, delta)
	return clock


func step(t: float, delta: float) -> void:
	if t > music.duration or world.over():
		music.stop()
		return
	world.step(t, delta, head())
	# A crouch held under a bar is leg work the head's stillness hides; the stance is the standing height (house rule:
	# legs really work, so the 8.5 cap).
	var hold := Effort.crouch_hold(world.stance.y - head().y)
	if hold > 0.0:
		workout.met_hint(minf(workout.motion_met() + hold, MET_CAP))


func pulse() -> float:
	return pow(1.0 - music.beat_phase(), PULSE_POWER) if music.playing else 0.0


func head() -> Vector3:
	if head_override != null:
		return head_override
	return rig.camera.global_position if get_viewport().use_xr or rig.puppet.drives() else DESK_HEAD


func apply_settings() -> void:
	var v := settings.values
	world.no_fail = v.no_fail
	world.rail_m_per_beat = v.rail
	music.latency_offset = v.latency_ms / 1000.0
	view.apply(v)
	refresh_board()


func load_map(slug: String, difficulty: String) -> Dictionary:
	var file := SongMaps.file(slug, difficulty, DirAccess.get_files_at(MAPS))
	var m: Variant = JSON.parse_string(FileAccess.get_file_as_string(MAPS + file)) if file else null
	if not m is Dictionary or m.get("format") != WeaveWorld.FORMAT:
		push_error("weave: %s is not a %s map; regenerate it with tools/weavemap.py" % [file if file else slug, WeaveWorld.FORMAT])
		return {}
	return m


func start() -> void:
	var slug: String = settings.values.song
	map = load_map(slug, settings.values.difficulty)
	if map.is_empty() or not music.load_song(slug):
		push_error("weave: no song or map for %s" % slug)
		return
	world.beats = music.beats
	played = SongMaps.shown(settings)
	apply_settings()
	world.new_game(map.events, music.bpm if music.bpm > 0.0 else map.bpm, head())
	game.beat_s = world.beat_s
	rig.puppet.memo.clear()
	music.play(0.0)


func add_guns() -> void:
	for hand: XRController3D in [rig.left, rig.right]:
		var g := WeaveGun.new(WeaveLook.MINT if hand == rig.left else WeaveLook.ICE)
		hand.add_child(g)
		g.fired.connect(func(h: XRController3D, origin: Vector3, dir: Vector3) -> void: fire("l" if h == rig.left else "r", origin, dir))
		guns.append(g)
		hand.get_node("Mesh").visible = false
	# The guns are the hands: no common Hands get drawn.
	guns[0].add_to_group("hands")


# Every pull, playing or not, goes to the world, so the view shows the bullet and what it did.
func fire(side: String, origin: Vector3, dir: Vector3) -> Dictionary:
	var r := world.shoot(side, origin, dir, clock)
	print("shot %s t=%.3f %s" % [side, clock, r])
	return r


# /shoot?hand=l|r&yaw=&pitch= fires from beside the head; &at=next aims at the nearest enemy, &at=bullet at the
# nearest bullet.
func shoot(q: Dictionary) -> Dictionary:
	var hand: String = "l" if str(q.get("hand", "r")).begins_with("l") else "r"
	var origin := head() + Vector3(-0.2 if hand == "l" else 0.2, -0.3, -0.2)
	var dir := Basis.from_euler(Vector3(deg_to_rad(float(q.get("pitch", 0))), deg_to_rad(float(q.get("yaw", 0))), 0)) * Vector3.FORWARD
	var things: Array = world.enemies() if q.get("at", "") == "next" else world.bullets if q.get("at", "") == "bullet" else []
	if not things.is_empty():
		var near: Array = things.duplicate()
		near.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return origin.distance_to(a.pos) < origin.distance_to(b.pos))
		dir = (near[0].pos - origin).normalized()
	return fire(hand, origin, dir).merged({"score": world.score, "time": clock})


func set_head(q: Dictionary) -> Dictionary:
	if q.has("clear"):
		head_override = null
	else:
		var h := head()
		head_override = Vector3(float(q.get("x", h.x)), float(q.get("y", h.y)), float(q.get("z", h.z)))
	return {"head": WeaveWorld.arr(head())}


func puppet_cues(p: Puppet) -> void:
	if music.playing and not map.is_empty():
		WeaveCues.run(p, self)


func add_board() -> void:
	board.pixel_size = 0.0032
	board.font_size = 44
	board.outline_size = 14
	board.modulate = WeaveLook.CREAM
	board.outline_modulate = WeaveLook.SHADE
	add_child(board)
	HowToCard.back(board)


func refresh_board() -> void:
	board.transform = Transform3D(Basis(Vector3.RIGHT, -deg_to_rad(BOARD_TILT_DEG)), world.stance + BOARD_AT)
	var pips := "◆".repeat(world.shield) + "◇".repeat(WeaveWorld.SHIELD - world.shield)
	var status := "SHIELD DOWN" if world.over() else pips + ("  down %d" % world.downs if world.downs > 0 else "")
	var combo := "   x%d   %s" % [BeatJudge.combo_mult(world.streak), world.last_timing] if game and game.state == "playing" else ""
	board.text = "%s\n%d%s\n%s   dodged %d" % [song_name(), world.score, combo, status, world.dodged]


# The song played (it stays until the next play, as a HUD pick waits for it), else the one picked.
func song_name() -> String:
	return played if game and game.state != "idle" and played != "" else SongMaps.shown(settings)
