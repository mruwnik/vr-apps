class_name Dogs
extends Node3D

# Two Shiba Inus in the bed's den, side by side across the van and facing out of it: one starts lying on the -z
# side, one sitting on the +z side. Each gets a slot of the den in proportion to what its starting posture needs.

const Dog := preload("res://van/dog.gd")
const FloorGrid := preload("res://van/floor_grid.gd")
# Room each dog needs around it, and clear air above the sitting head.
const MARGIN := Dog.MARGIN
const CLEAR := 0.05
const STARTS := ["lie", "sit"]

var dogs: Array = []
var alive := true
var rig: Node3D
var hands: Hands
var den := AABB()
# What the dogs walk on and around: {"area": Rect2 (x, z), "floor", "obstacles": [AABB], "bed": {} or the sleeping
# surface {"front", "rear", "half", "top", "headroom", "low": [AABB too low to stand under]}}, all in this frame.
var surroundings := {}
var grid: FloorGrid
var survey_left := 0.0


func _init() -> void:
	for i in STARTS.size():
		var d := Dog.new(STARTS[i], 1 + 7919 * i)
		dogs.append(d)
		add_child(d)


static func bounds(pose: String) -> AABB:
	return Dog.bounds(Dog.POSES[pose])


static func extent(pose: String) -> Vector3:
	var b := bounds(pose)
	return Vector3(b.size.x, b.end.y, b.size.z)


# Den size (x along the van, y up, z across) both dogs need side by side, facing out.
static func need() -> Vector3:
	var sit := extent("sit")
	var lie := extent("lie")
	return Vector3(maxf(sit.x, lie.x) + MARGIN, sit.y + CLEAR, sit.z + lie.z + 2 * MARGIN)


static func fit(den: Vector3) -> Dictionary:
	var short := (need() - den).max(Vector3.ZERO)
	return {"fits": short == Vector3.ZERO, "headroom": den.y - extent("sit").y, "short": short}


static func slots(den: AABB) -> Array:
	var split := den.position.z + den.size.z * (extent(STARTS[0]).z + MARGIN) / need().z
	var near := AABB(den.position, Vector3(den.size.x, den.size.y, split - den.position.z))
	return [near, AABB(Vector3(den.position.x, den.position.y, split), Vector3(den.size.x, den.size.y, den.end.z - split))]


func place(p_den: AABB) -> void:
	den = p_den
	var s := slots(den)
	dogs[0].settle(s[0], -1.0)
	dogs[1].settle(s[1], 1.0)
	set_surroundings(surroundings)


func set_surroundings(s: Dictionary) -> void:
	surroundings = s
	grid = null if s.is_empty() or den == AABB() else FloorGrid.new(s.area, s.floor, s.obstacles, [den])


# The van as the dogs need it, from the bed (this node's parent) and the fit-out.
func survey() -> Dictionary:
	var bed: Node = get_parent()
	if not bed is Bed or bed.van.get("fitout") == null or not bed.boxes.has("bed"):
		return {}
	var s: Dictionary = bed.van.settings.values
	var f: Dictionary = bed.van.fitout.walkable_floor()
	# A made bed has a duvet on the mattress and pillows at the rear, which the dogs keep off.
	var made: bool = s.bed_mattress == "made"
	var top: float = bed.lay.mattress_y + (Bed.MATTRESS if s.bed_mattress != "bare" else 0.0) + (0.04 if made else 0.0)
	var low: Array = bed.boxes.keys().filter(func(n: String) -> bool: return n.begins_with("shelf")).map(func(n: String) -> AABB: return bed.boxes[n]
			).filter(func(b: AABB) -> bool: return b.position.y - top < Dog.JUMP_HEADROOM)
	var perch := {"front": bed.lay.x1 - bed.lay.surface, "rear": bed.lay.x1 - (0.5 if made else 0.0), "half": bed.lay.half, "top": top, "headroom": bed.lay.headroom, "low": low} if s.bed_top else {}
	return {"area": Rect2(f.x0, -f.half, f.x1 - f.x0, 2 * f.half), "floor": f.y, "obstacles": bed.van.fitout.floor_obstacles(), "bed": perch}


func watch(p_rig: Node3D, p_hands: Hands) -> void:
	rig = p_rig
	hands = p_hands


func add_routes(http: Node) -> void:
	http.route("/dogs", func(q: Dictionary) -> Dictionary:
		var out := {}
		if q.has("do"):
			var d: Node3D = dogs[clampi(int(q.get("dog", "0")), 0, dogs.size() - 1)]
			out["ok"] = d.order(q.do, {"grid": grid, "bed": surroundings.get("bed", {}), "others": []} if grid else {})
		out["dogs"] = dogs.map(func(d: Node3D) -> Dictionary: return {"posture": d.posture(), "where": d.where, "asleep": d.asleep(), "c": str(d.to.c), "path": str(d.path), "steps": d.plan.size(), "hold": snappedf(d.hold, 0.1)})
		return out)


func set_alive(on: bool) -> void:
	alive = on
	if on:
		return
	for d in dogs:
		d.rest()


func _process(delta: float) -> void:
	if not alive or not rig or not is_inside_tree():
		return
	survey_left -= delta
	if survey_left <= 0:
		survey_left = 1.0
		var s := survey()
		if str(s) != str(surroundings):
			set_surroundings(s)
	step(delta, sense())


# The wearer's head and palms in this node's frame, so a mirrored interior needs no special case.
func sense() -> Dictionary:
	var inv := global_transform.affine_inverse()
	return {"eye": inv * rig.camera.global_position, "gaze": (inv.basis * -rig.camera.global_basis.z).normalized(),
			"hands": hands.state.values().map(func(s: Dictionary) -> Vector3: return inv * s.model.global_position)}


func step(dt: float, senses: Dictionary) -> Array:
	var pulses := []
	var out: Variant = null
	for d in dogs:
		if d.outing():
			out = d
	for d in dogs:
		var world := {}
		if grid:
			world = {"grid": grid, "bed": surroundings.bed, "out": out, "feet": Vector3(senses.eye.x, grid.y, senses.eye.z),
					"others": dogs.filter(func(o: Node3D) -> bool: return o != d).map(func(o: Node3D) -> AABB: return o.slot if o.where == "den" else AABB(o.to.c - Vector3(0.35, 0, 0.35), Vector3(0.7, 1, 0.7)))}
		pulses.append_array(d.step(dt, senses, world))
	if rig:
		var held: Array = hands.state.values()
		for p in pulses:
			rig.pulse(held[p[0]].hand, p[1], p[2])
	return pulses
