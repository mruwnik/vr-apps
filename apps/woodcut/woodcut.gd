extends App

const AxeScript := preload("res://woodcut/axe.gd")
const GRIP_SAVE := "user://axe.json"
const BOARD_AT := Vector3(-1.3, 1.5, -0.4)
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
var backgrounds: Backgrounds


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
	view.refresh()
	refresh_board()


func on_phase(from: String) -> void:
	view.refresh()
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
			"last": last_strike.get("kind", "")}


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
	var radius := float(q.get("radius", WoodcutSim.SIZES[settings.values.size]))
	sim.new_tree(float(q["bearing"]) if q.has("bearing") else NAN, radius)
	last_phase = sim.phase
	view.reset()
	refresh_board()
	return sim.state()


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
	board.font_size = 36
	board.position = Vector3(0, 0, 0.02)
	board.modulate = Color(0.85, 0.95, 0.8)
	panel.add_child(board)


func refresh_board() -> void:
	var n := sim.notch()
	var lines := ["WOODCUT  %s" % sim.phase, "swings %d  %.0f s" % [sim.swings, sim.elapsed_s],
			"notch %.0f cm  back %.0f cm" % [n.get("depth", 0.0) * 100.0, sim.back().get("depth", 0.0) * 100.0],
			"hinge %.0f cm" % (sim.hinge() * 100.0), "marker %.0f deg" % sim.marker_deg]
	if sim.phase != "standing":
		lines.append("fell %.0f deg, error %.0f deg" % [sim.fall_deg, sim.error_deg])
	if sim.phase in ["splitting", "done"]:
		lines.append("rounds %d / %d" % [sim.rounds_done, WoodcutSim.ROUND_COUNT])
	board.text = "\n".join(lines)
