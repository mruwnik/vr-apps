class_name Bed
extends Node3D

# The bed is a storage box against the rear doors, slept on along the van: a dog den at its front, storage behind
# a partition, a slat deck on top, a loose board on the slats that pulls forward to lengthen the sleeping surface
# (Board), the mattress on the board, and water and battery boxes on the wheel arches. Replaces the CAD's bed_platform, pullout, side bays, fresh_tank and battery_box.

const SURFACE := 2.0
# Below this nobody sleeps stretched out; the wearer's floor.
const MIN_SLEEP := 1.9
const SLAT_T := 0.02
const BOARD := 0.018
const MATTRESS := 0.12
const SLAT := 0.08
const POST := 0.04
# On the arches; water_side says which side the water takes, the battery takes the other.
const ARCH_BOXES := ["battery", "water"]
# The CAD kitchen's side.
const KITCHEN_Z := -1.0
const WATER_SIDES := ["kitchen side", "opposite"]
const SIZING := ["catalogue", "manual"]
const BEDDING := ["bare", "mattress", "made"]
const SHELF_WIDTH := Vector2(0.05, 0.35)
# Shelf underside above the bed top.
const SHELF_Y := Vector2(0.1, 1.0)
# Shelves by side, named as the default left-hand drive shows them.
const SHELVES := {"shelf left": -1.0, "shelf right": 1.0}
const LIP := 0.04
# Above this the roof curves in too fast to hang a shelf.
const SHELF_TOP := 1.8

var van: Node3D
var floor_y: float
var profile: Array[Vector2]
var wall: float
var arches: Dictionary
var boards := Node3D.new()
var dogs := Dogs.new()
var board := Board.new(self)
var lay := {}
var den := AABB()
# Every switched-on piece the bed draws, name -> bounds, for the overlap report.
var boxes := {}


func _init(p_van: Node3D, p_floor: float, p_profile: Array[Vector2], p_arches: Dictionary, p_arch_wall: float) -> void:
	van = p_van
	floor_y = p_floor
	profile = p_profile
	wall = p_arch_wall
	arches = p_arches
	add_child(boards)
	add_child(dogs)
	add_child(board)


static func schema() -> Array:
	var out: Array = [
		{"key": "bed_height", "group": "bed", "label": "top above floor m", "type": "float", "min": 0.3, "max": 1.0, "default": 0.725},
		{"key": "sleep_length", "group": "bed", "label": "sleeping length with the board out m", "type": "float", "min": 1.5, "max": 2.4, "default": SURFACE},
		{"key": "bed_drawer", "group": "bed", "label": "board pulled out (1 = sleeping length)", "type": "float", "min": 0.0, "max": 1.0, "step": 0.05, "default": 0.0},
		{"key": "board_length", "group": "bed", "label": "pull-out board m", "type": "float", "min": 0.3, "max": 2.0, "default": 0.65},
		{"key": "board_thickness", "group": "bed", "label": "board thickness m", "type": "float", "min": 0.009, "max": 0.025, "step": 0.001, "default": 0.018},
		{"key": "corridor_follow", "group": "bed", "label": "corridor cabinet tops at the board's underside", "type": "bool", "default": true},
		{"key": "bed_dogs", "group": "bed", "label": "dog den m (partition from front)", "type": "float", "min": 0.0, "max": 2.0, "default": 0.8},
		{"key": "bed_top", "group": "bed", "label": "slat deck", "type": "bool", "default": true},
		{"key": "bed_mattress", "group": "bed", "label": "bedding", "type": "choice", "options": BEDDING, "default": "mattress"},
	]
	out += [
		{"key": "water_side", "group": "water box", "label": "water on", "type": "choice", "options": WATER_SIDES, "default": WATER_SIDES[1]},
		{"key": "water_wall", "group": "water box", "label": "tank wall m", "type": "float", "min": 0.0, "max": 0.02, "step": 0.001, "default": 0.005},
		{"key": "battery_kwh", "group": "battery box", "label": "storage kWh (12 V LiFePO4)", "type": "float", "min": 0.5, "max": 10.0, "step": 0.1, "default": 2.5},
		{"key": "battery_sizing", "group": "battery box", "label": "box size", "type": "choice", "options": SIZING, "default": SIZING[0]},
		{"key": "store_walls", "group": "bed", "label": "wall between the arch boxes and the dogs", "type": "bool", "default": true},
		{"key": "store_wall_t", "group": "bed", "label": "that wall's thickness m", "type": "float", "min": 0.003, "max": 0.025, "step": 0.001, "default": 0.012},
	]
	var cad := {"battery": [0.89, 0.27, 0.31, 2.01], "water": [0.94, 0.37, 0.26, 2.01]}
	for name in ARCH_BOXES:
		var group := "%s box" % name
		out.append({"key": name + "_on", "group": group, "label": "fitted", "type": "bool", "default": true})
		var manual := " (manual size)" if name == "battery" else ""
		out.append({"key": name + "_length", "group": group, "label": "along m" + manual, "type": "float", "min": 0.1, "max": 2.0, "default": cad[name][0]})
		out.append({"key": name + "_depth", "group": group, "label": "out from wall m" + manual, "type": "float", "min": 0.05, "max": 0.7, "default": cad[name][1]})
		out.append({"key": name + "_height", "group": group, "label": "tall m" + manual, "type": "float", "min": 0.05, "max": 1.0, "default": cad[name][2]})
		out.append({"key": name + "_x", "group": group, "label": "front end x m", "type": "float", "min": 0.0, "max": Vehicles.LONGEST, "default": cad[name][3]})
		out.append({"key": name + "_above_floor", "group": group, "label": "above floor m", "type": "float", "min": 0.0, "max": 1.5, "default": 0.278})
	for name in SHELVES:
		var k: String = name.replace(" ", "_")
		out.append({"key": k + "_on", "group": name, "label": "fitted", "type": "bool", "default": true})
		out.append({"key": k + "_length", "group": name, "label": "along m", "type": "float", "min": 0.1, "max": Vehicles.LONGEST, "default": 1.35})
		out.append({"key": k + "_depth", "group": name, "label": "out from wall m", "type": "float", "min": SHELF_WIDTH.x, "max": SHELF_WIDTH.y, "default": 0.15})
		out.append({"key": k + "_x", "group": name, "label": "rear end x m", "type": "float", "min": 0.0, "max": Vehicles.LONGEST, "default": 3.317})
		out.append({"key": k + "_above_bed", "group": name, "label": "above bed top m", "type": "float", "min": SHELF_Y.x, "max": SHELF_Y.y, "default": 0.57})
	return out


# All in the van frame. bed_length runs forward from the rear sill, bed_depth is centred across the van.
static func layout(s: Dictionary, p_rear: float, p_floor: float) -> Dictionary:
	var length: float = s.bed_length
	var x0 := p_rear - length
	var reach := maxf(0.0, s.sleep_length - length)
	var out: float = reach * s.bed_drawer
	var top: float = p_floor + s.bed_height
	return {"x0": x0, "x1": p_rear, "half": s.bed_depth / 2, "floor": p_floor, "top": top,
			"den_top": top - SLAT_T, "board_y": top, "mattress_y": top + s.board_thickness, "board_t": s.board_thickness,
			"reach": reach, "board_front": x0 - out, "surface": length + out,
			"partition": x0 + clampf(s.bed_dogs, BOARD, length - BOARD)}


# Floor space in front of the partition and under the slats, narrowed by anything standing in it.
static func find_den(l: Dictionary, half: float, obstacles: Array) -> AABB:
	var ceiling: float = l.den_top
	var front: float = l.x0
	var back: float = l.partition - BOARD / 2
	var lo := -half
	var hi := half
	for o: AABB in obstacles:
		if o.position.x >= back or o.end.x <= front or o.position.y >= ceiling:
			continue
		if o.get_center().z > 0:
			hi = minf(hi, o.position.z)
		else:
			lo = maxf(lo, o.end.z)
	return AABB(Vector3(front, l.floor, lo), Vector3(back - front, ceiling - l.floor, hi - lo))


# Interior half width of the shell at height y, from the (y, half_width) cross-section.
static func half_width(p_profile: Array[Vector2], y: float) -> float:
	for i in range(1, p_profile.size()):
		var a := p_profile[i - 1]
		var b := p_profile[i]
		if b.x < y:
			continue
		return b.y if is_equal_approx(a.x, b.x) else lerpf(a.y, b.y, (y - a.x) / (b.x - a.x))
	return 0.0


# Height of the roof or upper wall at half width z (from the widest point up), or -INF if z is wider than the shell.
static func roof_at(p_profile: Array[Vector2], z: float) -> float:
	var widest := 0
	for i in p_profile.size():
		if p_profile[i].y > p_profile[widest].y:
			widest = i
	if z > p_profile[widest].y:
		return -INF
	for i in range(widest + 1, p_profile.size()):
		var a := p_profile[i - 1]
		var b := p_profile[i]
		if b.y <= z:
			return lerpf(a.x, b.x, (a.y - z) / (a.y - b.y)) if a.y > b.y else a.x
	return p_profile[-1].x


# A shelf board and its front lip against the wall on `side`, along x0..x1. The wall is narrowest at one end of the
# shelf's height range (it is widest at the waist), so the board sits back against that.
static func shelf(p_profile: Array[Vector2], x0: float, x1: float, bottom: float, width: float, side: float) -> Array:
	var y := minf(bottom, SHELF_TOP - BOARD - LIP)
	var hw := minf(half_width(p_profile, y), half_width(p_profile, y + BOARD + LIP))
	var inner := hw - width
	return [AABB(Vector3(x0, y, inner if side > 0 else -hw), Vector3(x1 - x0, BOARD, width)),
			AABB(Vector3(x0, y + BOARD, inner if side > 0 else -inner - BOARD), Vector3(x1 - x0, LIP, BOARD))]


static func side_of(s: Dictionary, name: String) -> float:
	var water := KITCHEN_Z if s.water_side == WATER_SIDES[0] else -KITCHEN_Z
	return water if name == "water" else -water


static func litres(size: Vector3, wall: float) -> float:
	var inside := (size - Vector3.ONE * 2 * wall).max(Vector3.ZERO)
	return inside.x * inside.y * inside.z * 1000


# Settings with the battery box sized to its catalogue units, unless sized by hand.
static func sized(s: Dictionary) -> Dictionary:
	if s.battery_sizing != SIZING[0]:
		return s
	var b := Batteries.box(Batteries.pick(s.battery_kwh))
	return s.merged({"battery_length": b.x, "battery_height": b.y, "battery_depth": b.z}, true)


static func arch_box(s: Dictionary, name: String, side: float, p_profile: Array[Vector2], p_floor: float) -> AABB:
	var depth: float = s[name + "_depth"]
	var y: float = p_floor + s[name + "_above_floor"]
	var hw := minf(half_width(p_profile, y), half_width(p_profile, y + s[name + "_height"]))
	return AABB(Vector3(s[name + "_x"], y, hw - depth if side > 0 else -hw), Vector3(s[name + "_length"], s[name + "_height"], depth))


# The switched-on pieces the bed draws besides its box, as name -> boxes.
static func parts(s: Dictionary, p_profile: Array[Vector2], p_floor: float) -> Dictionary:
	var out := {}
	var sz := sized(s)
	for name in ARCH_BOXES:
		if s[name + "_on"]:
			out[name + " box"] = [arch_box(sz, name, side_of(s, name), p_profile, p_floor)]
	for name in SHELVES:
		var k: String = name.replace(" ", "_")
		if s[k + "_on"]:
			var x1: float = s[k + "_x"]
			out[name] = shelf(p_profile, x1 - s[k + "_length"], x1, p_floor + s.bed_height + s[k + "_above_bed"], s[k + "_depth"], SHELVES[name])
	return out


func arch_obstacles() -> Array:
	return arch_boxes(arches, wall)


# Both wheel arches as boxes, from the bare floor, standing in from the wall at `p_wall`.
static func arch_boxes(w: Dictionary, p_wall: float) -> Array:
	var out := []
	for side in [1.0, -1.0]:
		out.append(AABB(Vector3(w.x_front, 0, p_wall - w.intrusion if side > 0 else -p_wall), Vector3(w.x_rear - w.x_front, w.height, w.intrusion)))
	return out


# A panel on the den side of an arch box, the den's full length and height, so dogs can't get at or around it.
static func store_wall(store: AABB, l: Dictionary, t: float) -> AABB:
	var z := store.position.z - t if store.get_center().z > 0 else store.end.z
	return AABB(Vector3(l.x0 + POST, l.floor, z), Vector3(l.partition - BOARD / 2 - l.x0 - POST, l.den_top - l.floor, t))


func rebuild(length: float, depth: float) -> void:
	var s: Dictionary = van.settings.values.merged({"bed_length": length, "bed_depth": depth}, true)
	var rear: float = s.bed_x
	lay = layout(s, rear, floor_y)
	for c in boards.get_children():
		c.queue_free()
	var extra := parts(s, profile, floor_y)
	boxes = {}
	for name in extra:
		boxes[name] = extra[name].reduce(func(a: AABB, b: AABB) -> AABB: return a.merge(b))
		for b: AABB in extra[name]:
			if name.begins_with("shelf"):
				panel(b)
			else:
				slab(b, Materials.cab_plastic() if name == "battery box" else Materials.cached("water tank", water))
	if boxes.has("water box"):
		var b: AABB = boxes["water box"]
		var label := Label3D.new()
		label.text = "%.0f L" % litres(b.size, s.water_wall)
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.pixel_size = 0.0015
		label.position = Vector3(b.get_center().x, b.get_center().y, b.position.z - 0.01 if b.get_center().z > 0 else b.end.z + 0.01)
		boards.add_child(label)
	var top: float = lay.top
	board.build(lay, s)
	var mattress_top: float = lay.mattress_y + MATTRESS if s.bed_top and s.bed_mattress != "bare" else top
	lay.headroom = profile[-1].x - mattress_top
	lay.mattress_top = mattress_top
	lay.shelf_clear = SHELVES.keys().filter(func(n: String) -> bool: return boxes.has(n)).map(func(n: String) -> float: return boxes[n].position.y - mattress_top)
	dogs.visible = s.bed_on
	den = AABB()
	if not s.bed_on:
		return
	var x0: float = lay.x0
	var half: float = lay.half
	boxes["bed"] = AABB(Vector3(x0, floor_y, -half), Vector3(rear - x0, top - floor_y, 2 * half))
	var stores: Array = ARCH_BOXES.filter(func(n: String) -> bool: return boxes.has(n + " box")).map(func(n: String) -> AABB: return boxes[n + " box"])
	if s.store_walls:
		stores = stores.map(func(b: AABB) -> AABB: return store_wall(b, lay, s.store_wall_t))
		for w: AABB in stores:
			panel(w)
	den = find_den(lay, half, stores + arch_obstacles())
	dogs.place(den)
	panel(AABB(Vector3(lay.partition - BOARD / 2, floor_y, -half), Vector3(BOARD, lay.den_top - floor_y, 2 * half)))
	for z in [-half, half - POST]:
		panel(AABB(Vector3(x0, floor_y, z), Vector3(POST, top - SLAT_T - floor_y, POST)))
	var out: float = lay.reach * s.bed_drawer
	if s.bed_top and out > 0:
		var w := Board.half_width(profile, lay.board_y)
		boxes["board"] = AABB(Vector3(x0 - out, lay.board_y, -w), Vector3(out, lay.board_t, 2 * w))
	if not s.bed_top:
		return
	var x := x0
	while x < rear - 0.01:
		panel(AABB(Vector3(x, top - SLAT_T, -half), Vector3(minf(SLAT, rear - x), SLAT_T, 2 * half)))
		x += SLAT * 1.4


func status() -> Dictionary:
	var out := {"bed_headroom": snappedf(lay.get("headroom", 0.0), 0.01)}
	if not lay.get("shelf_clear", []).is_empty():
		out.shelf_clear = snappedf(lay.shelf_clear.min(), 0.01)
	var fitout: Fitout = van.fitout
	var lockers := Fitout.OVER_BED.filter(fitout.on).map(func(n: String) -> float: return (fitout.transform_of(n) * fitout.pieces[n].bounds).position.y - lay.get("mattress_top", 0.0))
	if not lockers.is_empty():
		out.locker_clear = snappedf(lockers.min(), 0.01)
	var s: Dictionary = van.settings.values
	if boxes.has("water box"):
		out.water = "%.0f L" % litres(boxes["water box"].size, s.water_wall)
	if boxes.has("battery box"):
		out.battery = battery_status(s, boxes["battery box"], lay.get("top", 0.0) - SLAT_T)
	if not boxes.has("bed"):
		return out
	var f := Dogs.fit(den.size)
	var problems := []
	if f.short.y > 0:
		problems.append("headroom %.1f cm (< %.0f cm)" % [f.headroom * 100, Dogs.CLEAR * 100])
	if f.short.x > 0:
		problems.append("den %.2f m long (< %.2f)" % [den.size.x, Dogs.need().x])
	if f.short.z > 0:
		problems.append("den %.2f m wide (< %.2f)" % [den.size.z, Dogs.need().z])
	out.dogs = "fit, headroom %.1f cm" % (f.headroom * 100) if problems.is_empty() else ", ".join(problems)
	out.bed_surface = snappedf(lay.surface, 0.001)
	var trouble := board.problems()
	if not trouble.is_empty():
		out.board = "; ".join(trouble)
	if board.visible and not board.shape.is_empty():
		var st := Board.steps(lay.x1 - lay.x0, board.shape.length, board.out, board.shape.t) * 1000
		out.step = "none" if st == Vector2.ZERO else "%.0f mm in the mattress, %.0f mm mattress to cushion" % [st.x, st.y]
	out.den = "%.2f x %.2f x %.2f m" % [den.size.x, den.size.z, den.size.y]
	return out


func battery_status(s: Dictionary, b: AABB, slats: float) -> String:
	var fit := []
	var over := maxf(arches.x_front - b.position.x, 0.0) + maxf(b.end.x - arches.x_rear, 0.0)
	if over > 0.005:
		fit.append("%.2f m off the arch" % over)
	if b.end.y > slats + 0.005:
		fit.append("%.2f m into the slats" % (b.end.y - slats))
	var where := "fits on the arch" if fit.is_empty() else ", ".join(fit)
	if s.battery_sizing != SIZING[0]:
		return "sized by hand, " + where
	var units := Batteries.pick(s.battery_kwh)
	var names: Array = units.map(func(u: Dictionary) -> String: return u.name)
	var guess := "~" if units.any(func(u: Dictionary) -> bool: return u.get("guess", false)) else ""
	return "%s: %.2f kWh, %s%.0f kg, %s (LiTime catalogue, approximate)" % [" + ".join(names), Batteries.kwh(units), guess, Batteries.kg(units), where]


static func water() -> Material:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.6, 0.75, 0.88)
	m.roughness = 0.3
	return m


func slab(b: AABB, mat: Material) -> void:
	boards.add_child(van.box(b.size, b.get_center(), mat))


func panel(b: AABB) -> void:
	var n: MeshInstance3D = van.box(b.size, b.get_center(), null)
	Materials.ply(n)
	boards.add_child(n)
