class_name HowToCard
extends Node3D
# A short "how to hold and use it" card on a dark plate, for a first launch. The app adds SETTING to its schema,
# places the card, sets `visible` from settings.values.howto in apply_settings and clears the setting at the first
# success; the HUD's toggle brings it back; set_text() for a card that changes step by step. back(label) puts any other
# label (a scoreboard) on the same plate, refitted as its text changes.

const SETTING := {"key": "howto", "type": "bool", "default": true, "label": "how-to card", "group": "how to"}
const PIXEL := 0.0014
const MARGIN := 0.05
# For a card read from 1.5 m or more beside the play (the rhythm games'), rather than at arm's length.
const FAR_SCALE := 1.3

var label := Label3D.new()
var back_plate := plate()
# Set by follow(): the card then shows itself between games while the setting is on.
var settings: Settings
var game: GameFlow


func _init(text: String) -> void:
	label.font_size = 40
	label.pixel_size = PIXEL
	label.outline_size = 8
	label.modulate = Color(1.0, 0.97, 0.88)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	label.position.z = 0.005
	add_child(label)
	add_child(back_plate)
	set_text(text)


func set_text(text: String) -> void:
	label.text = text
	label.position.x = MARGIN - fit(back_plate, label).x / 2.0


# For a game played facing its targets, where a card in play would be in the way: visible between games while the
# setting is on; the app calls learned() when a game is finished.
func follow(p_settings: Settings, p_game: GameFlow) -> void:
	settings = p_settings
	game = p_game
	# Out of the way through the start's count-in too, which pauses the app.
	process_mode = Node.PROCESS_MODE_ALWAYS


func _process(_delta: float) -> void:
	if settings:
		visible = settings.values.howto and game.state != "playing" and not game.quiet


func learned() -> void:
	if settings and settings.values.howto:
		settings.change({"howto": false})


# Stands at `at` facing a wearer at the room centre.
func face_from(at: Vector3, eye := Vector3(0.0, 1.6, 0.0)) -> void:
	var to := Vector3(eye.x - at.x, 0.0, eye.z - at.z)
	transform = Transform3D(Basis.looking_at(-to), at)


static func plate() -> MeshInstance3D:
	var p := MeshInstance3D.new()
	p.mesh = QuadMesh.new()
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	# Near opaque: a bright floor (beatshot's sand) showing through greys the text.
	m.albedo_color = Color(0.04, 0.05, 0.06, 0.96)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	p.material_override = m
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p


# Sizes `p` to `label`'s text (an estimate from its longest line and line count) and returns the size.
static func fit(p: MeshInstance3D, label: Label3D) -> Vector2:
	var lines := label.text.split("\n")
	var widest: int = Array(lines).map(func(l: String) -> int: return l.length()).max()
	var em := label.font_size * label.pixel_size
	var size := Vector2(widest * 0.5 * em, lines.size() * 1.25 * em) + Vector2.ONE * 2.0 * MARGIN
	(p.mesh as QuadMesh).size = size
	return size


# A dark plate under `label` that follows its text, alignment, billboard and depth test (as set when back() is called);
# hidden while it says nothing.
static func back(label: Label3D) -> MeshInstance3D:
	var b := Backing.new(label)
	label.add_child(b)
	return b


class Backing extends MeshInstance3D:
	var label: Label3D
	var shown := "\n"

	func _init(p_label: Label3D) -> void:
		label = p_label
		var p := HowToCard.plate()
		mesh = p.mesh
		material_override = p.material_override
		cast_shadow = p.cast_shadow
		p.free()
		var m := material_override as StandardMaterial3D
		m.no_depth_test = label.no_depth_test
		m.render_priority = label.render_priority - 1
		m.billboard_mode = label.billboard
		m.billboard_keep_scale = true
		position.z = -0.01

	func _process(_delta: float) -> void:
		if label.text == shown:
			return
		shown = label.text
		visible = shown.strip_edges() != ""
		var size := HowToCard.fit(self, label) / 2.0 - Vector2.ONE * HowToCard.MARGIN
		position.x = {HORIZONTAL_ALIGNMENT_LEFT: size.x, HORIZONTAL_ALIGNMENT_RIGHT: -size.x}.get(label.horizontal_alignment, 0.0)
		position.y = {VERTICAL_ALIGNMENT_TOP: -size.y, VERTICAL_ALIGNMENT_BOTTOM: size.y}.get(label.vertical_alignment, 0.0)
