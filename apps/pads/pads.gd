extends App
# Pad work: the wands are your fists, a coach holds focus mitts and calls combos on the beat; land them hard, on
# time, with the right hand and the right punch, and slip or duck the coach's swings. A warm-up, then rounds and
# rests like a boxing session, each round one song. Rules in README.md; the map format and generator in
# tools/padmap.py.

const MAPS := "res://pads/maps/"
const RESCAN_S := 2.0
const DESK_HEAD := Vector3(0, 1.6, 0)
# About 40° right and a little up: clear of the call above the coach, the right mitts (even a hook's) and the
# start prompt.
const BOARD_AT := Vector3(1.05, 0.28, -1.25)
const BOARD_REFRESH_S := 0.2
const BUZZ := {"good": [0.9, 0.08], "weak": [0.4, 0.05], "hurt": [1.0, 0.25]}
# "mix": rounds take these in turn, rising in tempo.
const MIX := ["warmup-100", "stride-128", "drive-140", "surge-150"]
const FADE_S := 2.0
const HINT_EVERY_S := 1.0
const BEST := "user://pads_best.json"
# Warn when a mitt comes closer than this to the play area's edge: a fist drives on past it.
const WALL_CLEAR_M := 0.35
# Left of the coach and above its arms, as the board is right of it, facing the stance.
const HOWTO_AT := Vector3(-0.85, 0.42, -1.3)
const HOWTO := """PAD WORK
Stand %s foot and fist forward.
Your fists: blue is left, white is right.
The coach calls a combo over their head,
each punch in its fist's colour.
A mitt turning yellow: hit it now, hard.
A purple glove winding up: the coach swings.
  DUCK a hook: bend your knees, head under it.
  SLIP a straight: lean a hand's width aside."""

@onready var view: Node3D = $View

var world := PadWorld.new()
var music := Music.new()
var sound := PadSound.new()
var game: GameFlow
var board := Label3D.new()
var board_age := 0.0
var rescan_age := 0.0
var hint_age := 0.0
var head_override: Variant = null
var howto: HowToCard
var kcal_at := 0.0


func _ready() -> void:
	super()
	add_child(music)
	add_child(sound)
	view.world = world
	add_board()
	http.route("/world", func(_q: Dictionary) -> Dictionary: return world.status().merged({"song_t": snappedf(world.song_t, 0.01), "thrown": world.thrown}))
	http.route("/head", set_head)
	declare(schema())
	game = GameFlow.adopt(self, "start the workout")
	game.started.connect(start)
	game.stopped.connect(stop_workout)
	place_howto()


static func schema() -> Array:
	return [
		GameFlow.action(),
		{"key": "song", "type": "choice", "label": "songs", "default": "mix", "options": song_options()},
		{"key": "difficulty", "type": "choice", "label": "difficulty", "default": "normal", "options": SongMaps.DIFFICULTIES},
		{"key": "stance", "type": "choice", "label": "stance", "default": "orthodox", "options": ["orthodox", "southpaw"]},
		{"key": "defence", "type": "choice", "label": "coach swings: dodge needed", "default": "full", "options": ["full", "gentle", "off"]},
		{"key": "guide", "type": "bool", "label": "warm-up before round 1", "default": true},
		{"key": "numbers", "type": "bool", "label": "show punch numbers", "default": false},
		{"key": "rounds", "type": "int", "label": "rounds", "min": 1, "max": 12, "step": 1, "default": 3, "group": "rounds"},
		{"key": "round_s", "type": "float", "label": "longest round s", "min": 30.0, "max": 300.0, "step": 30.0, "default": 180.0, "group": "rounds"},
		{"key": "rest_s", "type": "float", "label": "rest s", "min": 10.0, "max": 120.0, "step": 10.0, "default": 60.0, "group": "rounds"},
		{"key": "good_speed", "type": "float", "label": "good punch speed m/s", "min": 1.5, "max": 8.0, "step": 0.25, "default": 3.0, "group": "scoring"},
		{"key": "latency_ms", "type": "float", "label": "latency ms (every rhythm game)", "min": -200.0, "max": 200.0, "step": 5.0, "default": 0.0, "shared": true, "group": "scoring"},
		HowToCard.SETTING,
	]


static func song_options() -> Array:
	return ["mix"] + SongMaps.songs(DirAccess.get_files_at(MAPS))


func apply_settings() -> void:
	world.good_speed = settings.values.good_speed
	world.defence = settings.values.defence
	view.numbers = settings.values.numbers
	music.latency_offset = settings.values.latency_ms / 1000.0
	place_howto()
	refresh_board()


# The card says which foot leads, so it is rebuilt when the stance changes.
func place_howto() -> void:
	if game == null:
		return
	if howto:
		howto.queue_free()
	howto = HowToCard.new(HOWTO % ("right" if settings.values.stance == "southpaw" else "left"))
	add_child(howto)
	var at := head() + HOWTO_AT
	howto.face_from(at, head())


func act(key: String, value: String) -> void:
	game.act(key, value)


# The rounds' songs: the mix's that have a map and a song, else the one chosen.
func plan() -> Array:
	var v := settings.values
	var out := []
	for slug: String in (MIX if v.song == "mix" else [v.song]):
		var file := SongMaps.file(slug, v.difficulty, DirAccess.get_files_at(MAPS))
		var m: Variant = JSON.parse_string(FileAccess.get_file_as_string(MAPS + file)) if file else null
		var beats: Variant = JSON.parse_string(FileAccess.get_file_as_string(music.songs_dir.path_join(slug + ".beats.json")))
		if m is Dictionary and m.get("format") == PadWorld.FORMAT and beats is Dictionary:
			out.append({"slug": slug, "events": m.events, "bpm": beats.bpm, "length": beats.duration})
	return out


func start() -> void:
	var v := settings.values
	var p := plan()
	if p.is_empty():
		game.finish("no song with a pads map: tools/padmap.py <song>")
		return
	# A puppet switched on just now places the head at its next physics tick.
	await get_tree().physics_frame
	world.southpaw = v.stance == "southpaw"
	world.start(p, head(), int(v.rounds), v.round_s, v.rest_s, v.guide)
	kcal_at = kcal()
	rig.puppet.memo.clear()


func stop_workout() -> void:
	music.stop()
	world.stop()


func status() -> Dictionary:
	return world.status().merged({"song": settings.values.song, "difficulty": settings.values.difficulty}).merged(game.status())


func head() -> Vector3:
	if head_override != null:
		return head_override
	return rig.camera.global_position if get_viewport().use_xr or rig.puppet.drives() else DESK_HEAD


func fists() -> Dictionary:
	var l: XRController3D = body.wand("left") if body else rig.left
	var r: XRController3D = body.wand("right") if body else rig.right
	return PadSim.fists(l.global_transform, r.global_transform)


func song_time() -> float:
	return music.time() if music.playing else world.song_t


# Stepped with the physics ticks, after the puppet has moved the rig, so fist speeds come from evenly spaced poses.
func _physics_process(delta: float) -> void:
	var f := fists()
	world.step(song_time(), delta, head(), f)
	for e: Dictionary in world.happened:
		on_event(e)
		view.on_event(e)
	world.happened.clear()
	if world.phase == "round" and music.playing:
		music.player.volume_db = linear_to_db(clampf((world.round_len - world.clock) / FADE_S, 0.001, 1.0))
	view.sync(song_time(), f, delta)
	hint_age += delta
	if hint_age >= HINT_EVERY_S and world.phase in ["guide", "round"]:
		hint_age = 0.0
		var pace := world.pace()
		if pace.x > 0.0:
			workout.met_hint(maxf(workout.motion_met(), PadSim.met(pace.x, pace.y)))


func on_event(e: Dictionary) -> void:
	match e.kind:
		"bell":
			music.load_song(e.slug)
			music.player.volume_db = 0.0
			music.play(0.0)
			sound.bell(1)
		"warning":
			sound.play("clapper")
		"rest", "done":
			music.stop()
			sound.bell(3)
			workout.count("round")
			if e.kind == "done":
				finish_workout()
		"land":
			workout.count(e.punch)
			if e.good:
				workout.count("good")
			var b: Array = BUZZ.good if e.good else BUZZ.weak
			rig.pulse(body.wand("left" if e.hand == "l" else "right"), b[0], b[1])
		"hurt":
			for side in ["left", "right"]:
				rig.pulse(body.wand(side), BUZZ.hurt[0], BUZZ.hurt[1])


# The verdict and the best (best_key).
func finish_workout() -> void:
	var v := settings.values
	var total := world.good + world.weak + world.missed
	var verdict := Best.verdict(BEST, best_key(), world.score)
	var minutes := int(world.elapsed / 60.0)
	game.finish("WORKOUT DONE  score %d  (%s)\n%d%% good  (%d of %d punches)\nslipped %d  hit %d\n%.0f kcal  %d:%02d" % [
			world.score, verdict, roundi(100.0 * world.good / maxi(total, 1)), world.good, total, world.slips, world.hurts,
			kcal() - kcal_at, minutes, int(world.elapsed) % 60])
	if v.howto and world.good > 0:
		settings.change({"howto": false})


# Bests are kept per song choice, difficulty, rounds and coach swings: a gentle defence is an easier game.
func best_key() -> String:
	var v := settings.values
	return "%s %s %d %s" % [v.song, v.difficulty, v.rounds, v.defence]


func kcal() -> float:
	return workout.effort.kcal if workout else 0.0


func _process(delta: float) -> void:
	rescan_age += delta
	if rescan_age > RESCAN_S:
		rescan_age = 0.0
		rescan()
	if howto:
		howto.visible = settings.values.howto and game.state != "playing"
	board_age += delta
	if board_age > BOARD_REFRESH_S:
		board_age = 0.0
		refresh_board()


func rescan() -> void:
	var songs := song_options()
	var e := settings.entry("song")
	if songs != e.options:
		e.options = songs
		apply_settings()


func set_head(q: Dictionary) -> Dictionary:
	if q.has("clear"):
		head_override = null
	else:
		var h := head()
		head_override = Vector3(float(q.get("x", h.x)), float(q.get("y", h.y)), float(q.get("z", h.z)))
	return {"head": [head().x, head().y, head().z]}


func puppet_cues(p: Puppet) -> void:
	if world.phase in ["round", "guide"]:
		PadCues.run(p, world, song_time())


func add_board() -> void:
	board.pixel_size = 0.0022
	board.font_size = 48
	board.outline_size = 12
	board.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	board.outline_modulate = Color(0.02, 0.02, 0.04)
	add_child(board)
	HowToCard.back(board)


func refresh_board() -> void:
	var w := world
	board.position = (w.stance if w.phase != "idle" else head()) + BOARD_AT
	var left := int(ceilf(maxf((w.round_len if w.phase == "round" else w.rest_s) - w.clock, 0.0)))
	var clock := "%d:%02d" % [left / 60, left % 60]
	match w.phase:
		"done":
			board.text = ""
		"idle":
			board.text = "%s  %s\nrounds: %d\nbest %d" % [settings.values.song, settings.values.difficulty, settings.values.rounds,
					Best.of(BEST, best_key())]
		"guide":
			board.text = "WARM-UP  %d of %d" % [w.guide_step + 1, PadWorld.GUIDE.size()]
		"rest":
			board.text = "REST  %s\nround %d: %s\nnext: %s" % [clock, w.round, PadWorld.summary_text(w.this_round), w.next_song().get("slug", "")]
		_:
			board.text = "ROUND %d of %d   %s\nscore %d   x%d\ngood %d  weak %d  missed %d" % [w.round, w.rounds, clock, w.score,
					BeatJudge.combo_mult(w.streak), w.good, w.weak, w.missed]
	var warn := w.phase == "round" and left <= PadWorld.WARNING_S
	var cramped := wall_warning(w.stance if w.phase != "idle" else head())
	if cramped != "":
		board.text += "\n" + cramped
	board.modulate = Color(1, 0.4, 0.3) if warn or cramped != "" else Color(1, 0.97, 0.9)


# The stance against the room's walls, if the room app has set them up.
func wall_warning(stance: Vector3) -> String:
	var boundary := Room.boundary(rig.room)
	if boundary.size() < 3:
		return ""
	var to_room: Transform3D = (rig.origin.global_transform * Room.stage_from_room(rig.room)).affine_inverse()
	var margin := PadSim.room_margin(boundary, func(v: Vector3) -> Vector2: return Vector2((to_room * v).x, (to_room * v).z), stance)
	return "" if margin >= WALL_CLEAR_M else "WALL: a mitt is near it,\nmove %.1f m toward the middle" % (WALL_CLEAR_M - margin)
