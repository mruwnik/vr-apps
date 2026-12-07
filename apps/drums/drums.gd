extends App
# Drum Circle: big drums stand round you, low, at the chest, high and to the sides, and the wands are the sticks.
# Notes come to each drum on the beat; hit the skin, the rim, both sticks at once or a roll. One song, or a workout
# set of songs back to back with a breather between. Rules in README.md, the chart format and generator in
# tools/drumsmap.py, the playability check in tools/drumsflow.py.

const MAPS := "res://drums/maps/"
const BEST := "user://drums_best.json"
const RESCAN_S := 2.0
const DESK_HEAD := Vector3(0, 1.65, 0)
# The board stands this far ahead of the stance, its bottom line just under the eye; the legend below it.
const BOARD_AT := Vector3(0, -0.08, -1.8)
const LEGEND_AT := Vector3(0, -0.45, -1.3)
const BOARD_REFRESH_S := 0.2
const HAPTIC_S := 0.04
const MISS_BUZZ := 0.15
const SOFT_SHOWN := 0.5
const PULSE_POWER := 4.0
# The workout set: a warm-up, then three songs at the chosen difficulty, a breather between.
const SET := [["warmup-100", "easy"], ["stride-128", ""], ["drive-140", ""], ["surge-150", ""]]
const BREATHER_S := 15.0

@onready var view: Node3D = $View

var world := DrumsWorld.new()
var music := Music.new()
var sound := DrumsSound.new()
var board := Label3D.new()
var backgrounds: Backgrounds
var board_age := 0.0
var rescan_age := 0.0
var chart: Dictionary = {}
var clock := 0.0
var game: GameFlow
var placed := false
# The set: the index of the song playing (-1: one song), when the breather ends, and every song's result so far.
var set_at := -1
var breather_until := -INF
var results: Array[Dictionary] = []
var kcal_at_start := 0.0


func _ready() -> void:
	super()
	add_child(music)
	add_child(sound)
	view.world = world
	view.add_sticks([rig.left, rig.right])
	view.add_arrows(rig.camera)
	add_board()
	http.route("/world", func(_q: Dictionary) -> Dictionary: return summary())
	http.route("/strike", strike)
	backgrounds = Backgrounds.new($WorldEnvironment.environment, $Lamp, [view.scenery], -0.05, DESK_HEAD)
	add_child(backgrounds)
	declare(schema())
	game = GameFlow.adopt(self)
	game.started.connect(start)
	game.stopped.connect(stop)
	place()


static func schema() -> Array:
	return [
		GameFlow.action(["place drums"]),
		{"key": "song", "type": "choice", "label": "song", "default": "groove-120", "options": SongMaps.songs(DirAccess.get_files_at(MAPS))},
		{"key": "difficulty", "type": "choice", "label": "difficulty", "default": "normal", "options": SongMaps.DIFFICULTIES},
		{"key": "mode", "type": "choice", "label": "play", "default": "one song", "options": ["one song", "workout set"]},
		{"key": "min_strike", "type": "float", "label": "softest hit counted (m/s)", "min": 0.4, "max": 3.0, "step": 0.1, "default": DrumsSim.MIN_STRIKE},
		{"key": "volume", "type": "float", "label": "drum volume", "min": 0.0, "max": 1.0, "step": 0.05, "default": 0.8},
		{"key": "latency_ms", "type": "float", "label": "sound delay to make up (ms)", "min": -200.0, "max": 200.0, "step": 5.0, "default": 0.0},
		Backgrounds.setting(),
	]


func apply_settings() -> void:
	var v := settings.values
	world.min_strike = v.min_strike
	sound.volume = v.volume
	music.latency_offset = v.latency_ms / 1000.0
	if backgrounds:
		backgrounds.select(v.background)
	refresh_board()


func act(key: String, value: String) -> void:
	if game.act(key, value) or key != "game" or value != "place drums":
		return
	game.stop()
	place()


# The drums stand round where the head is now. They stay there for every song until placed again; with no headset
# and no puppet that is only a guess, made again at the next start.
func place() -> void:
	world.new_game([], head())
	view.build()
	placed = get_viewport().use_xr or rig.puppet.drives()


func start() -> void:
	results.clear()
	set_at = 0 if settings.values.mode == "workout set" else -1
	if not placed:
		place()
	play(current())


func stop() -> void:
	music.stop()
	set_at = -1
	breather_until = -INF


# [slug, difficulty] of the song to play now.
func current() -> Array:
	if set_at < 0:
		return [settings.values.song, settings.values.difficulty]
	var s: Array = SET[set_at]
	return [s[0], s[1] if s[1] != "" else settings.values.difficulty]


func play(song: Array) -> void:
	var file := SongMaps.file(song[0], song[1], DirAccess.get_files_at(MAPS))
	var m: Variant = JSON.parse_string(FileAccess.get_file_as_string(MAPS + file)) if file else null
	if not m is Dictionary or m.get("format") != DrumsWorld.FORMAT or not music.load_song(song[0]):
		push_error("drums: no %s chart or song for %s; make one with tools/drumsmap.py" % [DrumsWorld.FORMAT, song[0]])
		game.finish("no chart for %s" % song[0])
		return
	chart = m
	world.new_game(chart.notes, world.stance)
	view.build()
	rig.puppet.memo.clear()
	clock = 0.0
	kcal_at_start = workout.effort.kcal if workout else 0.0
	music.play(0.0)


func head() -> Vector3:
	return rig.camera.global_position if get_viewport().use_xr or rig.puppet.drives() else DESK_HEAD


func _physics_process(delta: float) -> void:
	if not placed and get_viewport().use_xr and head().y > 1.0:
		place()
	if music.playing and music.time() > music.duration:
		song_over()
	if breather_until > -INF and clock >= breather_until:
		breather_until = -INF
		play(current())
	clock = music.time() if music.playing else clock + delta
	var tips := {}
	for hand: XRController3D in [rig.left, rig.right]:
		if rig.tracking(hand):
			tips[rig.side(hand)] = DrumsSim.tip(hand.global_transform)
	world.step(clock, delta, tips)
	for e: Dictionary in world.happened:
		on_event(e)
	world.happened.clear()


func song_over() -> void:
	music.stop()
	results.append(result(current()))
	if set_at >= 0 and set_at + 1 < SET.size():
		set_at += 1
		breather_until = clock + BREATHER_S
		return
	game.finish(results.back().line if results.size() == 1 else "set done  score %d" % total("score"))
	set_at = -1


func total(key: String) -> float:
	return results.reduce(func(a: float, r: Dictionary) -> float: return a + r[key], 0.0)


func result(song: Array) -> Dictionary:
	var key := "%s:%s" % song
	var best := Best.of(BEST, key)
	var new_best := Best.offer(BEST, key, world.score)
	return {"song": song_title(song[0]), "difficulty": song[1], "score": world.score, "best": maxi(best, world.score), "new_best": new_best,
			"accuracy": world.accuracy(), "max_combo": world.best_streak, "full_combo": world.full_combo(), "timings": world.timings.duplicate(),
			"misses": world.misses, "kcal": (workout.effort.kcal if workout else 0.0) - kcal_at_start, "seconds": music.duration,
			"line": "%s  score %d%s" % [song_title(song[0]), world.score, "  new best!" if new_best else ""]}


static func result_text(r: Dictionary) -> String:
	return "%s · %s\nscore %d%s   best %d\naccuracy %d%%   max combo %d%s\non %d · early %d · late %d · miss %d\n%.1f kcal · %d:%02d" % [
		r.song, r.difficulty, r.score, "  NEW BEST" if r.new_best else "", r.best, roundi(r.accuracy * 100.0), r.max_combo,
		"   FULL COMBO" if r.full_combo else "", r.timings.on, r.timings.early, r.timings.late, r.misses, r.kcal,
		int(r.seconds) / 60, int(r.seconds) % 60]


func song_title(slug: String) -> String:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(music.songs_dir.path_join(slug + ".beats.json")))
	return data.get("title", slug) if data is Dictionary else slug


func on_event(e: Dictionary) -> void:
	if e.kind == "tap" and e.speed < SOFT_SHOWN:
		return
	view.on_event(e)
	match e.kind:
		"hit", "big", "roll", "stray":
			sound.play("rim" if e.rim else "don", e.strength, e.pos)
			rig.pulse(rig.left if e.side == "left" else rig.right, lerpf(0.3, 1.0, e.strength), HAPTIC_S)
			on_hit(e)
		"miss":
			sound.play("miss", 0.5, world.drums[e.drum].centre)
			rig.pulse(rig.left, MISS_BUZZ, HAPTIC_S)
			rig.pulse(rig.right, MISS_BUZZ, HAPTIC_S)


# The workout layer counts strikes, and those on the low, high and side drums by what they ask of the body.
func on_hit(e: Dictionary) -> void:
	if workout == null:
		return
	workout.count("hit")
	var pose: String = world.drums[e.drum].pose
	if pose != "stand":
		workout.count(pose + "_hit")


func _process(delta: float) -> void:
	var tracked: bool = get_viewport().use_xr or rig.puppet.drives()
	var cam: Transform3D = rig.camera.global_transform if tracked else Transform3D(Basis.IDENTITY, DESK_HEAD)
	var pulse := pow(1.0 - music.beat_phase(), PULSE_POWER) if music.playing else 0.0
	view.sync(clock, delta, pulse, cam, music.playing)
	view.legend.visible = game.state != "playing"
	view.legend.position = world.stance + LEGEND_AT
	rescan_age += delta
	if rescan_age > RESCAN_S:
		rescan_age = 0.0
		var e := settings.entry("song")
		var songs := SongMaps.songs(DirAccess.get_files_at(MAPS))
		if songs != e.options:
			e.options = songs
			apply_settings()
	board_age += delta
	if board_age > BOARD_REFRESH_S:
		board_age = 0.0
		refresh_board()


func puppet_cues(p: Puppet) -> void:
	if music.playing:
		DrumsCues.run(p, world, clock)


# /strike?drum=mid&side=right&rim=0&speed=4 strikes now, as if a stick had.
func strike(q: Dictionary) -> Dictionary:
	var id: String = q.get("drum", "mid")
	if not world.drums.has(id):
		return {"error": "no drum %s; drums: %s" % [id, world.drums.keys()]}
	var d: Dictionary = world.drums[id]
	world.strike({"t": clock, "side": q.get("side", "right"), "drum": id, "rim": q.get("rim", "0") == "1",
			"speed": float(q.get("speed", 4.0)), "pos": d.centre})
	var out := summary()
	for e: Dictionary in world.happened:
		on_event(e)
	world.happened.clear()
	return out


func summary() -> Dictionary:
	var next := []
	for i in range(world.first, mini(world.first + 6, world.notes.size())):
		var n: Dictionary = world.notes[i]
		next.append({"t": n.t, "kind": n.kind, "drum": n.drum, "state": n.state})
	return status().merged({"next": next, "last": world.happened.slice(-3), "drums": world.drums.keys(), "board": board.text})


func status() -> Dictionary:
	return {"song": music.title if music.title != "" else settings.values.song, "time": snappedf(clock, 0.1), "score": world.score,
			"combo": "x%d (%d)" % [BeatJudge.combo_mult(world.streak), world.streak], "max_combo": world.best_streak, "hits": world.hits,
			"misses": world.misses, "rolls": world.roll_hits, "strikes": world.strikes, "timing": world.last_timing,
			"accuracy": "%d%%" % roundi(world.accuracy() * 100.0), "set": "%d/%d" % [set_at + 1, SET.size()] if set_at >= 0 else "",
			"full_combo": world.full_combo() if not world.notes.is_empty() else false}.merged(game.status() if game else {})


func add_board() -> void:
	board.pixel_size = 0.0018
	board.font_size = 48
	board.outline_size = 16
	board.modulate = Color(1.0, 0.93, 0.8)
	board.outline_modulate = Color(0.08, 0.04, 0.02)
	board.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	add_child(board)


func refresh_board() -> void:
	board.position = world.stance + BOARD_AT
	board.text = board_text()


func board_text() -> String:
	var song := current()
	if breather_until > -INF:
		return "%s\nbreathe: %s next in %d s   (%d of %d)" % [result_text(results.back()), song_title(song[0]), ceili(breather_until - clock),
				set_at + 1, SET.size()]
	if music.playing:
		return "%s%s\n%d   %s" % [song_title(song[0]), "   %d of %d" % [set_at + 1, SET.size()] if set_at >= 0 else "", world.score,
				world.last_timing]
	if not results.is_empty():
		var set_line := "\nset: %d songs, %d points, %.1f kcal" % [results.size(), total("score"), total("kcal")]
		return result_text(results.back()) + ("" if results.size() == 1 else set_line)
	if settings.values.mode == "workout set":
		return "workout set, %s\n%s" % [settings.values.difficulty, " · ".join(SET.map(func(s: Array) -> String: return song_title(s[0])))]
	return "%s · %s\nbest %d" % [song_title(song[0]), song[1], Best.of(BEST, "%s:%s" % song)]
