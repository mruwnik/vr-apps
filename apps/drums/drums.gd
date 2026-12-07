extends App
# Drum Circle: big drums stand round you, low, at the chest, high and to the sides, and the wands are the sticks.
# Notes come to each drum on the beat; hit the skin, the rim, both sticks at once or a roll. One song, or a workout
# set of songs back to back with a breather between. Rules in README.md, the chart format and generator in
# tools/drumsmap.py, the playability check in tools/drumsflow.py.

const MAPS := "res://drums/maps/"
const BEST := "user://drums_best.json"
const RESCAN_S := 2.0
const DESK_HEAD := Vector3(0, 1.65, 0)
# The board's bottom edge stands this far ahead of the stance, just under the eye; the how-to card 55° to its left,
# like the framework's cards, clear of GameFlow's prompt.
const BOARD_AT := Vector3(0, -0.08, -1.8)
const LEGEND_AT := Vector3(-0.82, -0.3, -0.57)
const LEGEND_SCALE := 0.75
const BOARD_REFRESH_S := 0.2
# A track number before a song's title ("05 - Amerika") is the file's, not the song's.
static var track_number := RegEx.create_from_string("^\\d+\\s*[-.]\\s*")
const HAPTIC_S := 0.04
const MISS_BUZZ := 0.15
const SOFT_SHOWN := 0.5
const PULSE_POWER := 4.0
# The sets: a warm-up and a cool-down on easy round songs at the chosen difficulty, a breather between; about 13 and
# 20 minutes.
const SETS := {
	"workout set": [["warmup-100", "easy"], ["stride-128", ""], ["drive-140", ""], ["surge-150", ""], ["groove-120", "easy"]],
	"long set": [["warmup-100", "easy"], ["groove-120", ""], ["stride-128", ""], ["drive-140", ""], ["surge-150", ""], ["drive-140", ""],
			["warmup-100", "easy"]],
}
const BREATHER_S := 15.0
# While a song plays the workout layer gets DrumsSim.met from the hits over the last MET_WINDOW_S, or what the motion
# model sees if that is more.
const MET_WINDOW_S := 5.0
const MET_EVERY_S := 1.0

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
var results: Results
# The set: the index of the song playing (-1: one song), when the breather ends, and every song's result so far.
var set_at := -1
var breather_until := -INF
var played: Array[Dictionary] = []
var kcal_at_start := 0.0
# Song times of recent hits, and of those on the low drums.
var recent_hits: Array[float] = []
var recent_squats: Array[float] = []
var met_age := 0.0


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
	results = Results.adopt(self, game)
	place()


static func schema() -> Array:
	return [
		GameFlow.action(["place drums"]),
		{"key": "song", "type": "choice", "label": "song", "default": "groove-120", "options": songs(),
				"names": song_names(songs())},
		{"key": "difficulty", "type": "choice", "label": "difficulty", "default": "normal", "options": SongMaps.DIFFICULTIES},
		{"key": "mode", "type": "choice", "label": "play", "default": "one song", "options": ["one song"] + SETS.keys()},
		{"key": "min_strike", "type": "float", "label": "softest hit counted (m/s)", "min": 0.4, "max": 3.0, "step": 0.1, "default": DrumsSim.MIN_STRIKE},
		{"key": "volume", "type": "float", "label": "drum volume", "min": 0.0, "max": 1.0, "step": 0.05, "default": 0.8},
		{"key": "latency_ms", "type": "float", "label": "latency ms (every rhythm game)", "min": -200.0, "max": 200.0, "step": 5.0, "default": 0.0, "shared": true},
		HowToCard.SETTING,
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
	played.clear()
	set_at = 0 if SETS.has(settings.values.mode) else -1
	if not placed:
		place()
	play(current())


func stop() -> void:
	music.stop()
	world.new_game([], world.stance)
	view.stop()
	set_at = -1
	breather_until = -INF


# [slug, difficulty] of the song to play now.
func current() -> Array:
	if set_at < 0:
		return [settings.values.song, settings.values.difficulty]
	var s: Array = SETS[settings.values.mode][set_at]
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
	met_age += delta
	if music.playing and workout and met_age >= MET_EVERY_S:
		met_age = 0.0
		workout.met_hint(maxf(workout.motion_met(), drumming_met()))
	for e: Dictionary in world.happened:
		on_event(e)
	world.happened.clear()


func drumming_met() -> float:
	recent_hits = recent_hits.filter(func(t: float) -> bool: return t > clock - MET_WINDOW_S)
	recent_squats = recent_squats.filter(func(t: float) -> bool: return t > clock - MET_WINDOW_S)
	return DrumsSim.met(recent_hits.size() / MET_WINDOW_S, recent_squats.size() / MET_WINDOW_S)


func song_over() -> void:
	music.stop()
	if world.hits > 0 and settings.values.howto:
		settings.change({"howto": false})
	var song := current()
	var note := [world.advice(song[1])]
	if world.wrong > 0:
		note.push_front("%d on the wrong part of the drum" % world.wrong)
	var r := {"headline": "SONG COMPLETE", "slug": song[0], "song": song_title(song[0]), "difficulty": song[1], "score": world.score,
			"timings": world.timings.duplicate(), "misses": world.misses, "max_combo": world.best_streak, "seconds": music.duration,
			"full_combo": world.full_combo(), "note": "\n".join(note.filter(func(l: String) -> bool: return l != ""))}
	if set_at < 0:
		results.finish(r)
		return
	played.append(Results.complete(r, BEST, (workout.effort.kcal if workout else 0.0) - kcal_at_start))
	if set_at + 1 < set_songs().size():
		set_at += 1
		breather_until = clock + BREATHER_S
		return
	results.finish(set_result(played, settings.values.mode, settings.values.difficulty))
	set_at = -1


func set_songs() -> Array:
	return SETS.get(settings.values.mode, [])


# The set as one result, kept as its own best: its songs' points, counts and time added up, their best combo, and its
# best and weakest song by accuracy (two lines however long the set, so the board stays near eye height); the board's
# kcal is the whole set's, counted from the start.
static func set_result(parts: Array, mode: String, difficulty: String) -> Dictionary:
	var sum := func(key: String) -> float: return parts.reduce(func(a: float, s: Dictionary) -> float: return a + s[key], 0.0)
	var timings := {}
	for k: String in ["on", "early", "late"]:
		timings[k] = parts.reduce(func(a: int, s: Dictionary) -> int: return a + s.timings[k], 0)
	return {"headline": "SET DONE", "slug": mode.replace(" ", "-"), "song": "%s · %d songs" % [mode.capitalize(), parts.size()],
			"difficulty": difficulty, "score": int(sum.call("score")), "timings": timings, "misses": int(sum.call("misses")),
			"max_combo": parts.map(func(s: Dictionary) -> int: return s.max_combo).max(), "seconds": sum.call("seconds"),
			"full_combo": parts.all(func(s: Dictionary) -> bool: return s.full_combo),
			"note": best_and_weakest(parts)}


static func best_and_weakest(parts: Array) -> String:
	var ranked := parts.duplicate()
	ranked.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.accuracy > b.accuracy)
	var pct := func(s: Dictionary) -> int: return roundi(s.accuracy * 100.0)
	if pct.call(ranked.front()) == pct.call(ranked.back()):
		return "every song %d%%" % pct.call(ranked.front())
	return "best: %s · %d%%\nweakest: %s · %d%%" % [ranked.front().song, pct.call(ranked.front()), ranked.back().song, pct.call(ranked.back())]


static func song_data(slug: String) -> Dictionary:
	var dir := ProjectSettings.globalize_path("res://").path_join("../songs").simplify_path()
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join(slug + ".beats.json")))
	return data if data is Dictionary else {}


static func song_title(slug: String) -> String:
	return track_number.sub(song_data(slug).get("title", slug), "")


# The songs with charts, slowest first.
static func songs() -> Array:
	var bpm := func(slug: String) -> float: return song_data(slug).get("bpm", 0.0)
	var out := SongMaps.songs(DirAccess.get_files_at(MAPS))
	out.sort_custom(func(a: String, b: String) -> bool: return [bpm.call(a), a] < [bpm.call(b), b])
	return out


# What the song picker shows: "Drive 140 · 140 bpm · 2:46".
static func song_names(slugs: Array) -> Dictionary:
	var out := {}
	for slug: String in slugs:
		var d := song_data(slug)
		var s := int(d.get("duration", 0.0))
		out[slug] = "%s · %d bpm · %d:%02d" % [song_title(slug), roundi(d.get("bpm", 0.0)), s / 60, s % 60] if d else slug
	return out


func on_event(e: Dictionary) -> void:
	if e.kind == "tap" and e.speed < SOFT_SHOWN:
		return
	view.on_event(e)
	match e.kind:
		"hit", "big", "roll", "stray", "wrong":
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
	recent_hits.append(clock)
	var pose: String = world.drums[e.drum].pose
	if pose == "squat":
		recent_squats.append(clock)
	if pose != "stand":
		workout.count(pose + "_hit")


func _process(delta: float) -> void:
	var tracked: bool = get_viewport().use_xr or rig.puppet.drives()
	var cam: Transform3D = rig.camera.global_transform if tracked else Transform3D(Basis.IDENTITY, DESK_HEAD)
	var pulse := pow(1.0 - music.beat_phase(), PULSE_POWER) if music.playing else 0.0
	view.sync(clock, delta, pulse, cam, music.playing)
	if view.legend:
		view.legend.visible = game.state != "playing" and settings.values.howto
		view.legend.face_from(world.stance + LEGEND_AT, world.stance)
		view.legend.scale = Vector3.ONE * LEGEND_SCALE
	rescan_age += delta
	if rescan_age > RESCAN_S:
		rescan_age = 0.0
		var e := settings.entry("song")
		var songs := SongMaps.songs(DirAccess.get_files_at(MAPS))
		if songs != e.options:
			e.options = songs
			e.names = song_names(songs)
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
			"accuracy": "%d%%" % roundi(world.accuracy() * 100.0), "set": "%d/%d" % [set_at + 1, set_songs().size()] if set_at >= 0 else "",
			"full_combo": world.full_combo() if not world.notes.is_empty() else false}.merged(game.status() if game else {})


# Idle and after a song GameFlow's prompt and the shared results board say it all, so the board says nothing and its
# plate (HowToCard.back) hides.
func add_board() -> void:
	board.pixel_size = 0.0024
	board.font_size = 56
	board.outline_size = 12
	board.modulate = Color(1.0, 0.98, 0.92)
	board.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	add_child(board)
	HowToCard.back(board)


func refresh_board() -> void:
	board.text = board_text()
	board.position = world.stance + BOARD_AT


@warning_ignore("integer_division")
func board_text() -> String:
	var song := current()
	var of_set := "   %d of %d" % [set_at + 1, set_songs().size()] if set_at >= 0 else ""
	if breather_until > -INF:
		var r: Dictionary = played.back()
		return "%s · %d · %d%%\nbreathe: %s in %d s%s" % [r.song, r.score, roundi(r.accuracy * 100.0), song_title(song[0]),
				ceili(breather_until - clock), of_set]
	if music.playing:
		var left := maxi(ceili(music.duration - clock), 0)
		return "%s · %d:%02d left%s\n%d   %s" % [song_title(song[0]), left / 60, left % 60, of_set, world.score, world.last_timing]
	return ""
