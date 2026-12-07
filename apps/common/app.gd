class_name App
extends Node3D

# Root script of an app scene (which instances common/rig.tscn as Rig and has an Http node). An app's _ready calls
# super() first, then declare(schema) once it knows its settings; apply_settings, act and status are its hooks.
# declare also builds the in-headset HUD (hud.gd) from the schema: the menu button opens and closes it.

@onready var rig: Node3D = $Rig
@onready var http: Node = $Http

var settings := Settings.new([], "")
var hud: Hud
var body: Body
# Set before declare by apps that hang guns at PistolPose: the controls tab then shows the grip angle.
var holds_pistols := false
var workout: Workout


func _ready() -> void:
	get_window().title = http.app_name()
	http.route("/settings", func(q: Dictionary) -> Dictionary:
		if not q.is_empty():
			settings.change(q)
		return settings.describe())
	http.route("/act", func(q: Dictionary) -> Dictionary:
		act(q.get("key", ""), q.get("v", ""))
		return state())
	http.route("/state", func(_q: Dictionary) -> Dictionary: return state())


# Loads user://<app>.json over the schema's defaults (format in settings.gd) and applies it now and on every change.
func declare(schema: Array) -> void:
	settings = Settings.new(schema + Controls.schema(holds_pistols, Controls.stick_seen()) + Workout.SCHEMA, "user://%s.json" % http.app_name())
	settings.changed.connect(apply_settings)
	settings.changed.connect(func() -> void: rig.tune_controls(settings.values))
	rig.tune_controls(settings.values)
	apply_settings()
	# Every app gets hands (apps that build their own keep theirs) and the arms.
	if get_tree().get_first_node_in_group("hands") == null:
		add_child(Hands.new(rig))
	body = Body.new(rig)
	rig.origin.add_child(body)
	var hands := get_tree().get_first_node_in_group("hands") as Hands
	if hands:
		body.regrip.connect(func() -> void: hands.hold(body.swapped))
	body.add_routes(http)
	workout = Workout.new(self)
	add_child(workout)
	workout.add_routes(http)
	hud = Hud.new(self)
	hud.panel.custom["workout"] = workout.build_tab
	rig.origin.add_child(hud)
	hud.add_routes(http)
	rig.menu_pressed.connect(func(_hand: XRController3D) -> void: hud.toggle())


func apply_settings() -> void:
	pass


# A button of an "action" entry was pressed.
func act(_key: String, _value: String) -> void:
	pass


# Shown in the page's readout, a flat dictionary of short values.
func status() -> Dictionary:
	return {}


func state() -> Dictionary:
	var s: Dictionary = rig.state().merged({"name": http.app_name(), "app": status()})
	if workout:
		s.workout = workout.live()
	return s
