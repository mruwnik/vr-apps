extends App

# A camper conversion at 1:1 in the base vehicle the `vehicle` setting picks (assets/vehicles/, vehicles.md): +x
# rearward from where the load length starts, y up from the bare load floor, +z toward the sliding-door side.

# Insulation, ply and covering on the steel floor, until the floor_buildup setting says otherwise.
const FLOOR_BUILDUP := 0.045
# Guessed: the drawings give no lateral seat positions.
const SEAT_Z := 0.45
# The interior is built right-hand drive (wheel at -z, sliding door at +z); a layout's z scale mirrors all of it.
const WHEEL_Z := -SEAT_Z
const SLIDING_DOOR_Z := 1.0
const LAYOUTS := {"left-hand drive": -1.0, "right-hand drive": 1.0}
const SEAT_FABRIC := Color(0.22, 0.22, 0.24)
# Gliding speed on the left pad when the step setting is 0, m/s at full deflection.
const GLIDE := 0.8
const STATIONS := [
	{"name": "kitchen", "x": 0.7, "facing": 1.0},
	{"name": "aisle", "x": 1.4, "facing": 1.0},
	{"name": "bed edge", "x": 2.2, "facing": 1.0},
	{"name": "rear doors", "x": 3.6, "facing": -1.0},
]
const RECHECK := 0.2
const PROBLEMS_SHOWN := 8
const BOARD_TOP := 1.75
const HOME := {"name": "home", "x": 1.0, "facing": 1.0}
@onready var board: Label3D = $Board

var vehicle := ""
var shell: Dictionary
# What the vehicle's shell builds (walls, floor, cab, arches, chassis, body doors), rebuilt when the vehicle changes.
var hull := Node3D.new()
# The lining's cross-section, which everything inside stands against.
var profile: Array[Vector2]
var walls: Walls
var station := "home"
var bed: Bed
var fitout: Fitout
var kitchen: Kitchen
var seats: Seats
var doors: Doors
var body_doors: BodyDoors
var handles: Handles
var grabbers := Grabbers.new()
var mode_label := Label3D.new()
var interior := Node3D.new()
var floor_y := FLOOR_BUILDUP
var floor_box: MeshInstance3D
var backgrounds: Backgrounds
var hands: Hands
var problems_now := []
var recheck := 0.0
var mode_hand: XRController3D


func _ready() -> void:
	super()
	interior.name = "Interior"
	add_child(interior)
	hull.name = "Hull"
	interior.add_child(hull)
	set_vehicle(Vehicles.DEFAULT)
	# The rig's start-up label would stand in the grass outside the sliding door.
	rig.status.visible = false
	var w: Dictionary = shell.wheel_arches
	bed = Bed.new(self, floor_y, profile, w, walls.steel[1].y)
	interior.add_child(bed)
	fitout = Fitout.new(self, bed, floor_y, profile, shell.floor_length)
	interior.add_child(fitout)
	kitchen = Kitchen.new(fitout)
	rig.spawn = at(HOME, floor_y)
	rig.on_home = func() -> void: place(HOME)
	rig.button.connect(on_button)
	rig.step.connect(func(_hand: XRController3D, dir: Vector2) -> void: press_pad(dir))
	hands = Hands.new(rig)
	add_child(hands)
	hands.add_routes(http)
	bed.dogs.watch(rig, hands)
	bed.dogs.add_routes(http)
	handles = Handles.new(fitout, hands)
	interior.add_child(handles)
	doors = Doors.new(self, hands, handles, fitout)
	kitchen.watch(hands, handles.palm)
	interior.add_child(doors)
	var save := func(v: Dictionary) -> void: settings.change(v)
	body_doors.watch(hands, save)
	bed.board.watch(hands, save)
	grabbers.add("edit", handles)
	for g in [doors, kitchen, body_doors, bed.board]:
		grabbers.add("use", g)
	hands.grab.connect(grabbers.on_grab)
	mode_label.pixel_size = 0.0008
	mode_label.font_size = 48
	mode_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	mode_label.visible = false
	add_child(mode_label)
	backgrounds = Backgrounds.new($WorldEnvironment.environment, $Sun, [$Scenery], $Scenery.GROUND_Y, Vector3(1.5, floor_y + 1.6, 0))
	add_child(backgrounds)
	Fitout.migrate_file("user://%s.json" % http.app_name())
	# Tuned live through the HUD: the world keeps running under it.
	pause_with_hud = false
	declare(schema())
	http.panel = "res://van/panel.html"
	place(HOME)
	# The head pose arrives a moment after OpenXR starts; placing before that would use a zero pose.
	if rig.xr_on:
		await get_tree().create_timer(2.0).timeout
		place(HOME)


func schema() -> Array:
	var out: Array = [
		{"key": "vehicle", "type": "choice", "label": "base vehicle", "options": Vehicles.ids(), "names": Vehicles.names(), "default": Vehicles.DEFAULT},
		{"key": "station", "type": "action", "label": "stand at", "options": STATIONS.map(func(s: Dictionary) -> String: return s.name)},
		{"key": "slide", "type": "action", "label": "slide one step", "options": ["forward", "rearward"]},
		{"key": "slide_step", "type": "float", "label": "pad step m (0 = glide while held)", "min": 0.0, "max": 1.0, "step": 0.05, "default": 0.2},
	]
	out.append({"key": "floor_buildup", "group": "floor", "label": "build-up on the steel floor m", "type": "float", "min": 0.0, "max": 0.12, "default": FLOOR_BUILDUP})
	out.append({"key": "insulation", "group": "walls", "label": "insulation and lining on the steel m", "type": "float", "min": 0.0, "max": 0.1, "default": 0.03})
	out.append({"key": "mode", "type": "choice", "label": "grab to (wand grip switches)", "options": Grabbers.MODES, "default": "use"})
	out.append({"key": "layout", "type": "choice", "label": "layout", "options": LAYOUTS.keys(), "default": "left-hand drive"})
	out.append({"key": "doors_open", "group": "doors", "label": "lockers and cupboards open", "type": "bool", "default": false})
	out.append({"key": "handles", "group": "handles", "label": "handles fitted", "type": "bool", "default": true})
	out.append({"key": "cupboard_handle", "group": "handles", "label": "cupboards and lockers", "type": "choice", "options": Pulls.STYLES, "default": "knob"})
	out.append({"key": "board_handle", "group": "handles", "label": "bed board", "type": "choice", "options": Pulls.STYLES, "default": "finger hole"})
	out.append({"key": "dogs_alive", "group": "dogs", "label": "alive", "type": "bool", "default": true})
	out.append(Backgrounds.setting())
	out.append_array(Themes.schema())
	var all: Array = out + BodyDoors.schema() + fitout.schema() + Kitchen.schema() + Seats.schema() + Bed.schema()
	for e: Dictionary in all:
		e.tab = tab_of(e)
	return all


# The HUD's and page's tabs: what you look at, the van itself, what's built into it.
static func tab_of(e: Dictionary) -> String:
	if e.key in ["station", "slide", "slide_step", "mode", "dogs_alive"] or e.key == Backgrounds.setting().key or e.get("group", "") == "look":
		return "view"
	if e.key in ["vehicle", "layout", "insulation", "floor_buildup"] or e.get("group", "") in ["body doors", "cab"]:
		return "vehicle"
	return "furniture"


func apply_settings() -> void:
	set_vehicle(settings.values.vehicle)
	set_floor(settings.values.floor_buildup)
	walls.set_insulation(settings.values.insulation)
	interior.transform = Transform3D(Basis.from_scale(Vector3(1, 1, LAYOUTS[settings.values.layout])), Vector3.ZERO)
	fitout.apply()
	doors.set_open(settings.values.doors_open)
	doors.set_pulls(settings.values.cupboard_handle, settings.values.handles)
	body_doors.apply(settings.values)
	set_mode(settings.values.mode)
	backgrounds.select(settings.values.background)
	Materials.show(Themes.resolve(settings.values))
	bed.dogs.set_alive(settings.values.dogs_alive)
	seats.apply(settings.values, fitout.boxes())


func act(k: String, v: String) -> void:
	if k == "station":
		place(STATIONS[STATIONS.find_custom(func(s: Dictionary) -> bool: return s.name == v)])
	elif k == "slide":
		var step := maxf(settings.values.slide_step, 0.05)
		slide(Vector3(step if v == "rearward" else -step, 0, 0))


func status() -> Dictionary:
	return {"vehicle": shell.name, "station": station, "driver": side_of(WHEEL_Z * interior.transform.basis.z.z), "roof": roof_height(), "interior_width": max_width(), "doors_open": doors.open_count() + kitchen.open_count(), "door_clash": body_doors.clash()}.merged(corridor()).merged(bed.status()).merged(fitout.status()).merged(kitchen.status()).merged(seats.status()).merged(backgrounds.status())


# The aisle between the corridor cabinets, and anything standing in the sliding door's opening.
func corridor() -> Dictionary:
	var b := fitout.boxes()
	var out := {}
	if Fitout.CORRIDOR.all(func(n: String) -> bool: return b.has(n)):
		var z := Fitout.CORRIDOR.map(func(n: String) -> AABB: return b[n])
		z.sort_custom(func(p: AABB, q: AABB) -> bool: return p.get_center().z < q.get_center().z)
		out.aisle_width = snappedf(z[1].position.z - z[0].end.z, 0.01)
	var door: Dictionary = shell.sliding_door
	var blocking := []
	for name in b:
		var o: AABB = b[name]
		var into := minf(o.end.x, door.x_rear) - maxf(o.position.x, door.x_front)
		if o.get_center().z * SLIDING_DOOR_Z > 0 and o.position.y < door.head_height and into > Fitout.SHELL_SLACK:
			blocking.append("%s by %.2f m" % [name, into])
	out.sliding_door = "clear" if blocking.is_empty() else "blocked: " + ", ".join(blocking)
	return out


# Facing forward (-x) in Godot's right-handed frame, +z is on the left (the json calls it the right).
static func side_of(z: float) -> String:
	return "left" if z > 0 else "right"


# --- moving the van around the wearer ---

func set_mode(m: String) -> void:
	grabbers.mode = m
	handles.active = m == "edit"


# In edit mode the word stays by that hand, since only the knobs otherwise tell the modes apart.
func show_mode(hand: XRController3D) -> void:
	mode_label.text = "%s mode" % grabbers.mode
	mode_label.global_position = hand.global_position + Vector3.UP * 0.1
	mode_label.visible = true
	mode_hand = hand
	if grabbers.mode == "edit":
		return
	await get_tree().create_timer(1.0).timeout
	mode_label.visible = grabbers.mode == "edit"


func on_button(hand: XRController3D, action: String) -> void:
	if action != "grab_click":
		return
	settings.change({"mode": "edit" if grabbers.mode == "use" else "use"})
	show_mode(hand)


# Either hand steps (rig.step: pad click or stick flick): Monado names the wands arbitrarily, so "left" is not the
# hand the wearer thinks of. Stations are on the page and the HUD.
func press_pad(pad: Vector2) -> void:
	slide(pad_step(pad, head(), settings.values.slide_step))


# On the centreline at the station, on the finished floor, facing along the van.
static func at(s: Dictionary, p_floor: float) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, -PI / 2 if s.facing > 0 else PI / 2), Vector3(s.x, p_floor, 0))


# The wearer stands on the floor top, so a thicker build-up lifts the play space with everything else.
func set_floor(y: float) -> void:
	rig.origin.global_position.y += y - floor_y
	floor_y = y
	rig.spawn = at(HOME, floor_y)
	bed.floor_y = y
	fitout.floor_y = y
	(floor_box.mesh as BoxMesh).size.y = maxf(y, 0.001)
	floor_box.position.y = y - floor_box.mesh.size.y / 2


func place(s: Dictionary) -> void:
	rig.recenter(at(s, floor_y))
	station = s.name
	board.text = board_text()


# One step the way the pad press points, relative to the head and level: up is where the head faces, right its right.
# Step 0 is gliding (see _process), so no jump.
static func pad_step(pad: Vector2, head: Basis, step: float) -> Vector3:
	var forward := -head.z
	forward.y = 0
	forward = forward.normalized()
	var right := forward.cross(Vector3.UP)
	var along := (forward * signf(pad.y)) if absf(pad.y) >= absf(pad.x) else (right * signf(pad.x))
	return along * step


func _process(delta: float) -> void:
	recheck -= delta
	if recheck <= 0 and fitout:
		recheck = RECHECK
		check_problems()
	if mode_label.visible and mode_hand and grabbers.mode == "edit":
		mode_label.global_position = mode_hand.global_position + Vector3.UP * 0.1
	if settings.values.get("slide_step", 1.0) > 0:
		return
	for hand in [rig.left, rig.right]:
		var pad: Vector2 = rig.move(hand)
		if pad != Vector2.ZERO:
			slide(pad_step(pad, head(), GLIDE * pad.length() * delta))


# The rig sits at the van's origin, so the play space's transform is already in van coordinates.
func head() -> Basis:
	return rig.origin.basis * rig.camera.basis


# Moves the wearer by `d` in the van.
func slide(d: Vector3) -> void:
	rig.origin.position += d
	station = "x %.2f" % (rig.origin.transform * rig.camera.position).x
	board.text = board_text()


func board_text() -> String:
	return "%s\n%s\nroof %.2f m  interior width %.2f m\nfloor %.2f m (+%.0f mm finished)\n%d values estimated, see the file\n\n%s" % [
			station, shell.name, roof_height(), max_width(), shell.floor_length, floor_y * 1000, shell.guessed.size(), problem_text(problems_now)]


# Everything that doesn't fit: furniture against furniture and the shell, the sliding door, the kitchen, the
# passenger seat, the body doors.
func problems() -> Array:
	var out := fitout.clashes()
	var door: String = corridor().sliding_door
	if door != "clear":
		out.append("sliding door " + door)
	var k: String = kitchen.status().get("kitchen_clashes", "none")
	if k != "none":
		out.append_array(k.split("; "))
	out.append_array(seats.problems_now)
	var bd := body_doors.clash()
	if bd:
		out.append(bd)
	return out


static func problem_text(lines: Array, most := PROBLEMS_SHOWN) -> String:
	if lines.is_empty():
		return "no clashes"
	var size := func(l: String) -> float:
		var m := RegEx.create_from_string("(\\d+\\.\\d+) m").search(l)
		return float(m.get_string(1)) if m else 0.0
	var sorted := lines.duplicate()
	sorted.sort_custom(func(a: String, b: String) -> bool: return size.call(a) > size.call(b))
	var shown := sorted.slice(0, most)
	if sorted.size() > most:
		shown.append("+%d more" % (sorted.size() - most))
	return "%d clash%s:\n%s" % [lines.size(), "" if lines.size() == 1 else "es", "\n".join(shown)]


# Clashes are rechecked a few times a second, so the board and the red marks follow a knob as it is dragged.
func check_problems() -> void:
	var p := problems()
	if p == problems_now:
		return
	problems_now = p
	fitout.mark(Fitout.clashing(p, fitout.boxes().keys()))
	place_board()
	board.text = board_text()


# Top-aligned just under the cab shelf (or where it would be), facing the living space.
func place_board() -> void:
	var b := fitout.boxes()
	var top: float = b["cab shelf"].position.y if b.has("cab shelf") else BOARD_TOP
	board.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	# Furniture in front of it would hide the clash list it carries.
	board.no_depth_test = true
	board.position.y = minf(top, BOARD_TOP) - 0.03


# --- shell ---

# Builds the chosen vehicle's shell and hands its interior to the bed and fitout, whose layout stays as set: what no
# longer fits shows up in their clash reports.
func set_vehicle(id: String) -> void:
	if id == vehicle:
		return
	vehicle = id
	shell = Vehicles.read(id)
	var gone := hull.get_children()
	for c in gone:
		hull.remove_child(c)
	walls = Walls.new(shell, cross_section(shell), SLIDING_DOOR_Z)
	profile = walls.lined
	hull.add_child(walls)
	build_floor()
	build_cab()
	build_arches()
	hull.add_child(Chassis.new(shell, walls.skin[0].y))
	var old := body_doors
	body_doors = BodyDoors.new(walls)
	hull.add_child(body_doors)
	if hands:
		body_doors.watch(hands, func(v: Dictionary) -> void: settings.change(v))
		grabbers.swap(old, body_doors)
	for c in gone:
		c.free()
	if bed:
		bed.profile = profile
		bed.arches = shell.wheel_arches
		bed.wall = walls.steel[1].y
		fitout.profile = profile
		fitout.floor_length = shell.floor_length
	if board:
		board.text = board_text()


func roof_height() -> float:
	return profile[-1].x


func max_width() -> float:
	return 2.0 * profile.reduce(func(m: float, p: Vector2) -> float: return maxf(m, p.y), 0.0)


# (y, half_width) pairs, with the door heads inserted so no wall strip straddles an opening's top.
static func cross_section(s: Dictionary) -> Array[Vector2]:
	var pts: Array[Vector2] = []
	for c in s.cross_section:
		pts.append(Vector2(c.y, c.half_width))
	for cut in [s.sliding_door.head_height, s.rear_doors.opening_height, s.cab.windscreen.top[1]]:
		var i := pts.find_custom(func(p: Vector2) -> bool: return p.x > cut)
		var a := pts[i - 1]
		var b := pts[i]
		pts.insert(i, Vector2(cut, lerpf(a.y, b.y, (cut - a.x) / (b.x - a.x))))
	return pts


# Symmetric, so it needs no mirroring; under the lining, out to the steel.
func build_floor() -> void:
	var front: float = shell.cab.windscreen.base[0]
	var length: float = shell.floor_length
	floor_box = box(Vector3(length - front, floor_y, 2 * walls.steel[0].y), Vector3((length + front) / 2, floor_y / 2, 0), Materials.flooring())
	hull.add_child(floor_box)


func build_cab() -> void:
	var cab: Dictionary = shell.cab
	var base := Vector2(cab.windscreen.base[0], cab.windscreen.base[1])
	var hw := walls.cab_half_width()
	var dash: Dictionary = cab.dashboard
	var dark := Materials.cab_plastic()
	hull.add_child(box(Vector3(dash.rear_face_x - base.x, dash.top_y, 2 * hw), Vector3((dash.rear_face_x + base.x) / 2, dash.top_y / 2, 0), dark))
	seats = Seats.new(cab.driver_seat, SEAT_Z, hw, Materials.fabric(SEAT_FABRIC))
	hull.add_child(seats)
	var wheel := TorusMesh.new()
	wheel.inner_radius = 0.17
	wheel.outer_radius = 0.2
	var hub: Dictionary = cab.steering_wheel_hub
	var node := mesh_node(wheel, dark)
	node.transform = Transform3D(Basis(Vector3.BACK, deg_to_rad(-40)), Vector3(hub.x, hub.y, WHEEL_Z))
	hull.add_child(node)
	hull.add_child(box(Vector3(0.14, 0.09, 0.38), Vector3(dash.rear_face_x - 0.1, dash.top_y + 0.045, WHEEL_Z), dark))


# Each arch: a box up to the shoulder, a quarter-round along x on its inner top edge, and a cap to the wall.
func build_arches() -> void:
	var w: Dictionary = shell.wheel_arches
	var r := 0.1
	var length: float = w.x_rear - w.x_front
	var cx: float = (w.x_front + w.x_rear) / 2
	var wall: float = walls.steel[1].y
	var colour := Materials.wall()
	for side in [1.0, -1.0]:
		var inner: float = wall - w.intrusion
		hull.add_child(box(Vector3(length, w.height - r, w.intrusion), Vector3(cx, (w.height - r) / 2, side * (wall - w.intrusion / 2)), colour))
		hull.add_child(box(Vector3(length, r, w.intrusion - r), Vector3(cx, w.height - r / 2, side * (wall - (w.intrusion - r) / 2)), colour))
		var cyl := CylinderMesh.new()
		cyl.top_radius = r
		cyl.bottom_radius = r
		cyl.height = length
		var node := mesh_node(cyl, colour)
		node.transform = Transform3D(Basis(Vector3.FORWARD, PI / 2), Vector3(cx, w.height - r, side * (inner + r)))
		hull.add_child(node)


func box(size: Vector3, at: Vector3, mat: Material) -> MeshInstance3D:
	var b := BoxMesh.new()
	b.size = size
	var node := mesh_node(b, mat)
	node.position = at
	return node


func mesh_node(mesh: Mesh, mat: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = mat
	return node

