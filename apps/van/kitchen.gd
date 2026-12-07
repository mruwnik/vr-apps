class_name Kitchen
extends Node3D

# The kitchen base units, drawn here instead of the CAD's insides: IKEA-style carcasses of standard widths from the
# cab end with a filler where the next width doesn't fit, each fronted by the chosen layout, and a sink, fridge and hob
# that can each be fitted and moved along the counter. Fronts open in use mode. Clashes go in the status, never
# prevented. Everything is in the van frame: the counter stands against the -z wall, its fronts face +z.

# Fronts top to bottom, as fractions of the front height (IKEA METOD's 20/20/40 cm drawers on an 80 cm unit).
const LAYOUTS := {
	"door + drawer": [["drawer", 0.25], ["door", 0.75]],
	"3 drawers": [["drawer", 0.25], ["drawer", 0.25], ["drawer", 0.5]],
	"door": [["door", 1.0]],
}
const UNIT_WIDTHS := [0.8, 0.6, 0.4, 0.3, 0.2]
# Wider units get a pair of doors.
const SINGLE_DOOR := 0.6
const PLINTH := 0.1
const KICK_SET := 0.05
const SIDE := 0.018
const WORKTOP := 0.025
const FRONT := 0.018
const GAP := 0.003
const BACK := 0.008
# Drawer boxes stop this far under their front's top edge, which leaves room for an induction hob above the top one.
const DRAWER_DROP := 0.05
const RUNNER := 0.013
# Dometic CRX 65 (60 L compressor, door type): width, height, depth incl. door.
const FRIDGE := Vector3(0.448, 0.525, 0.545)
const FRIDGE_DOOR := 0.04
const RIM := 0.03
# Bowl width, front to back, depth, and the bowl's front from the worktop's front edge (the combo's plate front),
# from the catalogues: picking a kind sets the sliders to these, which then override them. Round bowls take the width
# as their diameter.
const SINKS := {
	"rectangular inset": {"width": 0.34, "front_back": 0.28, "depth": 0.15, "front": 0.09},
	# Dometic VA 928: Ø 400 mm over the rim, 130 mm deep.
	"round steel": {"width": 0.34, "front_back": 0.34, "depth": 0.13, "front": 0.09, "round": true},
	# Dometic SNG 420: Ø 420 mm, 148 mm high, glass lid.
	"round, glass lid": {"width": 0.36, "front_back": 0.36, "depth": 0.148, "front": 0.09, "round": true, "lid": true},
	# Dometic MO 9722: sink and 2 burners on one 760 x 325 mm plate, two glass lids; bowl size not published, guessed.
	"sink + 2 burner combo": {"width": 0.28, "front_back": 0.24, "depth": 0.15, "front": 0.15, "lid": true, "combo": Vector2(0.76, 0.325)},
}
const COMBO_BODY := 0.08
# Just past upright, so an opened lid rests back against its stop.
const LID_OPEN := deg_to_rad(95.0)
# Coast specs for a let-go front, in radians or (drawers) metres.
const COAST := {
	"door": {"lo": 0.0, "friction": 4.0, "bounce": 0.25, "latch": [true, false], "settle": 0.4},
	"drawer": {"lo": 0.0, "friction": 1.5, "bounce": 0.1, "latch": [true, false], "settle": 0.1},
	"lid": {"lo": 0.0, "friction": 0.5, "bounce": 0.2, "latch": [false, false], "settle": 0.3},
}
const TAP := Vector2(0.25, 0.18)
# Top plate along x and z, body depth under the worktop top.
const HOBS := {
	"off": {},
	"gas 2 burner": {"size": Vector2(0.46, 0.33), "body": 0.1, "zones": 2},
	"induction 1 zone": {"size": Vector2(0.29, 0.37), "body": 0.055, "zones": 1},
	"induction 2 zones": {"size": Vector2(0.29, 0.52), "body": 0.055, "zones": 2},
}
# Domestic hob manuals ask 0.45 m up to a wall cupboard (some 0.65-0.9); a van has no stricter rule we know of.
const GAS_CLEARANCE := 0.45
const DOOR_OPEN := deg_to_rad(100.0)
const GRAB := 0.1
const SPEED := 4.0
const PULL_INSET := 0.04

var fitout: Fitout
var hands: Hands
var palm: Callable
var parts := {}
# Front name -> {amount, target}; kept across rebuilds so a settings change doesn't snap fronts shut.
var state := {}
var movers := {}
var held := {}
var built_for := []
# The sink kind last seen, so picking another one resets the bowl sliders to its size once.
var shown_kind := ""
var keys: Array = schema().map(func(e: Dictionary) -> String: return e.key)


func _init(p_fitout: Fitout) -> void:
	fitout = p_fitout
	for m in fitout.pieces.kitchen.nodes[0].get_children():
		m.free()
	fitout.add_child(self)


func watch(p_hands: Hands, p_palm: Callable) -> void:
	hands = p_hands
	palm = p_palm


static func schema() -> Array:
	var g := "kitchen"
	var along := func(k: String, label: String, value: float) -> Dictionary:
		return {"key": k, "group": g, "label": label, "type": "float", "min": 0.0, "max": Vehicles.LONGEST, "step": 0.01, "default": value}
	return [
		{"key": "sink_kind", "group": g, "label": "sink kind (sets the bowl sliders)", "type": "choice", "options": SINKS.keys(), "default": "rectangular inset"},
		{"key": "kitchen_layout", "group": g, "label": "units", "type": "choice", "options": LAYOUTS.keys(), "default": "door + drawer"},
		{"key": "sink", "group": g, "label": "sink", "type": "bool", "default": true},
		along.call("sink_x", "sink centre from the cab end m", 0.2),
		{"key": "sink_front", "group": g, "label": "bowl front from the worktop's front edge m", "type": "float", "min": 0.0, "max": 0.4, "step": 0.005, "default": 0.09},
		{"key": "sink_width", "group": g, "label": "bowl width m", "type": "float", "min": 0.15, "max": 0.8, "step": 0.01, "default": 0.34},
		{"key": "sink_front_back", "group": g, "label": "bowl front to back m", "type": "float", "min": 0.15, "max": 0.55, "step": 0.01, "default": 0.28},
		{"key": "sink_depth", "group": g, "label": "bowl depth m", "type": "float", "min": 0.05, "max": 0.3, "step": 0.005, "default": 0.15},
		{"key": "sink_unit", "group": g, "label": "only a door under the sink", "type": "bool", "default": true},
		{"key": "fridge", "group": g, "label": "fridge, 60 L compressor", "type": "bool", "default": true},
		along.call("fridge_x", "fridge centre from the cab end m", 0.8),
		{"key": "hob", "group": g, "label": "hob", "type": "choice", "options": HOBS.keys(), "default": "off"},
		along.call("hob_x", "hob centre from the cab end m", 0.8),
		{"key": "sink_hob_swap", "group": g, "label": "swap sink and hob places", "type": "bool", "default": false},
	]


static func kind_values(kind: String) -> Dictionary:
	var k: Dictionary = SINKS[kind]
	return {"sink_width": k.width, "sink_front_back": k.front_back, "sink_depth": k.depth, "sink_front": k.front}


# Standard widths from `a`, the largest that still fits each time, then a filler for the rest: [x0, x1, kind].
static func fill(a: float, b: float) -> Array:
	var out := []
	while true:
		var fits := UNIT_WIDTHS.filter(func(w: float) -> bool: return w <= b - a + 1e-6)
		if fits.is_empty():
			break
		out.append([a, a + fits[0], "unit"])
		a += fits[0]
	if b - a > 0.001:
		out.append([a, b, "filler"])
	return out


# Everything the counter in `box` holds for settings `v`, in the van frame: ply panels, fronts that open, appliances,
# and the solids under the worktop that must not overlap.
static func plan(v: Dictionary, box: AABB) -> Dictionary:
	var x0 := box.position.x
	var x1 := box.end.x
	var wall := box.position.z
	var face := box.end.z - FRONT
	var top := box.end.y
	var under := top - WORKTOP
	var low := box.position.y + PLINTH
	var p := {"panels": [], "fronts": [], "solids": {}, "units": [], "box": box, "top": top, "holes": []}
	var sink_x: float = v.hob_x if v.sink_hob_swap else v.sink_x
	var hob_x: float = v.sink_x if v.sink_hob_swap else v.hob_x
	var kind: Dictionary = SINKS[v.sink_kind]
	var combo: bool = v.sink and kind.has("combo")
	if v.sink:
		p.sink_kind = v.sink_kind
		var round: bool = kind.get("round", false)
		var bowl := Vector3(v.sink_width, v.sink_depth, v.sink_width if round else v.sink_front_back)
		var c: float = x0 + sink_x
		var back: float = box.end.z - v.sink_front - bowl.z
		var tap_z := back - RIM - 0.05
		if combo:
			# The bowl sits at the plate's cab end, or its rear end when swapped; the burners take the other end.
			var plate := AABB(Vector3(x0 + v.sink_x - kind.combo.x / 2, top, box.end.z - v.sink_front - kind.combo.y), Vector3(kind.combo.x, 0.004, kind.combo.y))
			var bx: float = plate.end.x - 0.04 - bowl.x if v.sink_hob_swap else plate.position.x + 0.04
			back = plate.get_center().z - bowl.z / 2
			c = bx + bowl.x / 2
			tap_z = plate.position.z - 0.06
			var burners := AABB(Vector3(plate.position.x if v.sink_hob_swap else bx + bowl.x, top, plate.position.z), Vector3(plate.size.x - bowl.x - 0.04, 0.006, plate.size.z))
			p.hob = {"kind": "combo", "zones": 2, "plate": plate, "burners": burners}
			p.solids["hob"] = AABB(burners.position + Vector3(0.02, -COMBO_BODY, 0.02), Vector3(burners.size.x - 0.04, COMBO_BODY, burners.size.z - 0.04))
			var mid: float = bx + bowl.x + 0.02 if not v.sink_hob_swap else bx - 0.02
			lid(p, "sink lid" if not v.sink_hob_swap else "burner lid", AABB(Vector3(plate.position.x, top + 0.004, plate.position.z), Vector3(mid - plate.position.x, 0.006, plate.size.z)), false)
			lid(p, "burner lid" if not v.sink_hob_swap else "sink lid", AABB(Vector3(mid, top + 0.004, plate.position.z), Vector3(plate.end.x - mid, 0.006, plate.size.z)), false)
		p.sink = AABB(Vector3(c - bowl.x / 2, top - bowl.y, back), bowl)
		p.solids["sink bowl"] = p.sink
		p.holes.append(Rect2(p.sink.position.x, back, bowl.x, bowl.z))
		p.tap = AABB(Vector3(c - 0.025, top, tap_z), Vector3(0.05, TAP.x, 0.05))
		if kind.get("lid", false) and not combo:
			var rim: AABB = p.sink.grow(RIM)
			lid(p, "sink lid", AABB(Vector3(rim.position.x, top + 0.004, rim.position.z), Vector3(rim.size.x, 0.006, rim.size.z)), round)
	var hob: Dictionary = {} if combo else HOBS[v.hob]
	if not hob.is_empty():
		var size: Vector2 = hob.size
		var c := Vector3(x0 + hob_x, top, box.get_center().z)
		p.hob = {"kind": v.hob, "zones": hob.zones, "plate": AABB(c - Vector3(size.x / 2, 0, size.y / 2), Vector3(size.x, 0.006, size.y))}
		p.solids["hob"] = AABB(c - Vector3(size.x / 2 - 0.02, hob.body, size.y / 2 - 0.02), Vector3(size.x - 0.04, hob.body, size.y - 0.04))
	var spans := [[x0, x1]]
	if v.fridge:
		var w := FRIDGE.x + 2 * SIDE
		var a: float = x0 + v.fridge_x - w / 2
		p.slot = Vector2(a, a + w)
		spans = [[x0, minf(a, x1)], [maxf(a + w, x0), x1]]
		p.fridge = AABB(Vector3(a + SIDE, low, box.end.z - FRIDGE.z), FRIDGE)
		p.solids["fridge"] = p.fridge
	var units := []
	for s in spans:
		if s[1] > s[0]:
			units += fill(s[0], s[1])
	units.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var n := 0
	for u in units:
		if u[2] == "filler":
			p.panels.append(AABB(Vector3(u[0], low, face), Vector3(u[1] - u[0], under - low, FRONT)))
			p.units.append("filler %.2f" % (u[1] - u[0]))
			continue
		n += 1
		var name := "unit %d" % n
		var layout: String = v.kitchen_layout
		if v.sink and v.sink_unit and u[0] < p.sink.end.x and u[1] > p.sink.position.x:
			layout = "door"
		p.units.append("%.2f %s" % [u[1] - u[0], layout])
		carcass(p, name, u[0], u[1])
		var y := under - GAP
		var drawers := 0
		for f in LAYOUTS[layout]:
			var h: float = f[1] * (under - GAP - low)
			if f[0] == "drawer":
				drawers += 1
				drawer(p, "%s drawer %d" % [name, drawers], u[0], u[1], y - h, y)
			elif u[1] - u[0] > SINGLE_DOOR + 1e-6:
				var mid: float = (u[0] + u[1]) / 2
				door(p, name + " door a", u[0], mid, y - h, y, FRONT, Vector3.RIGHT)
				door(p, name + " door b", mid, u[1], y - h, y)
			else:
				door(p, name + " door", u[0], u[1], y - h, y)
			if f[0] == "door":
				var shelf := AABB(Vector3(u[0] + SIDE, y - h / 2, wall + BACK), Vector3(u[1] - u[0] - 2 * SIDE, SIDE, face - wall - BACK))
				p.panels.append(shelf)
				p.solids[name + " shelf"] = shelf
			y -= h
	if v.fridge:
		var a: float = p.slot.x
		var b: float = p.slot.y
		p.units.append("fridge %.2f" % (b - a))
		carcass(p, "fridge", a, b)
		door(p, "fridge door", a + SIDE, b - SIDE, low, low + FRIDGE.y, FRIDGE_DOOR)
		var above := low + FRIDGE.y + GAP
		if under - GAP - above >= 0.1:
			drawer(p, "fridge drawer", a, b, above, under - GAP)
		else:
			p.panels.append(AABB(Vector3(a, above, face), Vector3(b - a, maxf(under - above, 0.001), FRONT)))
	p.panels.append(AABB(Vector3(x0, low - SIDE, wall), Vector3(box.size.x, SIDE, face - wall)))
	p.panels.append(AABB(Vector3(x0, low, wall), Vector3(box.size.x, under - low, BACK)))
	p.panels.append(AABB(Vector3(x0, box.position.y, face - KICK_SET - SIDE), Vector3(box.size.x, PLINTH - SIDE, SIDE)))
	p.worktop = []
	for r: Rect2 in cut(Rect2(x0, wall, box.size.x, box.size.z), p.holes):
		p.worktop.append(AABB(Vector3(r.position.x, under, r.position.y), Vector3(r.size.x, WORKTOP, r.size.y)))
	return p


# A unit's two sides, which the fronts overlay.
static func carcass(p: Dictionary, name: String, a: float, b: float) -> void:
	var box: AABB = p.box
	var low := box.position.y + PLINTH
	var height := box.end.y - WORKTOP - low
	for x in [a, b - SIDE]:
		var side := AABB(Vector3(x, low, box.position.z + BACK), Vector3(SIDE, height, box.size.z - BACK - FRONT))
		p.panels.append(side)
		p.solids["%s side %.2f" % [name, x - box.position.x]] = side


static func drawer(p: Dictionary, name: String, a: float, b: float, y0: float, y1: float) -> void:
	var box: AABB = p.box
	var face := box.end.z - FRONT
	var back := box.position.z + BACK + 0.02
	var inner := AABB(Vector3(a + SIDE + RUNNER, y0 + 0.015, back), Vector3(b - a - 2 * (SIDE + RUNNER), maxf(y1 - y0 - 0.015 - DRAWER_DROP, 0.04), face - back))
	p.fronts.append({"name": name, "kind": "drawer", "front": front_box(box, a, b, y0, y1, FRONT), "box": inner, "travel": inner.size.z - 0.03})
	p.solids[name] = inner


# Hinged at its rear (+x) edge like the CAD's cupboard doors, unless `closed` (hinge to free edge) says otherwise.
static func door(p: Dictionary, name: String, a: float, b: float, y0: float, y1: float, thick: float = FRONT, closed: Vector3 = Vector3.LEFT) -> void:
	var f := front_box(p.box, a, b, y0, y1, thick)
	var hinge_x := f.end.x if closed == Vector3.LEFT else f.position.x
	p.fronts.append({"name": name, "kind": "door", "front": f, "hinge": Vector3(hinge_x, f.get_center().y, f.end.z), "closed": closed, "out": Vector3.BACK, "max": DOOR_OPEN})


# A glass lid lying on the sink, hinged at its back edge, lifting its front.
static func lid(p: Dictionary, name: String, b: AABB, round: bool) -> void:
	p.fronts.append({"name": name, "kind": "lid", "front": b, "round": round, "hinge": Vector3(b.get_center().x, b.position.y, b.position.z), "closed": Vector3.BACK, "out": Vector3.UP, "max": LID_OPEN})


static func front_box(box: AABB, a: float, b: float, y0: float, y1: float, thick: float) -> AABB:
	return AABB(Vector3(a + GAP / 2, y0 + GAP, box.end.z - thick), Vector3(b - a - GAP, y1 - y0 - GAP, thick))


# A front `amount` of the way open (0..1), as a transform of its closed parts.
static func opened(f: Dictionary, amount: float) -> Transform3D:
	if f.kind == "drawer":
		return Transform3D(Basis(), Vector3(0, 0, amount * f.travel))
	var turn := Basis(Doors.axis(f.closed, f.out), amount * f.max)
	return Transform3D(turn, f.hinge - turn * f.hinge)


# Where a front's pull sits while it is shut: drawers centred near the top, doors at the free edge's top corner.
static func pull_frame(f: Dictionary) -> Transform3D:
	var b: AABB = f.front
	if f.kind == "drawer":
		return Pulls.frame(Vector3(b.get_center().x, b.end.y - minf(0.05, b.size.y / 2), b.end.z), Vector3.RIGHT, Vector3.BACK)
	if f.kind == "lid":
		return Pulls.frame(Vector3(b.get_center().x, b.end.y, b.end.z), Vector3.RIGHT, Vector3.UP)
	var free: float = b.position.x + PULL_INSET if f.closed == Vector3.LEFT else b.end.x - PULL_INSET
	return Pulls.frame(Vector3(free, b.end.y - 0.08, b.end.z), Vector3.UP, Vector3.BACK)


# `outer` minus the `holes`, as rectangles: columns between the holes' x edges, each cut around the holes it crosses.
static func cut(outer: Rect2, holes: Array) -> Array:
	var xs := [outer.position.x, outer.end.x]
	for h: Rect2 in holes:
		xs += [clampf(h.position.x, outer.position.x, outer.end.x), clampf(h.end.x, outer.position.x, outer.end.x)]
	xs.sort()
	var out := []
	for i in xs.size() - 1:
		if xs[i + 1] - xs[i] < 1e-6:
			continue
		var mid: float = (xs[i] + xs[i + 1]) / 2
		var zs := [outer.position.y]
		for h: Rect2 in holes:
			if h.position.x < mid and h.end.x > mid:
				zs += [h.position.y, h.end.y]
		zs.append(outer.end.y)
		for j in range(0, zs.size(), 2):
			if zs[j + 1] - zs[j] > 1e-6:
				out.append(Rect2(xs[i], zs[j], xs[i + 1] - xs[i], zs[j + 1] - zs[j]))
	return out


# How far `inner` sticks out of `outer` along x and z (and y when `tall`), the worst side.
static func overhang(inner: AABB, outer: AABB, tall: bool = false) -> float:
	var axes := [0, 1, 2] if tall else [0, 2]
	return axes.reduce(func(m: float, i: int) -> float: return maxf(m, maxf(outer.position[i] - inner.position[i], inner.end[i] - outer.end[i])), 0.0)


# Clashes under the worktop, appliances off the counter, the gas hob under a cupboard, and fronts opened fully into
# the rest of the furniture (`others`: name -> box, without the kitchen itself).
static func problems(p: Dictionary, others: Dictionary) -> Array:
	var box: AABB = p.box
	var out := Fitout.overlaps(p.solids, [])
	var off := {}
	if p.has("sink"):
		off.sink = p.sink.grow(RIM)
		off.tap = p.tap
	if p.has("hob"):
		off.hob = p.hob.plate
	for name in off:
		var o := overhang(off[name], box)
		if o > Fitout.TOUCH:
			out.append("%s %.2f m off the counter" % [name, o])
	if p.has("fridge"):
		var space := AABB(Vector3(box.position.x, box.position.y + PLINTH, box.position.z), Vector3(box.size.x, box.size.y - PLINTH - WORKTOP, box.size.z))
		var o := overhang(AABB(Vector3(p.slot.x, p.fridge.position.y, p.fridge.position.z), Vector3(p.slot.y - p.slot.x, FRIDGE.y, FRIDGE.z)), space, true)
		if o > Fitout.TOUCH:
			out.append("fridge %.2f m off the counter" % o)
	if p.has("hob") and p.hob.kind != "off" and not p.hob.kind.begins_with("induction"):
		var plate: AABB = p.hob.plate
		for name in others:
			var o: AABB = others[name]
			var gap: float = o.position.y - plate.end.y
			if gap >= 0 and gap < GAS_CLEARANCE and o.position.x < plate.end.x and o.end.x > plate.position.x and o.position.z < plate.end.z and o.end.z > plate.position.z:
				out.append("gas hob %.2f m under %s (< %.2f)" % [gap, name, GAS_CLEARANCE])
	var moving := {}
	if p.has("tap"):
		moving.tap = p.tap
	for f in p.fronts:
		var t := opened(f, 1.0)
		moving[f.name + " open"] = t * (f.front.merge(f.box) if f.has("box") else f.front)
	for m in moving:
		for name in others:
			var cutbox: AABB = moving[m].intersection(others[name])
			var depth := minf(cutbox.size.x, minf(cutbox.size.y, cutbox.size.z))
			if depth > Fitout.TOUCH:
				out.append("%s / %s %.2f m" % [m, name, depth])
	return out


func status() -> Dictionary:
	if parts.is_empty() or not visible:
		return {}
	var others := fitout.boxes()
	others.erase("kitchen")
	var trouble := problems(parts, others)
	var out := {"kitchen": ", ".join(parts.units), "kitchen_clashes": "; ".join(trouble) if trouble else "none"}
	if parts.has("sink"):
		var b: AABB = parts.sink
		out.sink = "%s, bowl %.2f x %.2f x %.2f m" % [parts.sink_kind, b.size.x, b.size.z, b.size.y]
		if parts.get("hob", {}).get("kind", "") == "combo" and fitout.van.settings.values.hob != "off":
			out.sink += ", its burners replace the %s hob" % fitout.van.settings.values.hob
	var high := others.values().filter(func(o: AABB) -> bool: return parts.has("hob") and o.position.y > parts.top and o.position.x < parts.hob.plate.end.x and o.end.x > parts.hob.plate.position.x and o.position.z < parts.hob.plate.end.z)
	if not high.is_empty():
		out.hob_clearance = snappedf(high.map(func(o: AABB) -> float: return o.position.y - parts.hob.plate.end.y).min(), 0.01)
	return out


func open_count() -> int:
	return state.values().filter(func(s: Dictionary) -> bool: return s.amount > 0.05).size()


# --- drawing ---

# Rebuilt whenever the counter's box or a kitchen setting changes, whatever changed it (a setting, an edit-mode drag).
func _process(delta: float) -> void:
	var v: Dictionary = fitout.van.settings.values
	var box: AABB = fitout.transform_of("kitchen") * fitout.pieces.kitchen.bounds
	var key := [box, fitout.on("kitchen"), v.doors_open, v.cupboard_handle, v.handles] + keys.map(func(k: String) -> Variant: return v[k])
	if v.sink_kind != shown_kind and shown_kind != "":
		shown_kind = v.sink_kind
		fitout.van.settings.change(kind_values(v.sink_kind))
		return
	shown_kind = v.sink_kind
	if key != built_for and held.is_empty():
		built_for = key
		build(v, box)
	for side in held:
		drag(side)
	for name in movers:
		var s: Dictionary = state[name]
		var f: Dictionary = movers[name].front
		if held.values().any(func(g: Dictionary) -> bool: return g.front.name == name):
			Coast.record(s.samples, Time.get_ticks_msec() / 1000.0, s.amount * reach(f))
		elif s.has("v"):
			var event := coast(f, s, delta)
			if event != "" and hands:
				hands.rig.pulse(hands.state[s.by].hand, 0.3 if event == "latch" else 0.2, 0.03)
		else:
			s.amount = move_toward(s.amount, s.target, SPEED * delta)
		movers[name].node.transform = opened(movers[name].front, s.amount)


func build(v: Dictionary, box: AABB) -> void:
	for c in get_children():
		c.free()
	movers.clear()
	visible = fitout.on("kitchen")
	parts = plan(v, box)
	for b: AABB in parts.panels:
		add_child(panel(b))
	for b: AABB in parts.worktop:
		add_child(panel(b, "worktop"))
	var was := state
	state = {}
	for f in parts.fronts:
		var node := Node3D.new()
		add_child(node)
		var fridge: bool = f.name == "fridge door"
		if f.kind == "lid":
			var b: AABB = f.front
			node.add_child(disc(b.get_center(), b.size.x / 2, b.size.y, Materials.cached("lid glass", lid_glass)) if f.round else slab(b, Materials.cached("lid glass", lid_glass)))
		else:
			node.add_child(slab(f.front, Materials.cab_plastic()) if fridge else panel(f.front, "fronts"))
		if f.has("box"):
			drawer_box(node, f.box)
		var pull := Pulls.make("bar" if fridge else v.cupboard_handle, 0.12)
		pull.transform = pull_frame(f)
		pull.visible = (v.handles or fridge) and f.kind != "lid"
		node.add_child(pull)
		movers[f.name] = {"node": node, "front": f}
		state[f.name] = {"amount": was.get(f.name, {}).get("amount", 0.0), "target": 1.0 if v.doors_open else 0.0, "samples": []}
	if parts.has("fridge"):
		var f: AABB = parts.fridge
		add_child(slab(AABB(f.position, f.size - Vector3(0, 0, FRIDGE_DOOR)), Materials.metal()))
	if parts.has("sink"):
		draw_sink(parts.sink, parts.tap, SINKS[v.sink_kind])
	if parts.has("hob"):
		draw_hob(parts.hob)


func drawer_box(node: Node3D, b: AABB) -> void:
	var t := 0.012
	for part in [
		AABB(b.position, Vector3(b.size.x, t, b.size.z)),
		AABB(b.position, Vector3(b.size.x, b.size.y, t)),
		AABB(b.position, Vector3(t, b.size.y, b.size.z)),
		AABB(Vector3(b.end.x - t, b.position.y, b.position.z), Vector3(t, b.size.y, b.size.z)),
	]:
		node.add_child(panel(part))


func draw_sink(bowl: AABB, tap: AABB, kind: Dictionary) -> void:
	var steel := Materials.metal()
	var t := 0.002
	var top := bowl.end.y
	var rim := bowl.grow(RIM)
	var c := tap.get_center()
	add_child(disc(Vector3(c.x, tap.position.y + tap.size.y / 2, c.z), 0.015, tap.size.y, steel))
	add_child(slab(AABB(Vector3(c.x - 0.012, tap.end.y - 0.025, c.z), Vector3(0.024, 0.02, TAP.y)), steel))
	add_child(disc(Vector3(bowl.get_center().x, bowl.position.y + t, bowl.get_center().z), 0.03, 0.002, Materials.cab_plastic()))
	if kind.get("round", false):
		var wall := CylinderMesh.new()
		wall.top_radius = bowl.size.x / 2
		wall.bottom_radius = bowl.size.x / 2 - 0.02
		wall.height = bowl.size.y
		wall.cap_top = false
		var n := MeshInstance3D.new()
		n.mesh = wall
		n.material_override = Materials.cached("steel inside", steel_inside)
		n.position = bowl.get_center()
		add_child(n)
		var ring := MeshInstance3D.new()
		ring.mesh = square_ring(bowl.size.x / 2, bowl.size.x / 2 + RIM, 48)
		ring.material_override = Materials.cached("steel inside", steel_inside)
		ring.position = Vector3(bowl.get_center().x, top + 0.004, bowl.get_center().z)
		add_child(ring)
		return
	var flat: Array = [] if kind.has("combo") else [
		AABB(Vector3(rim.position.x, top, rim.position.z), Vector3(rim.size.x, 0.004, RIM)),
		AABB(Vector3(rim.position.x, top, bowl.end.z), Vector3(rim.size.x, 0.004, RIM)),
		AABB(Vector3(rim.position.x, top, bowl.position.z), Vector3(RIM, 0.004, bowl.size.z)),
		AABB(Vector3(bowl.end.x, top, bowl.position.z), Vector3(RIM, 0.004, bowl.size.z)),
	]
	for part in flat + [
		AABB(bowl.position, Vector3(bowl.size.x, t, bowl.size.z)),
		AABB(bowl.position, Vector3(bowl.size.x, bowl.size.y, t)),
		AABB(Vector3(bowl.position.x, bowl.position.y, bowl.end.z - t), Vector3(bowl.size.x, bowl.size.y, t)),
		AABB(bowl.position, Vector3(t, bowl.size.y, bowl.size.z)),
		AABB(Vector3(bowl.end.x - t, bowl.position.y, bowl.position.z), Vector3(t, bowl.size.y, bowl.size.z)),
	]:
		add_child(slab(part, steel))


# A flat square plate with a round hole: the rim of a round bowl over the worktop's square cut-out.
static func square_ring(inner: float, half: float, segments: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	for i in segments:
		var pts := []
		for a in [TAU * i / segments, TAU * (i + 1) / segments]:
			var d := Vector2(cos(a), sin(a))
			var q := d * half / maxf(absf(d.x), absf(d.y))
			pts.append([Vector3(d.x * inner, 0, d.y * inner), Vector3(q.x, 0, q.y)])
		for tri in [[pts[0][0], pts[1][1], pts[0][1]], [pts[0][0], pts[1][0], pts[1][1]]]:
			for v: Vector3 in tri:
				st.add_vertex(v)
	return st.commit()


func draw_hob(h: Dictionary) -> void:
	var plate: AABB = h.plate
	var gas: bool = not h.kind.begins_with("induction")
	if h.kind == "combo":
		for r: Rect2 in cut(Rect2(plate.position.x, plate.position.z, plate.size.x, plate.size.z), [Rect2(parts.sink.position.x, parts.sink.position.z, parts.sink.size.x, parts.sink.size.z)]):
			add_child(slab(AABB(Vector3(r.position.x, plate.position.y, r.position.y), Vector3(r.size.x, plate.size.y, r.size.y)), Materials.metal()))
		plate = h.burners
	else:
		add_child(slab(plate, Materials.metal() if gas else Materials.cached("hob glass", glass)))
	var c := plate.get_center()
	var y := plate.end.y
	for i in h.zones:
		var off: float = (i - (h.zones - 1) / 2.0) * (plate.size.x / 2 if gas else plate.size.z / 2)
		var at := c + (Vector3(off, 0, 0) if gas else Vector3(0, 0, off))
		at.y = y
		if not gas:
			var ring := TorusMesh.new()
			ring.inner_radius = 0.085
			ring.outer_radius = 0.092
			var r := MeshInstance3D.new()
			r.mesh = ring
			r.material_override = Materials.cached("hob zone", zone)
			r.transform = Transform3D(Basis.from_scale(Vector3(1, 0.05, 1)), at)
			add_child(r)
			continue
		add_child(disc(at + Vector3(0, 0.01, 0), 0.04, 0.02, Materials.cab_plastic()))
		for d in [Vector3(0.2, 0.008, 0.012), Vector3(0.012, 0.008, 0.2)]:
			add_child(slab(AABB(at + Vector3(-d.x / 2, 0.025, -d.z / 2), d), Materials.cab_plastic()))
		for corner in [Vector3(-0.09, 0, 0), Vector3(0.09, 0, 0), Vector3(0, 0, -0.09), Vector3(0, 0, 0.09)]:
			add_child(slab(AABB(at + corner + Vector3(-0.005, 0, -0.005), Vector3(0.01, 0.025, 0.01)), Materials.cab_plastic()))


static func glass() -> Material:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.03, 0.03, 0.035)
	m.roughness = 0.08
	m.metallic_specular = 0.8
	return m


static func lid_glass() -> Material:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.55, 0.62, 0.6, 0.35)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 0.05
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


static func steel_inside() -> Material:
	var m: StandardMaterial3D = Materials.metal().duplicate()
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


static func zone() -> Material:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.55, 0.55, 0.58)
	m.roughness = 0.3
	return m


func panel(b: AABB, role := "carcass") -> MeshInstance3D:
	var n := slab(b, null)
	Materials.ply(n, role)
	return n


func slab(b: AABB, mat: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = b.size
	var n := MeshInstance3D.new()
	n.mesh = mesh
	n.material_override = mat
	n.position = b.get_center()
	return n


func disc(at: Vector3, r: float, h: float, mat: Material) -> MeshInstance3D:
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = h
	var n := MeshInstance3D.new()
	n.mesh = c
	n.material_override = mat
	n.position = at
	return n


# --- use mode: fronts slide and swing by hand ---

func grab(side: String) -> bool:
	if not visible:
		return false
	var p: Vector3 = palm.call(side)
	var best := {}
	var best_d := GRAB
	for name in movers:
		var m: Dictionary = movers[name]
		var d: float = (m.node.transform * pull_frame(m.front).origin).distance_to(p)
		if d < best_d and not held.values().any(func(g: Dictionary) -> bool: return g.front.name == name):
			best = m.front
			best_d = d
	if best.is_empty():
		return false
	var s: Dictionary = state[best.name]
	held[side] = {"front": best, "start": s.amount, "palm": p}
	if best.kind != "drawer":
		held[side].offset = s.amount * best.max - Doors.swing(best.hinge, Doors.axis(best.closed, best.out), best.closed, p)
	hands.rig.pulse(hands.state[side].hand, 0.4, 0.04)
	return true


func drag(side: String) -> void:
	var g: Dictionary = held[side]
	var f: Dictionary = g.front
	var p: Vector3 = palm.call(side)
	var s: Dictionary = state[f.name]
	var was: float = s.amount
	if f.kind == "drawer":
		s.amount = clampf(g.start + (p.z - g.palm.z) / f.travel, 0.0, 1.0)
	else:
		var a: float = Doors.swing(f.hinge, Doors.axis(f.closed, f.out), f.closed, p) + g.offset
		s.amount = clampf(wrapf(a, -PI, PI) / f.max, 0.0, 1.0)
	if s.amount != was and s.amount in [0.0, 1.0]:
		hands.rig.pulse(hands.state[side].hand, 0.25, 0.03)


# A let-go front keeps the hand's speed: friction, end stops that bounce or latch shut, lids their own weight.
func release(side: String) -> void:
	if not held.has(side):
		return
	var s: Dictionary = state[held[side].front.name]
	s.v = Coast.velocity(s.samples)
	s.by = side
	s.samples.clear()
	held.erase(side)


# Full travel in the front's own units: metres for a drawer, radians for doors and lids.
static func reach(f: Dictionary) -> float:
	return f.travel if f.kind == "drawer" else f.max


# One frame of a let-go front's coast; returns the end-stop event, if any.
static func coast(f: Dictionary, s: Dictionary, delta: float) -> String:
	var full := reach(f)
	var spec: Dictionary = COAST[f.kind].merged({"hi": full})
	var accel := Coast.lid_weight(s.amount * full, f.front.size.z) if f.kind == "lid" else 0.0
	var r := Coast.step(s.amount * full, s.v, delta, accel, spec)
	s.amount = r.q / full
	s.v = r.v
	if r.rest:
		s.erase("v")
		s.target = s.amount
	return r.event
