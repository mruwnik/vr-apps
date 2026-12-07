extends App

const BladeScript := preload("res://slash/blade.gd")
const StandScript := preload("res://slash/stand.gd")
const FLOW := "../tools/slashflow.py"
const MAPS := "res://slash/maps/"
# Low and tilted up under the lanes, like beatshot's and weave's: readable with a glance down, clear of the eclipse.
const BOARD_AT := Vector3(0.0, 0.35, -3.0)
const BOARD_TILT_DEG := 30.0
const BOARD_REFRESH_S := 0.2
const LEAD_S := 3.0
const TAIL_S := 2.0
const CUT_MS := 125.0
# tools/addsong.py drops maps in while the game runs; the song list picks them up this often.
const RESCAN_S := 2.0
const HOWTO := """HOW TO PLAY
Both wands are blades: orange left, cyan right.
Cut each block with its colour, along its arrow,
as it reaches you, on the beat.
Duck ceilings, lean round walls, miss the bombs."""
const HOWTO_AT := Vector3(-1.35, 1.1, -1.1)

@onready var view: Node3D = $View

var world := SlashWorld.new()
var music := Music.new()
var blades := {"l": BladeScript.new(), "r": BladeScript.new()}
var board := Label3D.new()
var stand := StandScript.new()
var hint := ""
var flow := {}
var board_age := 0.0
var rescan_age := 0.0
var slug := ""
var playing := false
var game: GameFlow
var howto := HowToCard.new(HOWTO)
var results: Results
var played := ""
var lead_started_ms := 0
var song_started := false
var prev_now := 0.0
var head_override := {}
var scripted := {}
var log: Array[Dictionary] = []


func _ready() -> void:
	super()
	add_child(music)
	view.world = world
	blades.l.colored(view.LEFT)
	blades.r.colored(view.RIGHT)
	rig.left.add_child(blades.l)
	rig.right.add_child(blades.r)
	for b in blades.values():
		b.rig = rig
	add_board()
	add_child(stand)
	http.route("/cut", cut)
	http.route("/flow", flow_route)
	http.route("/head", head)
	declare(schema())
	game = GameFlow.adopt(self)
	howto.follow(settings, game)
	add_child(howto)
	howto.face_from(HOWTO_AT)
	howto.scale = Vector3.ONE * HowToCard.FAR_SCALE
	SongPicker.adopt(self, game)
	results = Results.adopt(self, game)
	game.started.connect(func() -> void: play(settings.values.song))
	game.stopped.connect(stop)


static func schema() -> Array:
	return [
		GameFlow.action(),
		HowToCard.SETTING,
		{"key": "song", "type": "choice", "label": "song (next play)", "default": "warmup-100", "options": SongMaps.songs(DirAccess.get_files_at(MAPS)),
				"names": SongMaps.titles(SongMaps.songs(DirAccess.get_files_at(MAPS)))},
		{"key": "difficulty", "type": "choice", "label": "difficulty (next play)", "default": "normal", "options": SongMaps.DIFFICULTIES,
				"note": "easy: blocks on the beat, one at a time, easy swings · normal: some off-beats and doubles · hard: more of both and quicker changes of direction"},
		{"key": "haptics", "type": "bool", "label": "haptics", "default": true},
		{"key": "quality", "type": "choice", "label": "graphics (low: no glow, sparks or trails)", "default": "high", "options": ["low", "high"], "group": "look"},
		{"key": "blade_m", "type": "float", "label": "blade length m", "min": 0.4, "max": 1.3, "step": 0.05, "default": 0.9},
		{"key": "latency_ms", "type": "float", "label": "latency ms (every rhythm game)", "min": -200.0, "max": 200.0, "step": 5.0, "default": 0.0, "shared": true},
		{"key": "block_m", "type": "float", "label": "metres per beat (block spacing)", "group": "next play",
				"min": 1.0, "max": 6.0, "step": 0.5, "default": 3.0},
		{"key": "spawn_m", "type": "float", "label": "spawn distance m (swing width)", "group": "next play",
				"min": 10.0, "max": 60.0, "step": 1.0, "default": 30.0},
		{"key": "no_fail", "type": "bool", "label": "no fail (health never runs out)", "group": "next play", "default": false},
		{"key": "health", "type": "int", "label": "health", "group": "next play", "min": 1, "max": 20, "default": 10},
		{"key": "wall_m", "type": "float", "label": "wall height m", "group": "next play", "min": 0.8, "max": 2.2, "step": 0.05, "default": 1.5},
		{"key": "stand", "type": "choice", "label": "beat timed to", "group": "next play", "default": "where I stand at play",
				"options": ["where I stand at play", "room centre"]},
	]


func rescan() -> void:
	var songs := SongMaps.songs(DirAccess.get_files_at(MAPS))
	var e := settings.entry("song")
	if songs == e.options:
		return
	e.options = songs
	e.names = SongMaps.titles(songs)
	flow = {}
	apply_settings()


func act(key: String, value: String) -> void:
	game.act(key, value)


func status() -> Dictionary:
	var s := world.state()
	return {"playing": playing, "song": song_name(), "time": snappedf(prev_now, 0.1), "score": s.score,
			"combo": "%d (best %d)" % [s.combo, s.max_combo], "cuts": s.cuts, "misses": s.misses,
			"health": "no fail" if world.health_max == 0 else "%d/%d" % [s.health, world.health_max], "over": s.over,
			"stand": hint if hint else "on the line", "flow": flow_summary()}.merged(game.status())


# --- clock and loop ---

func song_time() -> float:
	var lead := (Time.get_ticks_msec() - lead_started_ms) / 1000.0 - LEAD_S
	if song_started:
		return music.time()
	if lead < 0.0:
		return lead
	song_started = true
	music.play(0.0)
	return music.time()


func _physics_process(delta: float) -> void:
	drive_script()
	for b in blades.values():
		b.sample(delta)
	var now := song_time() if playing else prev_now
	if playing:
		step(now, delta)
	prev_now = now
	# Follows the head until play, then stays put, so leaning into a cut does not drag the blocks with it.
	if not playing:
		world.stand_z = head_at().z if settings.values.stand == "where I stand at play" else 0.0
		stand.position.z = world.stand_z
	hint = SlashSim.stand_hint(head_at(), world.stand_z, world.spd)
	stand.light(hint == "")
	view.stage.between = not (game and game.state == "playing")
	view.refresh(now, phase(now), 60.0 / world.bpm)
	rescan_age += delta
	if rescan_age > RESCAN_S:
		rescan_age = 0.0
		rescan()
	board_age += delta
	if board_age > BOARD_REFRESH_S:
		board_age = 0.0
		refresh_board()


func phase(now: float) -> float:
	return music.phase_at(now) if playing and song_started else fposmod(now, 60.0 / world.bpm) / (60.0 / world.bpm)


func step(now: float, delta: float) -> void:
	var motions := {}
	for hand: String in blades:
		if blades[hand].swing.live():
			motions[hand] = blades[hand].swing.motion()
	world.step(now, maxf(now - prev_now, 0.0), motions, head_at())
	for e: Dictionary in world.events:
		react(e)
		if not scripted.is_empty():
			log.append(e)
	world.events.clear()
	if world.over or now > music.duration + TAIL_S:
		stop()
	if game and game.state == "playing" and not playing:
		howto.learned()
		results.finish(world.tally().merged({"headline": "GAME OVER" if world.over else "SONG COMPLETE", "failed": world.over, "slug": settings.values.song,
				"song": song_name(), "difficulty": settings.values.difficulty,
				"seconds": clampf(now, 0.0, music.duration)}))


func puppet_cues(p: Puppet) -> void:
	if playing:
		SlashCues.run(p, world, prev_now)


func head_at() -> Vector3:
	return Vector3(head_override.x, head_override.y, head_override.z) if not head_override.is_empty() else rig.camera.global_position


func react(e: Dictionary) -> void:
	view.react(e, blades[e.hand].swing.motion() if e.has("hand") else {})
	if e.kind == "cut":
		blades[e.hand].pulse()
		return
	for b in blades.values():
		b.pulse(1.0)


# --- routes ---

func play(new_slug: String) -> void:
	var file := SongMaps.file(new_slug, settings.values.difficulty, DirAccess.get_files_at(MAPS))
	var map: Variant = JSON.parse_string(FileAccess.get_file_as_string(MAPS + file)) if file else null
	if not map is Dictionary or not music.load_song(new_slug):
		push_error("slash: map or song unreadable: " + new_slug)
		return
	slug = file.get_basename()
	played = SongMaps.shown(settings)
	var v := settings.values
	world.health_max = 0 if v.no_fail else v.health
	world.wall_top = v.wall_m
	world.load_map(map, v.block_m)
	game.beat_s = 60.0 / world.bpm
	view.clear()
	song_started = false
	lead_started_ms = Time.get_ticks_msec()
	prev_now = -LEAD_S
	playing = true


func stop() -> void:
	music.stop()
	playing = false
	world.finish()


func next_note() -> Dictionary:
	var next := world.notes.filter(func(n: Dictionary) -> bool: return not n.done).slice(0, 1)
	return next[0] if not next.is_empty() else {}


func vec(s: String) -> Vector3:
	var p := s.split(",")
	return Vector3(float(p[0]), float(p[1]), float(p[2])) if p.size() == 3 else Vector3.ZERO


# /cut?hand=r&from=x,y,z&to=x,y,z&ms=: a blade pivoting about a point behind the chord swings its tip along it.
# /cut?next=1 swings through the next block along its arrow, timed to meet it.
func cut(q: Dictionary) -> Dictionary:
	if not scripted.is_empty():
		return {"error": "a swing is running"}
	var hand := str(q.get("hand", "r"))
	var ms := float(q.get("ms", CUT_MS))
	var from := vec(str(q.get("from", "")))
	var to := vec(str(q.get("to", "")))
	if q.has("next"):
		var next := next_note()
		if next.is_empty():
			return {"error": "no note left"}
		var dir: Vector2 = SlashSim.DIRS[maxi(next.dir, 0)]
		var center := world.note_center(next, 0.0)
		center.z = world.stand_z + SlashSim.HIT_Z - 0.4
		from = center - Vector3(dir.x, dir.y, 0.0) * 0.9
		to = center + Vector3(dir.x, dir.y, 0.0) * 0.6
		hand = next.hand
		var wait: float = next.t - song_time() - ms / 2000.0
		await get_tree().create_timer(maxf(wait, 0.0)).timeout
	log.clear()
	scripted = {"hand": hand, "from": from, "to": to, "ms": ms, "start": Time.get_ticks_msec()}
	while not scripted.is_empty():
		await get_tree().physics_frame
	return {"events": log.duplicate(), "state": state()}


func drive_script() -> void:
	if scripted.is_empty():
		return
	var s: Dictionary = scripted
	var blade: Node3D = blades[s.hand]
	var k := clampf((Time.get_ticks_msec() - s.start) / s.ms, 0.0, 1.0)
	var chord: Vector3 = s.to - s.from
	var pivot: Vector3 = (s.from + s.to) / 2.0 + Vector3(0.0, 0.0, sqrt(maxf(blade.length * blade.length - chord.length_squared() / 4.0, 0.01)))
	blade.forced = {"ring": pivot, "tip": s.from.lerp(s.to, k)}
	if k < 1.0:
		return
	scripted = {}
	blade.call_deferred("set", "forced", {})


func head(q: Dictionary) -> Dictionary:
	head_override = {} if q.has("clear") else {"x": float(q.get("x", 0)), "y": float(q.get("y", 1.7)), "z": float(q.get("z", 0))}
	return head_override


# --- settings ---

func apply_settings() -> void:
	var v := settings.values
	view.spawn_m = v.spawn_m
	music.latency_offset = v.latency_ms / 1000.0
	for b in blades.values():
		b.length = v.blade_m
		b.haptics = v.haptics
		b.trail.on = v.quality == "high"
	view.effects(v.quality == "high")
	var file := SongMaps.file(v.song, v.difficulty, DirAccess.get_files_at(MAPS))
	if file and flow.get("map") != file:
		flow = check_flow(file)
	refresh_board()


# --- board ---

func add_board() -> void:
	board.position = BOARD_AT
	board.rotation.x = -deg_to_rad(BOARD_TILT_DEG)
	board.pixel_size = 0.0035
	board.font_size = 64
	board.outline_size = 12
	board.modulate = Color(1.0, 0.92, 0.85)
	board.outline_modulate = Color(0.06, 0.02, 0.1)
	add_child(board)
	HowToCard.back(board)


func refresh_board() -> void:
	var s := world.state()
	var life := "no fail" if world.health_max == 0 else "%d/%d" % [s.health, world.health_max]
	board.text = "%s\n%d\ncombo %d   health %s%s%s" % [song_name(), s.score, s.combo, life, "\nGAME OVER" if s.over else "", "\n" + hint if hint else ""]


# --- flow ---

# tools/slashflow.py is the one flow model; the generator uses it too. Without a strictness it checks the map at the
# one it was generated for.
func check_flow(file: String, strict := "") -> Dictionary:
	var out := []
	var args := [ProjectSettings.globalize_path("res://").path_join(FLOW), ProjectSettings.globalize_path(MAPS + file), "--all"]
	if strict:
		args.append_array(["--strict", strict])
	var report: Variant = JSON.parse_string(out[0]) if OS.execute("python3", args, out) == 0 and not out.is_empty() else null
	if not report is Dictionary:
		push_error("slash: flow check failed for %s: %s" % [file, out])
		return {"map": file}
	return report.merged({"map": file})


func flow_summary() -> String:
	return "%s%% (%d flagged, %s)" % [flow.flow, flow.flagged, flow.strict] if flow.has("flow") else "unchecked"


# /flow?song=&difficulty=&strict=: every flagged transition with its reasons; defaults to the selected song and
# difficulty at the strictness its map was made for.
func flow_route(q: Dictionary) -> Dictionary:
	var v := settings.values
	var file := SongMaps.file(str(q.get("song", v.song)), str(q.get("difficulty", v.difficulty)), DirAccess.get_files_at(MAPS))
	return check_flow(file, str(q.get("strict", ""))) if file else {"error": "no map for that song"}


# The song played (it stays until the next play, as a HUD pick waits for it), else the one picked.
func song_name() -> String:
	return played if game and game.state != "idle" and played != "" else SongMaps.shown(settings)
