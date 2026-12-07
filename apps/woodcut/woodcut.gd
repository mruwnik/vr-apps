extends App

const AxeScript := preload("res://woodcut/axe.gd")
const GRIP_SAVE := "user://axe.json"
# Beyond the tree and to its left: in view beside the trunk, clear of both sides the tree is marked to fall to.
const BOARD_AT := Vector3(-1.7, 1.7, -4.1)
# Fewest swings per tree size (Best.least).
const BEST_SAVE := "user://woodcut_swings.json"
const VERDICTS := [[10.0, "on the mark"], [25.0, "close"], [INF, "wide of the mark"]]
const HOW_TO := ["One trigger: hatchet.\nBoth: felling axe.", "Fell the tree where\nthe orange arrows\npoint (the flag).",
		"1. Notch on the arrow\nside: a flat cut, then\na sloped roof onto it.", "2. Back cut on the\nother side, a hand\nabove the notch floor."]
const BOARD_REFRESH_S := 0.2
const THUD_S := 0.4
const SCHEMA := [
	{"key": "hand", "type": "choice", "default": "right", "options": ["left", "right"], "label": "lead hand"},
	{"key": "axe", "type": "choice", "default": "auto", "options": ["auto", "hatchet", "felling"], "label": "axe"},
	{"key": "size", "type": "choice", "default": "medium", "options": ["small", "medium", "large"], "label": "tree size"},
	{"key": "haptics", "type": "bool", "default": true, "label": "haptics"},
	{"key": "tree", "type": "action", "options": ["new tree"], "label": "tree"},
	{"key": "grip", "type": "action", "options": ["calibrate at next hit", "reset"], "label": "axe grip"},
	{"key": "guide", "type": "bool", "default": true, "label": "blade line on the bark", "group": "look"},
	{"key": "quality", "type": "choice", "default": "medium", "options": QUALITIES, "label": "graphics", "group": "look"},
]
const QUALITIES := ["low", "medium", "high"]
const BACKGROUND := "forest clearing"


@onready var view: Node3D = $View

var sim := WoodcutSim.new()
var axe := AxeScript.new()
var board := Label3D.new()
var board_age := 0.0
var last_phase := "standing"
var last_strike := {}
# This size's fewest swings before the tree just finished, or null: the board compares with it.
var record: Variant = null
var backgrounds: Backgrounds
var game: GameFlow
var results: Results


func _ready() -> void:
	super()
	sim.rng.randomize()
	sim.new_tree()
	view.sim = sim
	view.reset()
	axe.rig = rig
	axe.sim = sim
	add_child(axe)
	view.axe = axe
	view.warm_up()
	backgrounds = Backgrounds.new($WorldEnvironment.environment, $Sun, view.procedural, 0.0, Vector3(0, 1.6, 0))
	add_child(backgrounds)
	axe.struck.connect(on_strike)
	axe.calibrated.connect(save_grip)
	load_grip()
	add_board()
	http.panel = "res://woodcut/panel.html"
	http.route("/swing", swing)
	http.route("/newtree", newtree)
	var background := Backgrounds.setting()
	background.default = BACKGROUND
	background.group = "look"
	declare(SCHEMA + [background])
	# A standing tree is harmless and the board teaches, so the game is on from the start; the flow is the restart.
	game = GameFlow.adopt(self, "chop")
	game.start()
	wire_game()


func wire_game() -> void:
	game.started.connect(func() -> void: newtree({}))
	results = Results.adopt(self, game)


func _physics_process(delta: float) -> void:
	sim.advance(delta)
	if sim.phase != last_phase:
		on_phase(last_phase)
		last_phase = sim.phase
	board_age += delta
	if board_age > BOARD_REFRESH_S:
		board_age = 0.0
		refresh_board()


func puppet_cues(p: Puppet) -> void:
	WoodcutCues.run(p, self)


func on_strike(result: Dictionary) -> void:
	last_strike = result
	view.hit(result)
	sfx.play("thud", view.to_global(result.pos) if view.is_inside_tree() else null, 0.5)
	view.refresh()
	refresh_board()


func on_phase(from: String) -> void:
	view.refresh()
	if sim.phase == "done":
		keep_best()
		finish_tree()
	if from == "standing":
		await get_tree().create_timer(WoodcutSim.FALL_S - THUD_S).timeout
		for hand: XRController3D in [rig.left, rig.right]:
			rig.pulse(hand, 1.0, 0.3)


# --- settings ---

func apply_settings() -> void:
	var v := settings.values
	axe.lead = v.hand
	axe.pref = v.axe
	axe.haptics = v.haptics
	view.guide_on = v.guide
	set_quality(QUALITIES.find(v.quality))
	backgrounds.select(v.background)
	if not is_equal_approx(sim.radius, WoodcutSim.SIZES[v.size]):
		sim.new_tree(sim.marker_deg, WoodcutSim.SIZES[v.size])
		view.reset()
	refresh_board()


# Low: no MSAA, one short shadow split, fewer chips. Medium: 2x MSAA, two splits. High: 4x, four splits, glow.
func set_quality(i: int) -> void:
	i = maxi(i, 0)
	view.set_quality(i)
	var sun: DirectionalLight3D = $Sun
	sun.directional_shadow_mode = [DirectionalLight3D.SHADOW_ORTHOGONAL, DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS, DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS][i]
	sun.directional_shadow_max_distance = [12.0, 30.0, 60.0][i]
	get_viewport().msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][i]
	$WorldEnvironment.environment.glow_enabled = i == 2


func act(key: String, value: String) -> void:
	if game.act(key, value):
		return
	if key == "tree":
		newtree({})
	elif key == "grip" and value == "reset":
		axe.grip = WoodcutAxe.DEFAULT_GRIP
		DirAccess.remove_absolute(GRIP_SAVE)
	elif key == "grip":
		axe.calibrate_on_impact = true


func status() -> Dictionary:
	var n := sim.notch()
	return {"phase": sim.phase, "swings": sim.swings, "elapsed_s": snappedf(sim.elapsed_s, 0.1),
			"notch_cm": roundi(n.get("depth", 0.0) * 100.0), "back_cm": roundi(sim.back().get("depth", 0.0) * 100.0),
			"hinge_cm": roundi(sim.hinge() * 100.0), "marker_deg": roundi(sim.marker_deg),
			"fall_deg": null if sim.phase == "standing" else roundi(sim.fall_deg),
			"error_deg": null if sim.phase == "standing" else snappedf(sim.error_deg, 0.1),
			"rounds": "%d/%d" % [sim.rounds_done, WoodcutSim.ROUND_COUNT], "axe": axe.mode, "calibrating": axe.calibrate_on_impact,
			"last": last_strike.get("kind", "")}.merged(game.status())


# The result, with kcal and time, above the prompt: the prompt stands in front of the board.
func finish_tree() -> void:
	results.finish_lines("\n".join(board_lines(sim, record).slice(1)), sim.elapsed_s,
			"success" if record == null or sim.swings < record else "down")


func keep_best() -> void:
	record = Best.least(BEST_SAVE, settings.values.size)
	Best.offer_least(BEST_SAVE, settings.values.size, sim.swings)


func save_grip(g: Basis) -> void:
	FileAccess.open(GRIP_SAVE, FileAccess.WRITE).store_string(JSON.stringify([g.x, g.y, g.z].map(func(v: Vector3) -> Array: return [v.x, v.y, v.z])))
	rig.status.text = "axe calibrated"


func load_grip() -> void:
	if not FileAccess.file_exists(GRIP_SAVE):
		return
	var rows: Variant = JSON.parse_string(FileAccess.get_file_as_string(GRIP_SAVE))
	if not rows is Array or rows.size() != 3:
		return
	var axes: Array = rows.map(func(r: Array) -> Vector3: return Vector3(r[0], r[1], r[2]))
	axe.grip = Basis(axes[0], axes[1], axes[2])


# --- headless routes ---

static func vec(text: String, fallback: Vector3) -> Vector3:
	var p := text.split_floats(",")
	return Vector3(p[0], p[1], p[2]) if p.size() == 3 else fallback


func swing(q: Dictionary) -> Dictionary:
	var from := vec(q.get("from", ""), Vector3.ZERO)
	var to := vec(q.get("to", ""), Vector3.ZERO)
	var vel := (to - from) / (float(q.get("ms", 100)) / 1000.0)
	var dir := vel.normalized()
	var edge := vec(q.get("edge", ""), Vector3.UP.cross(Vector3(dir.x, 0, dir.z)).normalized())
	var mass := float(q.get("mass", WoodcutSim.mass_of("hatchet" if settings.values.axe == "hatchet" else "felling")))
	var r := sim.strike(from, to, vel, edge, mass)
	if not r.is_empty():
		on_strike(r)
	return {"result": {} if r.is_empty() else {"kind": r.kind, "alignment": r.alignment if r.has("alignment") else null,
			"added": r.get("added"), "energy": r.energy, "pos": [r.pos.x, r.pos.y, r.pos.z]}, "state": sim.state()}


# /newtree?bearing=&radius= for a chosen tree; a radius given here is for this tree only, the next settings change
# goes back to the tree size.
func newtree(q: Dictionary) -> Dictionary:
	if game.state != "playing":
		game.start()
	var radius := float(q.get("radius", WoodcutSim.SIZES[settings.values.size]))
	sim.new_tree(float(q["bearing"]) if q.has("bearing") else NAN, radius)
	last_phase = sim.phase
	view.reset()
	refresh_board()
	return sim.state()


# --- scoreboard ---

# Big, bright text on the shared dark plate, which fits itself to the lines (so they're short, broken by hand).
func add_board() -> void:
	board.transform = Transform3D(Basis.looking_at(BOARD_AT - Vector3(0, BOARD_AT.y, 0)), BOARD_AT)
	board.pixel_size = 0.0028
	board.font_size = 56
	board.outline_size = 0
	board.modulate = Color(1.0, 0.98, 0.9)
	HowToCard.back(board)
	add_child(board)


func refresh_board() -> void:
	board.text = "\n".join(board_lines(sim, record))


static func verdict(error_deg: float) -> String:
	return VERDICTS[VERDICTS.find_custom(func(v: Array) -> bool: return error_deg <= v[0])][1]


# How to fell until the first hit, then progress, then the fall's verdict and the tree's result against `fewest`
# (this size's fewest swings before it, or null).
static func board_lines(s: WoodcutSim, fewest: Variant) -> PackedStringArray:
	var out := PackedStringArray(["WOODCUT"])
	if s.phase == "standing" and s.swings == 0:
		out.append_array(HOW_TO)
		return out
	var fell := "felled %.0f° off the flag: %s" % [s.error_deg, verdict(s.error_deg)]
	match s.phase:
		"standing":
			var n := s.notch()
			out.append_array(["%d swings  %.0f s" % [s.swings, s.elapsed_s], "notch %.0f cm  back cut %.0f cm" % [n.get("depth", 0.0) * 100.0, s.back().get("depth", 0.0) * 100.0],
					"wood holding it: %.0f cm" % (s.hinge() * 100.0), "", "notch on the arrow side,", "back cut on the other side"])
		"falling":
			out.append_array(["TIMBER!", fell])
		"splitting":
			out.append_array([fell, "", "split the rounds on the block:", "%d / %d" % [s.rounds_done, WoodcutSim.ROUND_COUNT], "strike down along the dark line"])
		"done":
			var against := "first tree of this size"
			if fewest != null and s.swings < fewest:
				against = "NEW BEST (was %d swings)" % fewest
			elif fewest != null:
				against = "best %d swings" % fewest
			out.append_array(["DONE", fell, "%d swings  %.0f s" % [s.swings, s.elapsed_s], against])
	return out
