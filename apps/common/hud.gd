class_name Hud
extends Node3D

# The in-headset settings panel: HudPanel drawn into a SubViewport shown on a quad that stays where it was opened (in
# the play space, so it moves with the wearer's room, not with the head). Each wand points with a ray; the trigger
# clicks and drags, forwarded as mouse events. The viewport draws only while open and after something changed.

const SIZE := Vector2(0.8, 0.6)
const PIXELS := Vector2i(1280, 960)
const DISTANCE := 0.7
const BELOW_EYE := 0.15
const REACH := 4.0
const BEAM := Color(0.55, 0.85, 1.0)
const SCROLL_DEADZONE := 0.3

var app: Node3D
var rig: Node3D
var view := SubViewport.new()
var panel: HudPanel
var quad := MeshInstance3D.new()
var pointers := {}
var active := "right"
var down := false
var moving := {}
var last_px := Vector2(-1, -1)
var since_flush := 0.0


func _init(p_app: Node3D) -> void:
	app = p_app
	rig = app.rig
	rig.captured = captures
	add_to_group("hud")
	view.size = PIXELS
	view.disable_3d = true
	view.gui_embed_subwindows = true
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	panel = HudPanel.new(app.settings, app.act, rig, app.body)
	panel.apps = HudPanel.catalog()
	panel.current_app = app.http.app_name() if app.is_inside_tree() else ""
	panel.size = PIXELS
	panel.redraw.connect(redraw)
	panel.switch_app.connect(switch_app)
	panel.moved.connect(func() -> void: open())
	view.add_child(panel)
	add_child(view)
	var mesh := QuadMesh.new()
	mesh.size = SIZE
	quad.mesh = mesh
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_texture = view.get_texture()
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	overlay(m, 125)
	quad.material_override = m
	add_child(quad)
	for hand in [rig.left, rig.right]:
		var beam := mark(BoxMesh.new(), BEAM, 126)
		(beam.mesh as BoxMesh).size = Vector3(0.003, 0.003, 1)
		var dot := mark(SphereMesh.new(), Color.WHITE, 127)
		(dot.mesh as SphereMesh).radius = 0.008
		(dot.mesh as SphereMesh).height = 0.016
		pointers[rig.side(hand)] = {"hand": hand, "beam": beam, "dot": dot, "px": null, "was": false}
	visible = false
	set_process(false)


# Drawn after the scene, without a depth test, so nothing in the world hides the HUD; priority orders panel, beam, dot.
static func overlay(m: StandardMaterial3D, priority: int) -> void:
	m.no_depth_test = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.render_priority = priority


func mark(mesh: PrimitiveMesh, colour: Color, priority: int) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = colour
	overlay(mat, priority)
	m.material_override = mat
	m.visible = false
	return m


func toggle() -> void:
	if visible:
		close()
	else:
		open()


# In front of the head, a little below the eyes, facing them; then it stays put in the room.
func open(eye: Variant = null) -> void:
	var head: Transform3D = rig.camera.global_transform if eye == null else eye
	var forward := -head.basis.z
	forward.y = 0
	forward = forward.normalized() if forward.length() > 0.01 else Vector3.FORWARD
	var at := head.origin + forward * DISTANCE + Vector3.DOWN * BELOW_EYE
	place(at, head.origin)
	visible = true
	set_process(true)
	for p in pointers.values():
		if p.beam.get_parent() == null:
			p.hand.add_child(p.beam)
			p.hand.add_child(p.dot)
	redraw()


func close() -> void:
	panel.flush()
	visible = false
	set_process(false)
	moving = {}
	for p in pointers.values():
		p.beam.visible = false
		p.dot.visible = false
		p.px = null


# Upright, facing `eye`. The HUD lives in the play space, so recenters and slides carry it along.
func place(at: Vector3, eye: Vector3) -> void:
	var look := at - eye
	look.y = 0
	global_transform = Transform3D(Basis.looking_at(look if look.length() > 0.01 else Vector3.FORWARD), at)


func redraw() -> void:
	view.render_target_update_mode = SubViewport.UPDATE_ONCE


# Whether `side`'s trigger belongs to the HUD now (hands.gd asks before grabbing).
func captures(side: String) -> bool:
	return visible and (pointers[side].px != null or moving.get("side") == side)


func _process(delta: float) -> void:
	for side in pointers:
		aim(side)
	for side in pointers:
		var p: Dictionary = pointers[side]
		var pressed: bool = rig.pressed(p.hand, "trigger_click", true)
		if pressed and not p.was and p.px != null:
			active = side
		p.was = pressed
		var tilt: Vector2 = rig.vector(p.hand, "pad") + rig.vector(p.hand, "stick")
		if p.px != null and absf(tilt.y) > SCROLL_DEADZONE:
			panel.scroll_at(p.px, tilt.y, delta)
	drive(pointers[active])
	since_flush += delta
	if since_flush > 0.1:
		since_flush = 0.0
		panel.flush()


# Where `side`'s ray meets the quad, in viewport pixels (null when it misses), and its beam and dot.
func aim(side: String) -> void:
	var p: Dictionary = pointers[side]
	var hand: XRController3D = p.hand
	var from := hand.global_position
	var dir := -hand.global_basis.z
	var n := global_basis.z
	var px: Variant = null
	var denom := dir.dot(n)
	var t := (global_position - from).dot(n) / denom if absf(denom) > 1e-4 else -1.0
	if t > 0 and t < REACH:
		var local := global_transform.affine_inverse() * (from + dir * t)
		if absf(local.x) <= SIZE.x / 2 and absf(local.y) <= SIZE.y / 2:
			px = Vector2((local.x / SIZE.x + 0.5) * PIXELS.x, (0.5 - local.y / SIZE.y) * PIXELS.y)
	p.px = px
	p.beam.visible = px != null
	p.dot.visible = px != null
	if px != null:
		p.beam.scale = Vector3(1, 1, t)
		p.beam.position = Vector3(0, 0, -t / 2)
		p.dot.position = Vector3(0, 0, -t)


# The active pointer's motion and trigger as mouse events; pressing on the grip moves the HUD instead.
func drive(p: Dictionary) -> void:
	var pressed: bool = rig.pressed(p.hand, "trigger_click", true)
	if not moving.is_empty():
		if pressed:
			global_transform = moving.hand.global_transform * moving.rel
			return
		place(global_position, rig.camera.global_position)
		moving = {}
		return
	var px: Variant = p.px
	if px == null and not down:
		return
	var at: Vector2 = px if px != null else last_px
	if pressed and not down and panel.grip.get_global_rect().has_point(at):
		moving = {"side": rig.side(p.hand), "hand": p.hand, "rel": p.hand.global_transform.affine_inverse() * global_transform}
		return
	if at.distance_to(last_px) > 0.5:
		pointer(at, pressed)
	if pressed != down:
		click(at, pressed)
		rig.pulse(p.hand, 0.2, 0.02)


func pointer(at: Vector2, pressed: bool) -> void:
	var e := InputEventMouseMotion.new()
	e.position = at
	e.global_position = at
	e.relative = at - last_px if last_px.x >= 0 else Vector2.ZERO
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	last_px = at
	view.push_input(e, true)
	redraw()


func click(at: Vector2, pressed: bool) -> void:
	var e := InputEventMouseButton.new()
	e.position = at
	e.global_position = at
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = pressed
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	down = pressed
	view.push_input(e, true)
	redraw()


# The hub on :8080, or VR_HUB_URL: run.sh gives test instances none (the live hub would drive the headset) unless a
# test hub passes its own.
static func hub_url() -> String:
	return OS.get_environment("VR_HUB_URL") if OS.has_environment("VR_HUB_URL") else "http://127.0.0.1:8080"


# The hub asks this app to quit (/quit), then starts the new one; the runtime keeps running. Only a page load switches
# (hub.py), hence the Accept.
func switch_app(a: String) -> void:
	if hub_url() == "":
		return
	var go := HTTPRequest.new()
	add_child(go)
	go.request(hub_url() + "/" + a, ["Accept: text/html"])


# Headless driving for checks: /hud?open=1|0 [x= y= z= yaw= : a head pose in the world, as /snap takes], tab=, group=,
# click=x,y (viewport pixels), scroll=x,y,amount (a second of pad/stick at amount, -1..1, over pixel x,y).
func add_routes(http: Node) -> void:
	http.route("/hud", func(q: Dictionary) -> Dictionary:
		if q.get("open") == "1" and q.has("x"):
			open(Transform3D(Basis(Vector3.UP, deg_to_rad(float(q.get("yaw", 0)))), Vector3(float(q.x), float(q.y), float(q.z))))
		elif q.get("open") == "1":
			open()
		elif q.get("open") == "0":
			close()
		if q.has("tab"):
			panel.show_tab(q.tab, int(q.get("group", -1)))
		if q.has("scroll"):
			var s: PackedStringArray = q.scroll.split(",")
			panel.scroll_at(Vector2(float(s[0]), float(s[1])), float(s[2]), 1.0)
		if q.has("click"):
			var xy: PackedStringArray = q.click.split(",")
			var at := Vector2(float(xy[0]), float(xy[1]))
			pointer(at, false)
			click(at, true)
			click(at, false)
		return {"open": visible, "tab": panel.tab, "group": panel.group, "apps": panel.apps,
				"pointers": pointers.keys().filter(func(s: String) -> bool: return pointers[s].px != null)})
