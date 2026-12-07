extends App

const LANTERN_REST := 1.0
const GLOW_REST := 0.4
const LANTERN_FLASH := 3.0
const STATUS_REST := Color(0.6, 0.9, 0.6)
const AMBER := Color(1.0, 0.8, 0.4)

@onready var night: Node3D = $Night
@onready var lighthouses: Node3D = $Lighthouses

var lanterns := {}

func _ready() -> void:
	super()
	# The stations are fixed in the tracked space, so they ride along with the play-space origin.
	lighthouses.reparent(rig.origin, false)
	for hand in [rig.left, rig.right]:
		lanterns[hand] = add_lantern(hand)
	rig.button.connect(on_button)
	lighthouses.targets.assign([rig.left, rig.right, rig.camera])
	lighthouses.swept.connect(on_swept)
	http.panel = "res://moor/panel.html"
	declare([{"key": "ground", "type": "action", "options": ["forget"], "label": "glowing ground"},
			{"key": "board", "type": "choice", "options": ["welcome", "dev journal"], "default": "welcome", "label": "board"}])
	# The moor is where a session starts: the menu opens on the workouts.
	hud.panel.show_tab("workout")
	apply_settings()

func apply_settings() -> void:
	night.journal = settings.values.board == "dev journal"
	night.refresh_sign(true)
	# declare applies the settings before it adds the workout; _ready applies them again after.
	if workout:
		workout.fetch_week(func() -> void:
			night.week = Workout.week_line(workout.week_now)
			night.refresh_sign(true))

func act(key: String, _value: String) -> void:
	if key == "ground":
		night.forget()

func status() -> Dictionary:
	return {"lighthouses": lighthouses.summary()}

func _process(delta: float) -> void:
	for l in lanterns.values():
		l.mat.emission_energy_multiplier = lerpf(l.mat.emission_energy_multiplier, LANTERN_REST, delta * 4)
		l.glow.light_energy = lerpf(l.glow.light_energy, GLOW_REST, delta * 4)
	rig.status.modulate = rig.status.modulate.lerp(STATUS_REST, minf(delta * 4, 1.0))

func add_lantern(hand: Node3D) -> Dictionary:
	var mat := StandardMaterial3D.new()
	mat.emission_enabled = true
	mat.emission = AMBER
	mat.emission_energy_multiplier = LANTERN_REST
	var mesh := SphereMesh.new()
	mesh.radius = 0.03
	mesh.height = 0.06
	mesh.material = mat
	var lantern := MeshInstance3D.new()
	lantern.name = "Lantern"
	lantern.mesh = mesh
	hand.add_child(lantern)
	var glow := OmniLight3D.new()
	glow.name = "Glow"
	glow.light_color = AMBER
	glow.omni_range = 2.0
	glow.light_energy = GLOW_REST
	glow.shadow_enabled = false
	hand.add_child(glow)
	return {"mat": mat, "glow": glow}

func on_swept(target: Node3D) -> void:
	if target == rig.camera:
		rig.status.modulate = Color.WHITE
		return
	var l: Dictionary = lanterns[target]
	l.mat.emission_energy_multiplier = LANTERN_FLASH
	l.glow.light_energy = LANTERN_FLASH

func on_button(hand: XRController3D, action: String) -> void:
	if action != "trigger_click":
		return
	var c := Color.from_hsv(randf(), 0.8, 0.9)
	lanterns[hand].mat.emission = c
	lanterns[hand].glow.light_color = c
