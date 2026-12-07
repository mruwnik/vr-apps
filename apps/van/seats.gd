class_name Seats
extends Node3D

# The cab seats, both drawn from the drawings' driver seat. The passenger's (+z in the build frame, which the layout
# mirror carries to the right in left-hand drive) can stand on a swivel base: lifted by the base and turned about its
# middle, cushion front inboard first, toward the living area. Clashes with the B-pillar, a manual handbrake, the cab
# door, the driver's seat and the furniture are reported for the turned seat and for the sweep to it, never prevented.

const KINDS := ["standard", "swivel"]
const WIDTH := 0.5
const BACKREST := 0.12
# Scopema-type bases for the 2019+ Sprinter add about 23 mm (sprinter-l2h2.json cab.driver_seat.swivel).
const LIFT := 0.023
const SWEEP_STEP := 5.0
# Forward travel on the rails from the drawings' rearmost position; no published figure found, 0.2 m is a typical
# car seat rail.
const SLIDE_MAX := 0.2
const SLIDE_STEP := 0.01
# Guessed, not measured: the B-pillar trim standing in from the cab door, and a manual handbrake lever inboard of the
# driver's seat cushion (2019+ vans with the manual brake; the electric one has none).
const PILLAR := Vector2(0.12, 0.12)
# Webasto Air Top 2000 STC, 310-311 x 120 x 118-121 mm (Webasto datasheets); long side across the van by default.
const WEBASTO := Vector3(0.12, 0.118, 0.31)
const HANDBRAKE := AABB(Vector3(-0.62, 0.15, 0.04), Vector3(0.3, 0.3, 0.06))

var seat: Dictionary
var z: float
var half: float
var mat: Material
var nodes := {}
var problems_now := []
var hint := ""
var heater := ""


func _init(p_seat: Dictionary, p_z: float, p_half: float, p_mat: Material) -> void:
	seat = p_seat
	z = p_z
	half = p_half
	mat = p_mat
	for side in ["driver", "passenger"]:
		var n := Node3D.new()
		n.name = side
		add_child(n)
		nodes[side] = n
		for part in local_parts(seat):
			var m := MeshInstance3D.new()
			var b := BoxMesh.new()
			b.size = part.size
			m.mesh = b
			m.material_override = mat
			m.transform = part.at
			n.add_child(m)
	var base := MeshInstance3D.new()
	base.name = "base"
	base.mesh = BoxMesh.new()
	base.material_override = Materials.cab_plastic()
	nodes.passenger.add_child(base)
	var lever := MeshInstance3D.new()
	var lb := BoxMesh.new()
	lb.size = HANDBRAKE.size
	lever.mesh = lb
	lever.material_override = Materials.cab_plastic()
	lever.position = handbrake().get_center()
	nodes.handbrake = lever
	add_child(lever)
	var heat := MeshInstance3D.new()
	heat.mesh = BoxMesh.new()
	heat.material_override = Materials.metal()
	nodes.webasto = heat
	add_child(heat)
	nodes.driver.position = Vector3(pivot_x(seat), 0, -z)


static func schema() -> Array:
	var g := "cab"
	return [
		{"key": "passenger_seat", "group": g, "label": "passenger seat", "type": "choice", "options": KINDS, "default": "standard"},
		{"key": "passenger_turn", "group": g, "label": "swivel turn toward the living area deg", "type": "float", "min": 0.0, "max": 180.0, "step": 5.0, "default": 0.0},
		{"key": "passenger_slide", "group": g, "label": "passenger seat slid forward from rearmost m", "type": "float", "min": 0.0, "max": SLIDE_MAX, "step": SLIDE_STEP, "default": 0.0},
		{"key": "swivel_lift", "group": g, "label": "swivel base adds m", "type": "float", "min": 0.0, "max": 0.1, "step": 0.001, "default": LIFT},
		{"key": "webasto", "group": g, "label": "Webasto heater on the floor behind the passenger seat", "type": "bool", "default": true},
		{"key": "webasto_back", "group": g, "label": "Webasto front behind the seat's rearmost back m", "type": "float", "min": -0.3, "max": 0.5, "step": 0.01, "default": 0.0},
		{"key": "webasto_side", "group": g, "label": "Webasto centre outboard of the seat's middle m", "type": "float", "min": -0.5, "max": 0.5, "step": 0.01, "default": 0.0},
		{"key": "webasto_along", "group": g, "label": "Webasto along the van m", "type": "float", "min": 0.05, "max": 0.5, "step": 0.005, "default": WEBASTO.x},
		{"key": "webasto_across", "group": g, "label": "Webasto across the van m", "type": "float", "min": 0.05, "max": 0.5, "step": 0.005, "default": WEBASTO.z},
		{"key": "webasto_height", "group": g, "label": "Webasto height m", "type": "float", "min": 0.05, "max": 0.4, "step": 0.005, "default": WEBASTO.y},
		{"key": "handbrake", "group": g, "label": "manual handbrake lever by the driver's seat", "type": "bool", "default": false},
	]


# The swivel middle, under the cushion's centre.
static func pivot_x(s: Dictionary) -> float:
	return (s.cushion_front_x + s.backrest_bottom_x) / 2


static func lift_of(kind: String, lift: float) -> float:
	return lift if kind == "swivel" else 0.0


static func turn_of(kind: String, turn: float) -> float:
	return turn if kind == "swivel" else 0.0


# Cushion and backrest as box size and transform, about the pivot on the floor.
static func local_parts(s: Dictionary) -> Array:
	var px := pivot_x(s)
	var front: float = s.cushion_front_x
	var back: float = s.backrest_bottom_x
	var cushion: float = s.cushion_top_y
	var foot := Vector2(back, cushion)
	var head := Vector2(s.backrest_top[0], s.backrest_top[1])
	var lean := (head - foot).angle_to(Vector2.UP)
	return [
		{"name": "cushion", "size": Vector3(back - front, cushion, WIDTH), "at": Transform3D(Basis(), Vector3((front + back) / 2 - px, cushion / 2, 0))},
		{"name": "backrest", "size": Vector3(BACKREST, foot.distance_to(head), WIDTH), "at": Transform3D(Basis(Vector3.BACK, lean), Vector3((foot.x + head.x) / 2 - px, (foot.y + head.y) / 2, 0))},
	]


# The seat at +z `p_z` lifted and turned by `turn` degrees inboard; turning a +z seat inboard is a negative turn about y.
static func pose(s: Dictionary, p_z: float, lift: float, turn: float, slide: float = 0.0) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, -signf(p_z) * deg_to_rad(turn)), Vector3(pivot_x(s) - slide, lift, p_z))


static func boxes(s: Dictionary, p_z: float, lift: float, turn: float, slide: float = 0.0) -> Dictionary:
	var t := pose(s, p_z, lift, turn, slide)
	var out := {}
	for part in local_parts(s):
		out[part.name] = t * part.at * AABB(-part.size / 2, part.size)
	return out


# Clashes of the passenger seat at `turn`, and what it hits only on the way there from facing forward.
static func problems(s: Dictionary, p_z: float, lift: float, turn: float, obstacles: Dictionary, p_half: float, slide: float = 0.0) -> Array:
	var hits := func(a: float) -> Dictionary:
		var out := {}
		var b := boxes(s, p_z, lift, a, slide)
		for name in obstacles:
			var depth: float = b.values().map(func(part: AABB) -> float:
				var c: AABB = part.intersection(obstacles[name])
				return minf(c.size.x, minf(c.size.y, c.size.z))).max()
			if depth > Fitout.TOUCH:
				out[name] = depth
		var reach: float = b.values().map(func(part: AABB) -> float: return maxf(absf(part.position.z), absf(part.end.z))).max() - p_half
		if reach > Fitout.TOUCH:
			out["cab door"] = reach
		return out
	var at: Dictionary = hits.call(turn)
	var out := []
	for name in at:
		out.append("passenger seat %.2f m through the cab door" % at[name] if name == "cab door" else "passenger seat / %s %.2f m" % [name, at[name]])
	var seen := at.keys()
	var a := 0.0
	while a < turn:
		for name in hits.call(a):
			if not name in seen:
				seen.append(name)
				out.append("passenger seat hits %s turning, from %.0f deg" % [name, a])
		a += SWEEP_STEP
	return out


# The least forward slide at which the seat turns to `turn` touching nothing, or -1 if none on the rails does.
static func clear_from(s: Dictionary, p_z: float, lift: float, turn: float, obstacles: Dictionary, p_half: float) -> float:
	for i in roundi(SLIDE_MAX / SLIDE_STEP) + 1:
		if problems(s, p_z, lift, turn, obstacles, p_half, i * SLIDE_STEP).is_empty():
			return i * SLIDE_STEP
	return -1.0


# The heater box in the build frame: fixed to the floor, measured from the seat's rearmost back and its middle.
static func webasto(s: Dictionary, p_z: float, v: Dictionary) -> AABB:
	var size := Vector3(v.webasto_along, v.webasto_height, v.webasto_across)
	var cz: float = p_z + signf(p_z) * v.webasto_side
	return AABB(Vector3(s.backrest_bottom_x + v.webasto_back, 0, cz - size.z / 2), size)


# The first angle, turning from forward to `turn`, at which the seat touches `box`, and with which part.
static func first_hit(s: Dictionary, p_z: float, lift: float, turn: float, box: AABB, slide: float) -> Dictionary:
	var a := 0.0
	while a <= turn + 1e-6:
		var b := boxes(s, p_z, lift, a, slide)
		for part in b:
			var c: AABB = b[part].intersection(box)
			if minf(c.size.x, minf(c.size.y, c.size.z)) > Fitout.TOUCH:
				return {"angle": a, "part": "seat base" if part == "cushion" else part}
		a += SWEEP_STEP
	return {}


func handbrake() -> AABB:
	return AABB(Vector3(HANDBRAKE.position.x, HANDBRAKE.position.y, -z + WIDTH / 2 + HANDBRAKE.position.z), HANDBRAKE.size)


# In the build frame: the B-pillar trim on the passenger side, the driver's seat, the handbrake if fitted.
func obstacles(v: Dictionary) -> Dictionary:
	var out := {"B-pillar": AABB(Vector3(-PILLAR.x, 0, half - PILLAR.y), Vector3(PILLAR.x, 1.5, PILLAR.y))}
	var driver := boxes(seat, -z, 0.0, 0.0)
	out["driver seat"] = driver.cushion.merge(driver.backrest)
	if v.handbrake:
		out.handbrake = handbrake()
	if v.webasto:
		out.Webasto = webasto(seat, z, v)
	return out


func apply(v: Dictionary, furniture: Dictionary) -> void:
	var lift := lift_of(v.passenger_seat, v.swivel_lift)
	var turn := turn_of(v.passenger_seat, v.passenger_turn)
	nodes.passenger.transform = pose(seat, z, lift, turn, v.passenger_slide)
	var base: MeshInstance3D = nodes.passenger.get_node("base")
	base.visible = lift > 0
	(base.mesh as BoxMesh).size = Vector3(0.4, maxf(lift, 0.001), 0.4)
	base.position = Vector3(0, -lift / 2, 0)
	nodes.handbrake.visible = v.handbrake
	var around := obstacles(v).merged(furniture)
	problems_now = problems(seat, z, lift, turn, around, half, v.passenger_slide)
	hint = ""
	if not problems_now.is_empty():
		# The cab door can be opened to turn the seat, so the slide that clears everything else is the useful number.
		var door: bool = problems_now.any(func(t: String) -> bool: return t.contains("cab door"))
		var c := clear_from(seat, z, lift, turn, around, INF if door else half)
		var rest := "everything but the door" if door else "everything"
		hint = "no slide on the rails clears %s" % rest if c < 0 else "%s clear from %.2f m forward" % [rest, c]
	heater = "" if v.webasto else "not fitted"
	if v.webasto:
		heater = webasto_report(lift, turn, v.passenger_slide, around.Webasto)
	nodes.webasto.visible = v.webasto
	if v.webasto:
		var w: AABB = around.Webasto
		(nodes.webasto.mesh as BoxMesh).size = w.size
		nodes.webasto.position = w.get_center()


# Where the seat meets the heater at this slide, the least slide that turns it clear, and how far it turns clear here.
func webasto_report(lift: float, turn: float, slide: float, box: AABB) -> String:
	var hit := first_hit(seat, z, lift, turn, box, slide)
	if hit.is_empty():
		return "clear"
	var free := "turns clear to %.0f deg here" % (hit.angle - SWEEP_STEP) if hit.angle > 0 else "touches it facing forward"
	var c := clear_from(seat, z, lift, turn, {"Webasto": box}, INF)
	var fix := "no slide clears it at %.0f deg" % turn if c < 0 else "clear at %.0f deg from %.2f m forward" % [turn, c]
	return "%s hits it at %.0f deg with %.2f m slide; %s; %s" % [hit.part, hit.angle, slide, free, fix]


func status() -> Dictionary:
	return {"passenger_seat": "; ".join(problems_now + ([hint] if hint else [])) if problems_now else "clear", "webasto": heater}
