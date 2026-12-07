extends App

# Room setup (capture.gd has the measurements). Buttons float in front of the wearer: Floor, Boundary, Forward,
# Obstacles pick what the trigger does (any order, any time, each shows when it is done), Undo, Save, Done. Point a wand
# at a button and pull the trigger to press it; pointing anywhere else, the trigger does the picked thing and the grip
# undoes. Every press flashes and buzzes. The boundary is drawn as walls of grid as it grows. Works in the runtime's
# stage space: the rig runs with no room, so world = stage, and everything hangs off the XR origin.

const CYAN := Color(0.3, 0.85, 1.0)
const AMBER := Color(1.0, 0.75, 0.2)
const GREEN := Color(0.4, 1.0, 0.5)
const RED := Color(1.0, 0.35, 0.3)
const RING_DOWN := Basis(Vector3.RIGHT, -PI / 2)
const BUTTON := Vector2(0.17, 0.075)
const BUTTONS := {
	"floor": Vector2(-0.27, 0.05), "boundary": Vector2(-0.09, 0.05), "forward": Vector2(0.09, 0.05), "obstacles": Vector2(0.27, 0.05),
	"undo": Vector2(-0.18, -0.05), "save": Vector2(0.0, -0.05), "done": Vector2(0.18, -0.05),
}
const HINT := {
	"floor": "Touch the floor with a wand and pull the trigger, twice.",
	"boundary": "Touch the floor at each corner of your free space, then the first corner again.",
	"forward": "Face the way you want to be forward and pull the trigger.",
	"obstacles": "Optional: hold the trigger and run the wand along a desk's edge.",
}
const ACTION := {"floor": "touch floor", "boundary": "corner", "forward": "set forward", "obstacles": "trace"}
const NOTE_S := 2.5
const NEWS := {
	"floor 1/2": ["once more, a little to the side", CYAN], "floor": ["floor set", GREEN], "corner": ["corner", CYAN],
	"closed": ["boundary done", GREEN], "crosses": ["the edges cross: undo the last corner", RED],
	"already closed": ["done: press Boundary to start it again", AMBER], "forward": ["forward set", GREEN],
	"obstacle": ["furniture added", GREEN], "trace an edge": ["hold the trigger and move along the edge", RED],
	"undo": ["undone", AMBER], "nothing": ["nothing to undo here", AMBER],
}

var capture := RoomCapture.new()
var saved := Room.load_config(Room.path())
var news := ["", CYAN]
var dirty := true
var held := {}
var pointing := {}
var on_panel := {}
var preview: Node3D
var walls: MeshInstance3D
var floor_grid: MeshInstance3D
var lines: MeshInstance3D
var panel: Node3D
var buttons := {}
var title: Label3D
var footer: Label3D
var hint: Label3D
var ghost: Node3D
var close_ring: MeshInstance3D
var flashes: Array = []
var notes: Array = []
var wand_labels := {}
var clock := 0.0
# The highest the head has been: the panel stays at standing chest height while the wearer crouches to touch the floor.
var standing := -INF


func _ready() -> void:
	super()
	rig.set_room({})
	rig.chaperone.visible = false
	rig.hints.nudge_room = false
	# Tuned live through the HUD: the world keeps running under it.
	pause_with_hud = false
	declare(schema())
	build()
	http.panel = "res://room/panel.html"
	http.route("/capture", inject)
	http.route("/press", func(q: Dictionary) -> Dictionary:
		push(q.get("b", ""), rig.right)
		return status())
	place_panel()
	refresh()


# The SteamVR import only shows when there is something to import.
static func schema() -> Array:
	var options := ["start over"] + (["import SteamVR room"] if not Room.boundary(SteamVR.import_current()).is_empty() else [])
	return [{"key": "room", "type": "action", "options": options, "label": "room",
			"note": "start over: drops the marks not yet saved (the saved room file stays until Save)"}]


func act(key: String, value: String) -> void:
	match [key, value]:
		["room", "start over"]:
			capture = RoomCapture.new()
			news = ["started over", AMBER]
		["room", "import SteamVR room"]:
			var c := SteamVR.import_current()
			if Room.boundary(c).is_empty():
				news = ["the SteamVR room file has no walls: nothing imported", RED]
			else:
				saved = c
				Room.save(Room.path(), saved)
				news = ["imported: " + Room.summary(saved), GREEN]
	refresh()


# --- input ---

func _process(delta: float) -> void:
	clock += delta
	for hand: XRController3D in [rig.left, rig.right]:
		var side: String = rig.side(hand)
		pointing[side] = aimed_button(hand)
		var trig: bool = rig.pressed(hand, "trigger_click") and not hud.captures(side)
		var grip: bool = rig.pressed(hand, "grab_click") and not hud.captures(side)
		if trig and not held.get(side + "t", false):
			on_panel[side] = pointing[side] != null
			if on_panel[side]:
				push(pointing[side], hand)
			else:
				answer(hand, capture.press(side, hand.transform, rig.camera.transform))
		elif trig and not on_panel.get(side, false):
			capture.hold(side, hand.transform)
		elif not trig and held.get(side + "t", false) and not on_panel.get(side, false):
			answer(hand, capture.release(side))
		if grip and not held.get(side + "g", false):
			answer(hand, capture.undo())
		held[side + "t"] = trig
		held[side + "g"] = grip
	animate(delta)
	refresh()


# The button a wand's aim ray hits, or null when it misses the panel.
func aimed_button(hand: XRController3D) -> Variant:
	var to_panel := panel.global_transform.affine_inverse()
	var from := to_panel * hand.global_position
	var dir := to_panel.basis * -hand.global_basis.z
	# The panel faces the wearer along its +Z: only a wand in front of it, pointing at it, from close by.
	if from.z <= 0 or dir.z > -1e-3 or -from.z / dir.z > 1.5:
		return null
	var hit := from + dir * (-from.z / dir.z)
	if absf(hit.x) > 0.4 or absf(hit.y) > 0.2:
		return null
	for b in BUTTONS:
		if Rect2(BUTTONS[b] - BUTTON / 2, BUTTON).has_point(Vector2(hit.x, hit.y)):
			return b
	return ""


func push(b: String, hand: XRController3D) -> void:
	print("room button ", b if b != "" else "(panel)", " ", rig.side(hand),)
	match b:
		"": return
		"undo": answer(hand, capture.undo())
		"save", "done":
			if not capture.can_save():
				news = ["set the floor first", RED]
				buzz(hand, true)
				return
			saved = capture.config()
			Room.save(Room.path(), saved)
			dirty = false
			news = ["saved: every app uses this room from its next start", GREEN]
			print("room saved: ", Room.summary(saved))
			buzz(hand, false)
			if b == "done":
				hud.open()
				hud.panel.show_tab("apps", -1)
		_:
			capture.select(b)
			news = ["", CYAN]
			buzz(hand, false)


func answer(hand: XRController3D, event: String) -> void:
	if event == "":
		return
	news = NEWS.get(event, [event, CYAN])
	dirty = dirty or event in ["floor", "closed", "forward", "obstacle", "undo"]
	buzz(hand, news[1] == RED)
	flash(hand.transform.origin, news[1], news[0])
	print("room ", capture.mode, " ", event)


func buzz(hand: XRController3D, error: bool) -> void:
	rig.pulse(hand, 0.3 if error else 0.8, 0.25 if error else 0.06)


# Headless: /capture?side=right&x=&y=&z=&yaw=&pitch=&do=press|hold|release|undo, a stage-space wand pose.
func inject(q: Dictionary) -> Dictionary:
	var side: String = q.get("side", "right")
	var hand: XRController3D = rig.left if side == "left" else rig.right
	var pose := Transform3D(Basis.from_euler(Vector3(deg_to_rad(float(q.get("pitch", 0))), deg_to_rad(float(q.get("yaw", 0))), 0)),
			Vector3(float(q.get("x", 0)), float(q.get("y", 0)), float(q.get("z", 0))))
	match q.get("do", "press"):
		"press":
			answer(hand, capture.press(side, pose, rig.camera.transform))
			answer(hand, capture.release(side))
		"hold": capture.hold(side, pose) if capture.strokes.has(side) else answer(hand, capture.press(side, pose, rig.camera.transform))
		"release": answer(hand, capture.release(side))
		"undo": answer(hand, capture.undo())
	return status()


func puppet_cues(p: Puppet) -> void:
	RoomCues.run(p, self)


func button_position(b: String) -> Vector3:
	return panel.global_transform * Vector3(BUTTONS[b].x, BUTTONS[b].y, 0)


# --- scene ---

static func material(c: Color, alpha: float, on_top := false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = Color(c, alpha)
	m.no_depth_test = on_top
	m.render_priority = 10 if on_top else 0
	return m


func label(size: int, colour := Color.WHITE) -> Label3D:
	var l := Label3D.new()
	l.font_size = size
	l.pixel_size = 0.0005
	l.outline_size = 8
	l.modulate = colour
	l.width = 1500
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.no_depth_test = true
	l.render_priority = 12
	l.outline_render_priority = 11
	return l


func grid_material(alpha: float, cell: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = preload("res://common/chaperone.gdshader")
	m.set_shader_parameter("reach", 1000.0)
	m.set_shader_parameter("color", Color(CYAN, alpha))
	m.set_shader_parameter("cell", cell)
	return m


func build() -> void:
	var o: XROrigin3D = rig.origin
	preview = Node3D.new()
	o.add_child(preview)
	walls = MeshInstance3D.new()
	walls.material_override = grid_material(0.9, 0.25)
	o.add_child(walls)
	floor_grid = MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(10, 10)
	floor_grid.mesh = plane
	floor_grid.material_override = grid_material(0.25, 0.5)
	preview.add_child(floor_grid)
	lines = MeshInstance3D.new()
	lines.mesh = ImmediateMesh.new()
	lines.material_override = material(AMBER, 1.0, true)
	o.add_child(lines)
	panel = Node3D.new()
	o.add_child(panel)
	var back := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(0.8, 0.36)
	back.mesh = quad
	back.position = Vector3(0, 0.02, -0.002)
	back.material_override = material(Color(0.05, 0.07, 0.1), 0.85, true)
	back.material_override.render_priority = 9
	panel.add_child(back)
	for b in BUTTONS:
		var m := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = BUTTON
		m.mesh = q
		m.position = Vector3(BUTTONS[b].x, BUTTONS[b].y, 0)
		m.material_override = material(Color(0.2, 0.25, 0.3), 1.0, true)
		var l := label(34)
		l.position = m.position + Vector3(0, 0, 0.001)
		l.width = 320
		panel.add_child(m)
		panel.add_child(l)
		buttons[b] = {"mesh": m, "label": l}
	title = label(30)
	title.position = Vector3(0, 0.135, 0.001)
	panel.add_child(title)
	footer = label(26)
	footer.position = Vector3(0, -0.12, 0.001)
	panel.add_child(footer)
	hint = label(56, AMBER)
	hint.pixel_size = 0.001
	hint.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	o.add_child(hint)
	ghost = ghost_wand()
	o.add_child(ghost)
	close_ring = MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.22
	torus.outer_radius = 0.28
	close_ring.mesh = torus
	close_ring.material_override = material(GREEN, 0.8)
	o.add_child(close_ring)
	for hand: XRController3D in [rig.left, rig.right]:
		var trig := label(28)
		trig.pixel_size = 0.0006
		trig.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		trig.position = Vector3(0, -0.08, 0.06)
		var grip := trig.duplicate() as Label3D
		grip.position = Vector3(0, 0.03, 0.15)
		grip.modulate = AMBER
		grip.text = "grip: undo"
		hand.add_child(trig)
		hand.add_child(grip)
		wand_labels[hand] = trig


# A see-through Vive wand, ring down, that demonstrates the touch.
func ghost_wand() -> Node3D:
	var g := Node3D.new()
	var m := material(CYAN, 0.45, true)
	var handle := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.02
	cyl.bottom_radius = 0.018
	cyl.height = 0.15
	handle.mesh = cyl
	handle.transform = Transform3D(Basis(Vector3.RIGHT, PI / 2), Vector3(0, -0.01, 0.09))
	handle.material_override = m
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.045
	torus.outer_radius = 0.06
	ring.mesh = torus
	ring.transform = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-55)), Vector3(0, -0.035, -0.015))
	ring.material_override = m
	g.add_child(handle)
	g.add_child(ring)
	return g


func head_forward() -> Vector3:
	var f: Vector3 = -rig.camera.transform.basis.z
	return Vector3(f.x, 0, f.z).normalized() if Vector2(f.x, f.z).length() > 0.1 else Vector3.FORWARD


# The panel floats in front of the chest, tilted toward the eyes, and follows when it drifts out of view.
func place_panel() -> void:
	var head: Transform3D = rig.camera.transform
	standing = maxf(standing, head.origin.y)
	var f := head_forward()
	panel.position = Vector3(head.origin.x, standing - 0.35, head.origin.z) + f * 0.75
	panel.basis = Basis.looking_at(-(head.origin - panel.position).normalized(), Vector3.UP)


func refresh() -> void:
	for b in BUTTONS:
		var on: bool = b == capture.mode
		var ok: bool = capture.done(b) if b in RoomCapture.MODES else false
		var text: String = b.capitalize()
		if b in RoomCapture.MODES:
			text += " ✓" if ok else ""
		elif b == "save":
			text = "Save" if dirty else "Saved ✓"
		var hover := pointing.values().has(b)
		var base := Color(0.55, 0.42, 0.1) if on else (Color(0.15, 0.4, 0.22) if ok else Color(0.2, 0.25, 0.3))
		if b in ["save", "done"] and not capture.can_save():
			base = Color(0.15, 0.15, 0.17)
		buttons[b].mesh.material_override.albedo_color = base.lightened(0.35) if hover else base
		buttons[b].label.text = text
	title.text = HINT[capture.mode]
	footer.text = news[0] if news[0] != "" else ("Point at a button and pull the trigger. Grip undoes." if capture.can_save()
			else "Point at a button and pull the trigger. Grip undoes. Save needs the floor.")
	footer.modulate = news[1] if news[0] != "" else Color(1, 1, 1, 0.7)
	for hand in wand_labels:
		var side: String = rig.side(hand)
		wand_labels[hand].text = "trigger: " + ("press" if pointing.get(side) != null else ACTION[capture.mode])
	var showing := capture.config() if capture.can_save() else saved
	preview.transform = Room.stage_from_room(showing)
	floor_grid.visible = not showing.is_empty()
	draw()


# A ring and, above it, what happened: the wearer is looking at the touch, not at the panel (and red vs green alone is
# lost on a colour-blind eye, hence the glyph).
func flash(at: Vector3, c: Color, text := "") -> void:
	var f := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.04
	torus.outer_radius = 0.06
	f.mesh = torus
	f.material_override = material(c, 1.0, true)
	f.position = at
	rig.origin.add_child(f)
	flashes.append({"node": f, "age": 0.0})
	if text == "":
		return
	for n in notes:
		n.node.queue_free()
	var l := label(48, c)
	l.pixel_size = 0.001
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.text = ("✗ " if c == RED else ("✓ " if c in [GREEN, CYAN] else "")) + text
	l.position = at + Vector3.UP * 0.15
	rig.origin.add_child(l)
	notes.assign([{"node": l, "age": 0.0}])


func animate(delta: float) -> void:
	for f in flashes:
		f.age += delta
		f.node.scale = Vector3.ONE * (1.0 + f.age * 6.0)
		f.node.material_override.albedo_color.a = 1.0 - f.age / 0.6
		if f.age >= 0.6:
			f.node.queue_free()
	flashes = flashes.filter(func(f: Dictionary) -> bool: return f.age < 0.6)
	for n in notes:
		n.age += delta
		n.node.modulate.a = clampf((NOTE_S - n.age) / 0.5, 0.0, 1.0)
		if n.age >= NOTE_S:
			n.node.queue_free()
	notes = notes.filter(func(n: Dictionary) -> bool: return n.age < NOTE_S)
	var head: Transform3D = rig.camera.transform
	var f := head_forward()
	var rose := head.origin.y > standing + 0.1
	standing = maxf(standing, head.origin.y)
	var to_panel: Vector3 = panel.position - head.origin
	var away := Vector2(to_panel.x, to_panel.z).length()
	if rose or (Vector3(to_panel.x, 0, to_panel.z).normalized().dot(f) < 0.5 or away < 0.35 or away > 1.5):
		place_panel()
	var y: float = capture.floor_y() if capture.can_save() else head.origin.y - 1.6
	var mode := capture.mode
	var closable := mode == "boundary" and capture.corners.size() >= 3 and not capture.closed
	ghost.visible = mode == "floor" or (mode == "boundary" and capture.corners.is_empty())
	close_ring.visible = closable
	hint.visible = ghost.visible or closable or mode == "forward"
	if ghost.visible:
		var spot := head.origin + f * 0.8
		var phase := fmod(clock, 2.0) / 2.0
		var lift := 0.0 if phase > 0.6 else 0.6 * (1.0 - phase / 0.6)
		ghost.transform = Transform3D(Basis.looking_at(f, Vector3.UP) * RING_DOWN, Vector3(spot.x, y + 0.08 + lift, spot.z))
		hint.text = "touch the floor" if mode == "floor" else "touch the floor at a corner"
		hint.position = Vector3(spot.x, y + 0.45, spot.z)
	if closable:
		var first: Vector2 = capture.corners[0].points[0]
		close_ring.position = Vector3(first.x, y + 0.01, first.y)
		close_ring.scale = Vector3.ONE * (1.0 + 0.15 * sin(clock * 6.0))
		hint.text = "touch here to finish"
		hint.position = Vector3(first.x, y + 0.5, first.y)
	if mode == "forward":
		hint.text = "forward"
		hint.position = Vector3(head.origin.x, y + 0.05, head.origin.z) + f * 1.0


# Boundary walls (open while drawing, with the edge the next corner would add), obstacles, pointer rays, touches,
# the forward arrow.
func draw() -> void:
	var y: float = capture.floor_y() if capture.can_save() else rig.camera.transform.origin.y - 1.6
	var drawn: Array = capture.boundary_stage() if capture.closed else \
			capture.corners.reduce(func(a: Array, s: Dictionary) -> Array: return a + s.points, [])
	if capture.mode == "boundary" and not capture.closed and not drawn.is_empty():
		drawn = drawn + [RoomCapture.flat(rig.right.transform.origin)]
	var prisms := [{"outline": drawn, "top": Chaperone.HEIGHT, "open": not capture.closed}]
	prisms += capture.obstacles_stage().map(func(o: Dictionary) -> Dictionary: return {"outline": o.outline, "top": o.top - y})
	for s in capture.strokes.values():
		if capture.mode == "obstacles":
			prisms.append({"outline": s.points, "top": s.top - y, "open": true})
	if capture.corners.is_empty() and capture.desks.is_empty() and capture.strokes.is_empty() and not saved.is_empty():
		prisms = [{"outline": Room.boundary(saved), "top": Chaperone.HEIGHT}] + Room.obstacles(saved)
		walls.transform = Room.stage_from_room(saved)
	else:
		walls.transform = Transform3D(Basis.IDENTITY, Vector3(0, y, 0))
	walls.mesh = Chaperone.walls(prisms)
	var pts := PackedVector3Array()
	for hand: XRController3D in [rig.left, rig.right]:
		var p: Variant = pointing.get(rig.side(hand))
		if p != null:
			var from: Vector3 = hand.transform.origin
			var tip: Vector3 = rig.origin.global_transform.affine_inverse() * button_position(p) if p != "" else from - hand.transform.basis.z * 0.5
			pts.append_array([from, tip])
	for t: Vector3 in capture.touches():
		pts.append_array([t + Vector3(0.06, 0, 0), t - Vector3(0.06, 0, 0), t + Vector3(0, 0, 0.06), t - Vector3(0, 0, 0.06)])
	if capture.mode == "forward" or capture.done("forward"):
		var f := head_forward() if capture.mode == "forward" else capture.forward
		var c := capture.config()
		var mid: Vector3 = (Room.stage_from_room(c).origin if capture.closed else rig.camera.transform.origin) * Vector3(1, 0, 1) + Vector3(0, y + 0.02, 0)
		var side := f.cross(Vector3.UP) * 0.2
		var tip: Vector3 = mid + f * 0.9
		pts.append_array([mid, tip, tip, tip - f * 0.25 + side, tip, tip - f * 0.25 - side])
	var m: ImmediateMesh = lines.mesh
	m.clear_surfaces()
	if pts.is_empty():
		return
	m.surface_begin(Mesh.PRIMITIVE_LINES)
	for v in pts:
		m.surface_add_vertex(v)
	m.surface_end()


func status() -> Dictionary:
	return {"mode": capture.mode, "floor": capture.floor_y() if capture.done("floor") else "-", "corners": capture.corners.size(),
			"boundary": capture.closed, "forward": capture.done("forward"), "obstacles": capture.desks.size(),
			"news": news[0], "saved": Room.summary(saved)}
