class_name Hints
extends Node

# Labels at the wands: what menu does, for a new wearer's first sessions and again after a long idle (gone once menu
# has been pressed), and a moment's note of what a long press just did.
const SESSIONS := 10
const IDLE_S := 120.0
const FLASH_S := 1.5
const TEXT := "menu: apps & settings\nhold menu: recenter"
const NO_ROOM := "\nno room set up yet:\nmenu > apps > Room setup"
const SAVE := "user://hints.json"
# Above the wand's trackpad, toward the wearer.
const AT := Vector3(0.0, 0.07, 0.06)

var rig: Node3D
var labels := {}
var teaching := false
var idle := 0.0
# side -> seconds left of a flashed note
var notes := {}
# Room setup turns this off: it is where the nudge points.
var nudge_room := true


func _init(p_rig: Node3D, save := SAVE) -> void:
	rig = p_rig
	var seen: Variant = JSON.parse_string(FileAccess.get_file_as_string(save)) if FileAccess.file_exists(save) else null
	var sessions: int = (seen.get("sessions", 0) if seen is Dictionary else 0) + 1
	FileAccess.open(save, FileAccess.WRITE).store_string(JSON.stringify({"sessions": sessions}))
	teaching = sessions <= SESSIONS
	for side in ["left", "right"]:
		var l := Label3D.new()
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.pixel_size = 0.0006
		l.font_size = 36
		l.outline_size = 10
		l.outline_modulate = Color(0.05, 0.05, 0.1)
		l.no_depth_test = true
		l.render_priority = 10
		l.position = AT
		l.visible = false
		(rig.left if side == "left" else rig.right).add_child(l)
		labels[side] = l


func on_button(action: String) -> void:
	idle = 0.0
	if action == "menu":
		teaching = false


func flash(hand: XRController3D, text: String) -> void:
	var side := "left" if hand == rig.left else "right"
	labels[side].text = text
	notes[side] = FLASH_S
	rig.pulse(hand, 0.8, 0.12)


func _process(delta: float) -> void:
	step(delta)


func step(delta: float) -> void:
	idle += delta
	teaching = teaching or idle >= IDLE_S
	for side: String in labels:
		var left: float = notes.get(side, 0.0) - delta
		notes[side] = left
		labels[side].visible = left > 0.0 or teaching
		if left <= 0.0:
			labels[side].text = TEXT + (NO_ROOM if nudge_room and rig.room.is_empty() else "")
