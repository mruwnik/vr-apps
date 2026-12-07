class_name HudPanel
extends PanelContainer

# The HUD's 2D side, the same structure as the page (Settings.layout): the fixed "apps" and "general" tabs, then one per
# schema tab, a picker tab listing its groups first. Controls change values through Settings, the page's path.

signal redraw
signal switch_app(app: String)
# Recenter or home moved the play space, and the HUD with it.
signal moved

const FONT := 30
# A Start the hub never answered (no hub, or the app failed to launch) stops saying "switching" after this.
const SWITCH_GIVE_UP_MS := 30000
# Scrolling with the pad or stick under the ray: pixels per second at full deflection.
const SCROLL_PX_S := 900.0
const FIXED := ["apps", "general"]
const INK := Color(0.95, 0.95, 0.92)
const PAPER := Color(0.07, 0.07, 0.08, 0.96)
const RAISED := Color(0.2, 0.21, 0.23)
const LIT := Color(0.28, 0.42, 0.62)
const ON := Color(0.16, 0.45, 0.26)

# app.json "kind", in the order the apps tab lists them (tools/hub.py KINDS too); unset is a workout.
const KINDS := {"workout": "workouts", "game": "games", "calm": "calm", "tool": "tools"}

var settings: Settings
var act: Callable
var rig: Node3D
# The arms (body.gd), whose settings are the wearer's and show under general.
var avatar: Body
var apps: Array = []
var current_app := ""
# The app a Start asked the hub for; this app quits once the hub has it.
var switching := ""
var switch_ms := 0
var tab := "general"
var group := 0
# tab name -> index of its selected group, for tabs that list their groups beside the settings.
var chosen := {}
var tabs: Array
var bar := HBoxContainer.new()
var grip := Label.new()
var body := VBoxContainer.new()
var scroll := ScrollContainer.new()
var list := VBoxContainer.new()
var list_scroll := ScrollContainer.new()
var setters := {}
# tab name -> func(panel: HudPanel) that fills `body` instead of the tab's schema entries (the workout tab).
var custom := {}
var pending := {}
var dragging := ""


func _init(p_settings: Settings, p_act: Callable, p_rig: Node3D = null, p_avatar: Body = null) -> void:
	settings = p_settings
	act = p_act
	rig = p_rig
	avatar = p_avatar
	if avatar:
		avatar.settings.changed.connect(sync)
	tabs = Settings.layout(settings.schema.filter(func(e: Dictionary) -> bool: return e.get("hud", true)))
	theme = make_theme()
	add_theme_stylebox_override("panel", box(PAPER, 16))
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	add_child(column)
	grip.text = " ✥ move "
	grip.tooltip_text = "hold the trigger here to move the panel"
	grip.add_theme_stylebox_override("normal", box(RAISED, 8))
	bar.add_child(grip)
	for name in FIXED + tabs.map(func(t: Dictionary) -> String: return t.name):
		var b := button(name, show_tab.bind(name, -1))
		b.name = "tab-" + name
		b.toggle_mode = true
		bar.add_child(b)
	column.add_child(bar)
	var panes := HBoxContainer.new()
	panes.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panes.add_theme_constant_override("separation", 16)
	for pane in [list_scroll, scroll]:
		pane.size_flags_vertical = Control.SIZE_EXPAND_FILL
		pane.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		panes.add_child(pane)
	list_scroll.custom_minimum_size.x = 330
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 6)
	list_scroll.add_child(list)
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 10)
	scroll.add_child(body)
	column.add_child(panes)
	settings.changed.connect(sync)
	show_tab(tabs[0].name if not tabs.is_empty() else "general")


# `p_group`: the group to select in a tab that lists its groups (picker); -1 keeps the tab's last one.
func show_tab(name: String, p_group := -1) -> void:
	flush()
	if p_group >= 0:
		chosen[name] = p_group
	tab = name
	group = chosen.get(name, 0)
	setters.clear()
	for c in body.get_children() + list.get_children():
		c.get_parent().remove_child(c)
		c.queue_free()
	list_scroll.visible = false
	scroll.scroll_vertical = 0
	for b in bar.get_children():
		if b is Button:
			b.set_pressed_no_signal(b.name == "tab-" + name)
	match name:
		"apps":
			show_apps()
		"general":
			show_general()
		_ when custom.has(name):
			custom[name].call(self)
		_:
			show_schema(tabs[tabs.find_custom(func(t: Dictionary) -> bool: return t.name == name)])
	sync()


# Every app (res://<id>/<id>.tscn) with its app.json and screenshot.jpg; tools/hub.py's catalog() reads the same files.
static func catalog(root := "res://") -> Array:
	var ids := Array(DirAccess.get_directories_at(root)).filter(func(d: String) -> bool:
		return FileAccess.file_exists(root + d + "/" + d + ".tscn"))
	ids.sort()
	var found := ids.map(func(id: String) -> Dictionary:
		var json := root + id + "/app.json"
		var info: Variant = JSON.parse_string(FileAccess.get_file_as_string(json)) if FileAccess.file_exists(json) else {}
		var d: Dictionary = info if info is Dictionary else {}
		var shot := root + id + "/screenshot.jpg"
		return {"id": id, "name": d.get("name", id), "summary": d.get("summary", ""), "description": d.get("description", ""),
				"screenshot": shot if FileAccess.file_exists(shot) else "", "kind": d.get("kind", "workout")})
	found.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return [KINDS.keys().find(a.kind), a.id] < [KINDS.keys().find(b.kind), b.id])
	return found


# Apps on the side, like a picker tab; the selected one (first the running one) shows its description and Start.
func show_apps() -> void:
	if apps.is_empty():
		body.add_child(label("no apps found"))
		return
	if not chosen.has("apps"):
		group = maxi(0, apps.find_custom(func(a: Dictionary) -> bool: return a.id == current_app))
	list_scroll.visible = true
	for i in apps.size():
		if i == 0 or apps[i].kind != apps[i - 1].kind:
			list.add_child(label(KINDS.get(apps[i].kind, apps[i].kind)))
		var b := button(apps[i].name + (" ▸" if apps[i].id == current_app else ""), show_tab.bind("apps", i))
		b.toggle_mode = true
		b.set_pressed_no_signal(i == group)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.clip_text = true
		list.add_child(b)
	var a: Dictionary = apps[group]
	body.add_child(label(a.name + ("\n" + a.summary if a.summary != "" else "")))
	var start := button("running" if a.id == current_app else "Start", func() -> void:
		if a.id == current_app or switching != "":
			return
		switching = a.id
		switch_ms = Time.get_ticks_msec()
		switch_app.emit(a.id)
		show_tab("apps"))
	if switching != "" and Time.get_ticks_msec() - switch_ms > SWITCH_GIVE_UP_MS:
		switching = ""
	if switching != "":
		start.text = "switching to %s…" % apps[apps.find_custom(func(x: Dictionary) -> bool: return x.id == switching)].name
		start.disabled = true
	start.name = "start"
	body.add_child(start)
	if a.screenshot != "":
		var img := Image.load_from_file(ProjectSettings.globalize_path(a.screenshot))
		var pic := TextureRect.new()
		pic.texture = ImageTexture.create_from_image(img)
		pic.expand_mode = TextureRect.EXPAND_FIT_HEIGHT_PROPORTIONAL
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		body.add_child(pic)
	if a.description != "":
		body.add_child(label(a.description))


func show_general() -> void:
	if rig == null:
		return
	var row := HFlowContainer.new()
	row.add_child(button("recenter", func() -> void:
		rig.on_home.call()
		moved.emit()))
	row.add_child(button("home", func() -> void:
		rig.home()
		moved.emit()))
	body.add_child(row)
	body.add_child(note("recenter: puts you back on the start spot, facing the way the app starts\nhome: lines the room up with the world, wherever you stand"))
	body.add_child(slider({"key": "brightness", "type": "float", "min": 0.05, "max": 1.0, "step": 0.01},
			func(v: float) -> void: rig.set_brightness(v)))
	setters.brightness.call(rig.brightness)
	if settings.values.has("cue_volume"):
		body.add_child(control(settings.entry("cue_volume")))
	body.add_child(label(Room.summary(rig.room) + "\nset up with the room app"))
	if avatar == null:
		return
	body.add_child(button("calibrate body: stand in a T-pose after the countdown", func() -> void: avatar.calibrate()))
	for e in avatar.settings.schema:
		body.add_child(control(e, avatar.settings))


# A picker tab lists its groups on the left and shows the selected group's settings on the right.
func show_schema(t: Dictionary) -> void:
	list_scroll.visible = t.picker
	group = mini(group, t.groups.size() - 1)
	for i in t.groups.size() if t.picker else 0:
		var b := button(t.groups[i].name if t.groups[i].name != "" else t.name, show_tab.bind(t.name, i))
		b.name = "group-%d" % i
		b.toggle_mode = true
		b.set_pressed_no_signal(i == group)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.clip_text = true
		list.add_child(b)
	for i in t.groups.size():
		var g: Dictionary = t.groups[i]
		if t.picker and i != group:
			continue
		if g.name != "" and not t.picker:
			var h := label(g.name)
			h.add_theme_color_override("font_color", Color(0.7, 0.85, 1.0))
			body.add_child(h)
		for e in g.entries:
			body.add_child(control(e))
			if e.has("note"):
				body.add_child(note(e.note))


# A control for schema entry `e` of `s` (the app's settings unless given).
func control(e: Dictionary, s: Settings = settings) -> Control:
	var text: String = e.get("label", e.key.replace("_", " "))
	match e.type:
		"float", "int":
			return slider(e, func(v: float) -> void:
				if not pending.has(s):
					pending[s] = {}
				pending[s][e.key] = v)
		"bool":
			# An on|off pair, as on the page: a switch's state is hard to read at arm's length.
			return choices(e, s, text, [true, false], {true: "on", false: "off"})
	return choices(e, s, text, e.options, e.get("names", {}))


# A row of buttons: an action's, or a choice's with the current one lit.
func choices(e: Dictionary, s: Settings, text: String, options: Array, names: Dictionary) -> Control:
	var box_ := VBoxContainer.new()
	box_.add_child(label(text))
	var row := HFlowContainer.new()
	for o in options:
		var b := button(names.get(o, str(o)), (func() -> void: act.call(e.key, str(o))) if e.type == "action" else (func() -> void: s.change({e.key: o})))
		b.toggle_mode = e.type != "action"
		b.name = "%s-%s" % [e.key, names.get(o, str(o))]
		b.set_meta("option", str(o))
		row.add_child(b)
	box_.add_child(row)
	if e.type != "action":
		setters[e.key] = func(v: Variant) -> void:
			for b in row.get_children():
				b.set_pressed_no_signal(b.get_meta("option") == str(v))
	return box_


# A labelled slider; while dragged its value goes to `send` (the HUD flushes settings at a calm rate and on release).
func slider(e: Dictionary, send: Callable) -> Control:
	var col := VBoxContainer.new()
	var head := HBoxContainer.new()
	var name_ := label(e.get("label", e.key.replace("_", " ")))
	name_.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var value := label("")
	value.autowrap_mode = TextServer.AUTOWRAP_OFF
	head.add_child(name_)
	head.add_child(value)
	col.add_child(head)
	var s := HSlider.new()
	s.name = "s-" + e.key
	s.min_value = e.min
	s.max_value = e.max
	s.step = e.get("step", 1.0 if e.type == "int" else 0.01)
	s.custom_minimum_size.y = 56
	var shown := func(v: float) -> void: value.text = Settings.fmt(v, s.step, e.get("unit", ""))
	s.value_changed.connect(func(v: float) -> void:
		dragging = e.key
		shown.call(v)
		send.call(v))
	s.drag_ended.connect(func(_changed: bool) -> void:
		dragging = ""
		flush())
	col.add_child(s)
	setters[e.key] = func(v: Variant) -> void:
		if dragging != e.key:
			s.set_value_no_signal(v)
		shown.call(s.value)
	return col


# The pad or stick scrolls whichever pane is under the ray at `at` (viewport pixels); `amount` is -1..1, up positive.
func scroll_at(at: Vector2, amount: float, delta: float) -> void:
	for pane: ScrollContainer in [list_scroll, scroll]:
		if pane.visible and pane.get_global_rect().has_point(at):
			pane.scroll_vertical -= roundi(amount * SCROLL_PX_S * delta)
			redraw.emit()


func flush() -> void:
	var out := pending
	pending = {}
	for s: Settings in out:
		s.change(out[s])


func sync() -> void:
	for key in setters:
		if settings.values.has(key):
			setters[key].call(settings.values[key])
		elif avatar and avatar.settings.values.has(key):
			setters[key].call(avatar.settings.values[key])
	redraw.emit()


func note(text: String) -> Label:
	var n := label(text)
	n.add_theme_color_override("font_color", Color(0.7, 0.7, 0.75))
	return n


func label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


func button(text: String, pressed: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(pressed)
	return b


static func box(colour: Color, pad: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = colour
	s.set_corner_radius_all(10)
	s.set_content_margin_all(pad)
	return s


static func make_theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = FONT
	for type in ["Label", "Button", "CheckButton"]:
		t.set_color("font_color", type, INK)
	for type in ["Button", "CheckButton"]:
		t.set_color("font_pressed_color", type, INK)
		t.set_color("font_hover_color", type, INK)
		t.set_color("font_hover_pressed_color", type, INK)
	t.set_stylebox("normal", "Button", box(RAISED, 14))
	t.set_stylebox("hover", "Button", box(LIT, 14))
	t.set_stylebox("pressed", "Button", box(ON, 14))
	t.set_stylebox("hover_pressed", "Button", box(ON.lightened(0.15), 14))
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	for state in ["normal", "hover", "pressed", "hover_pressed"]:
		t.set_stylebox(state, "CheckButton", box({"normal": RAISED, "hover": LIT, "pressed": RAISED, "hover_pressed": LIT}[state], 14))
	t.set_stylebox("focus", "CheckButton", StyleBoxEmpty.new())
	var track := box(Color(0.35, 0.36, 0.38), 0)
	track.content_margin_top = 10
	track.content_margin_bottom = 10
	t.set_stylebox("slider", "HSlider", track)
	var fill := box(Color(0.45, 0.75, 0.5), 0)
	fill.content_margin_top = 10
	fill.content_margin_bottom = 10
	t.set_stylebox("grabber_area", "HSlider", fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", fill)
	var knob := Image.create(44, 44, false, Image.FORMAT_RGBA8)
	for y in 44:
		for x in 44:
			knob.set_pixel(x, y, INK if Vector2(x - 21.5, y - 21.5).length() < 21 else Color.TRANSPARENT)
	var tex := ImageTexture.create_from_image(knob)
	t.set_icon("grabber", "HSlider", tex)
	t.set_icon("grabber_highlight", "HSlider", tex)
	t.set_constant("h_separation", "HFlowContainer", 10)
	t.set_constant("v_separation", "HFlowContainer", 10)
	t.set_constant("scroll_bar_width", "ScrollContainer", 30)
	var bar_ := box(Color(0.3, 0.3, 0.32), 0)
	bar_.content_margin_left = 14
	t.set_stylebox("scroll", "VScrollBar", bar_)
	t.set_stylebox("grabber", "VScrollBar", box(Color(0.6, 0.6, 0.62), 14))
	t.set_stylebox("grabber_highlight", "VScrollBar", box(LIT, 14))
	t.set_stylebox("grabber_pressed", "VScrollBar", box(ON, 14))
	return t
