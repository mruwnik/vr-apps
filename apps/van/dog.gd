extends Node3D

# One low-poly Shiba Inu that breathes, blinks, flicks its ears, watches the wearer and their hands, wags, leans into petting
# and changes posture now and then, always inside its slot of the den. Built in a dog frame (+x nose, y up, ground
# at 0) for a 0.38 m shoulder dog; placed facing -x, out of the den. Senses arrive in the parent's frame, so a
# mirrored parent (left/right-hand drive) needs nothing special.

const RED := Color(0.8, 0.45, 0.2)
const CREAM := Color(0.96, 0.9, 0.78)
const NOSE := Color(0.08, 0.07, 0.06)
const MARGIN := 0.05
# The unit meshes fill a 1 m cube centred on the origin; a torus is flat, so it is stood up and thickened.
const TORUS_THICKNESS := 0.23
const UNIT := AABB(Vector3(-0.5, -0.5, -0.5), Vector3.ONE)
# A torus before shaped() stands it up: flat, its tube as thick as TORUS_THICKNESS.
const FLAT_RING := AABB(Vector3(-0.5, -TORUS_THICKNESS / 2, -0.5), Vector3(1, TORUS_THICKNESS, 1))
const BODY := {
	"haunch": ["ball", RED], "torso": ["ball", RED], "chest": ["ball", CREAM], "leg_l": ["box", RED], "leg_r": ["box", RED],
	"foot_l": ["box", CREAM], "foot_r": ["box", CREAM], "tail": ["ring", RED],
}
# Head frame: origin at the head's centre. The neck joint sits behind and below it.
const NECK := Vector3(-0.04, -0.04, 0)
const HEAD := {
	"skull": ["ball", RED, Vector3(0.15, 0.13, 0.13), Vector3(0, 0, 0)],
	"muzzle": ["box", CREAM, Vector3(0.08, 0.055, 0.065), Vector3(0.09, -0.025, 0)],
	"nose": ["box", NOSE, Vector3(0.02, 0.02, 0.025), Vector3(0.135, -0.01, 0)],
	"eye_l": ["box", NOSE, Vector3(0.012, 0.018, 0.016), Vector3(0.058, 0.02, 0.032)],
	"eye_r": ["box", NOSE, Vector3(0.012, 0.018, 0.016), Vector3(0.058, 0.02, -0.032)],
	"ear_l": ["cone", RED, Vector3(0.05, 0.07, 0.035), Vector3(-0.015, 0.09, 0.04)],
	"ear_r": ["cone", RED, Vector3(0.05, 0.07, 0.035), Vector3(-0.015, 0.09, -0.04)],
}
# Per posture: head centre, the head's resting turn (roll, yaw, pitch) and each body part's [size, centre, tilt about z,
# then optionally yaw about y and roll about x].
# Parts a posture doesn't show are tucked inside the body so they don't change its bounds.
const POSES := {
	"sit": {"head": Vector3(0.06, 0.47, 0), "turn": Vector3.ZERO, "parts": {
		"haunch": [Vector3(0.26, 0.2, 0.24), Vector3(-0.08, 0.1, 0), 0.0],
		"torso": [Vector3(0.18, 0.34, 0.18), Vector3(0, 0.27, 0), -0.4],
		"chest": [Vector3(0.08, 0.2, 0.15), Vector3(0.07, 0.27, 0), 0.0],
		"leg_l": [Vector3(0.045, 0.28, 0.045), Vector3(0.08, 0.14, 0.05), 0.0],
		"leg_r": [Vector3(0.045, 0.28, 0.045), Vector3(0.08, 0.14, -0.05), 0.0],
		"foot_l": [Vector3(0.14, 0.035, 0.05), Vector3(0, 0.018, 0.08), 0.0],
		"foot_r": [Vector3(0.14, 0.035, 0.05), Vector3(0, 0.018, -0.08), 0.0],
		"tail": [Vector3(0.13, 0.13, 0.05), Vector3(-0.19, 0.2, 0), 0.0],
	}},
	"lie": {"head": Vector3(0.22, 0.26, 0), "turn": Vector3.ZERO, "parts": {
		"haunch": [Vector3(0.2, 0.15, 0.2), Vector3(-0.12, 0.1, 0), 0.0],
		"torso": [Vector3(0.46, 0.19, 0.25), Vector3(-0.02, 0.1, 0), 0.0],
		"chest": [Vector3(0.12, 0.14, 0.16), Vector3(0.17, 0.11, 0), 0.0],
		"leg_l": [Vector3(0.17, 0.04, 0.045), Vector3(0.27, 0.02, 0.055), 0.0],
		"leg_r": [Vector3(0.17, 0.04, 0.045), Vector3(0.27, 0.02, -0.055), 0.0],
		"foot_l": [Vector3(0.12, 0.03, 0.045), Vector3(-0.12, 0.02, 0.1), 0.0],
		"foot_r": [Vector3(0.12, 0.03, 0.045), Vector3(-0.12, 0.02, -0.1), 0.0],
		"tail": [Vector3(0.13, 0.13, 0.05), Vector3(-0.21, 0.2, 0), 0.0],
	}},
	# A donut: body round to the left, nose back at the tail, the tail lying flat over the nose.
	"curl": {"head": Vector3(0.14, 0.09, -0.084), "turn": Vector3(0.3, 3.0, 0), "parts": {
		"haunch": [Vector3(0.22, 0.17, 0.22), Vector3(-0.1, 0.085, 0.03), 0.0],
		"torso": [Vector3(0.3, 0.15, 0.17), Vector3(0, 0.08, 0.09), 0.0, 0.35],
		"chest": [Vector3(0.12, 0.13, 0.15), Vector3(0.12, 0.075, 0.02), 0.0, 1.2],
		"leg_l": [Vector3(0.12, 0.035, 0.04), Vector3(0.1, 0.02, -0.06), 0.0, 1.6],
		"leg_r": [Vector3(0.12, 0.035, 0.04), Vector3(0.06, 0.02, -0.03), 0.0, 1.6],
		"foot_l": [Vector3(0.1, 0.03, 0.04), Vector3(-0.1, 0.02, 0.08), 0.0],
		"foot_r": [Vector3(0.1, 0.03, 0.04), Vector3(-0.12, 0.02, -0.01), 0.0],
		"tail": [Vector3(0.17, 0.17, 0.05), Vector3(-0.05, 0.075, -0.1), 0.0, 0.0, PI / 2],
	}},
	"stand": {"head": Vector3(0.27, 0.45, 0), "turn": Vector3.ZERO, "parts": {
		"haunch": [Vector3(0.2, 0.2, 0.2), Vector3(-0.13, 0.3, 0), 0.0],
		"torso": [Vector3(0.42, 0.2, 0.22), Vector3(0, 0.3, 0), 0.0],
		"chest": [Vector3(0.1, 0.18, 0.15), Vector3(0.17, 0.3, 0), 0.0],
		"leg_l": [Vector3(0.045, 0.25, 0.045), Vector3(0.14, 0.125, 0.06), 0.0],
		"leg_r": [Vector3(0.045, 0.25, 0.045), Vector3(0.14, 0.125, -0.06), 0.0],
		"foot_l": [Vector3(0.05, 0.25, 0.05), Vector3(-0.15, 0.125, 0.07), 0.0],
		"foot_r": [Vector3(0.05, 0.25, 0.05), Vector3(-0.15, 0.125, -0.07), 0.0],
		"tail": [Vector3(0.13, 0.13, 0.05), Vector3(-0.19, 0.45, 0), 0.0],
	}},
	"bow": {"head": Vector3(0.3, 0.17, 0), "turn": Vector3(0, 0, 0.25), "parts": {
		"haunch": [Vector3(0.2, 0.2, 0.2), Vector3(-0.15, 0.32, 0), 0.0],
		"torso": [Vector3(0.42, 0.2, 0.22), Vector3(0, 0.24, 0), -0.35],
		"chest": [Vector3(0.1, 0.16, 0.15), Vector3(0.17, 0.16, 0), 0.0],
		"leg_l": [Vector3(0.18, 0.04, 0.045), Vector3(0.25, 0.02, 0.06), 0.0],
		"leg_r": [Vector3(0.18, 0.04, 0.045), Vector3(0.25, 0.02, -0.06), 0.0],
		"foot_l": [Vector3(0.05, 0.27, 0.05), Vector3(-0.16, 0.135, 0.07), 0.0],
		"foot_r": [Vector3(0.05, 0.27, 0.05), Vector3(-0.16, 0.135, -0.07), 0.0],
		"tail": [Vector3(0.13, 0.13, 0.05), Vector3(-0.2, 0.47, 0), 0.0],
	}},
	"crouch": {"head": Vector3(0.27, 0.39, 0), "turn": Vector3(0, 0, 0.15), "parts": {
		"haunch": [Vector3(0.2, 0.2, 0.2), Vector3(-0.13, 0.24, 0), 0.0],
		"torso": [Vector3(0.42, 0.2, 0.22), Vector3(0, 0.24, 0), 0.0],
		"chest": [Vector3(0.1, 0.18, 0.15), Vector3(0.17, 0.24, 0), 0.0],
		"leg_l": [Vector3(0.045, 0.19, 0.045), Vector3(0.14, 0.095, 0.06), 0.0],
		"leg_r": [Vector3(0.045, 0.19, 0.045), Vector3(0.14, 0.095, -0.06), 0.0],
		"foot_l": [Vector3(0.05, 0.19, 0.05), Vector3(-0.15, 0.095, 0.07), 0.0],
		"foot_r": [Vector3(0.05, 0.19, 0.05), Vector3(-0.15, 0.095, -0.07), 0.0],
		"tail": [Vector3(0.13, 0.13, 0.05), Vector3(-0.19, 0.39, 0), 0.0],
	}},
}
# What a dog may do next from each posture: sequences of [posture, anchor, seconds to blend in, seconds held]; the
# last step of a sequence is held for HOLD. "spin" turns around in place before lying down, as dogs do; it needs a
# slot the dog can turn in.
const NEXT := {
	"sit": [[["lie", "edge", 1.4]], [["stand", "edge", 1.0]]],
	"lie": [[["sit", "edge", 1.2]], [["stand", "edge", 1.2]], [["curl", "edge", 2.0]],
			[["stand", "centre", 1.2, 0.3], ["spin", "centre", 2.8, 0.2], ["curl", "edge", 1.8]]],
	"curl": [[["lie", "edge", 1.6]]],
	"stand": [[["sit", "edge", 1.0]], [["lie", "edge", 1.4]], [["bow", "edge", 0.8, 1.8], ["stand", "edge", 0.9]],
			[["stand", "centre", 1.0, 0.2], ["spin", "centre", 2.8, 0.2], ["lie", "edge", 1.4]]],
}
# Seconds a posture is held, min and max.
const HOLD := {"sit": [25.0, 70.0], "lie": [35.0, 90.0], "curl": [90.0, 220.0], "stand": [4.0, 12.0]}
# Head look limits (radians) from the posture's resting turn; shrunk per posture when the slot is tight.
const YAW := 1.05
const PITCH_UP := 0.45
const PITCH_DOWN := 0.5
const ROLL := 0.25
const REACHES := [1.0, 0.75, 0.5, 0.25, 0.0]
const TURN_RATE := 4.0
const SEE := 2.5
const VIEW := 1.9
const HAND_LOOK := 0.7
const HAND_WAG := 0.6
const PET := 0.15
const GAZED := 0.97
const WAG_HZ := 2.6
const WAG := 0.45
const BREATH := {"awake": [0.35, 0.03], "asleep": [0.18, 0.045]}
# Dogs blink far less than people: a quick lid now and then.
const BLINK := [10.0, 30.0]
const BLINK_TIME := 0.12
const DROWSY := 0.5
# Out of the den: a trot along a path on the floor grid, keeping the body centre this far from anything.
const ROOM := 0.2
const LINGER_ROOM := 0.3
const WALK_SPEED := 0.5
const STRIDE := 0.32
const TURN_SPEED := 2.5
const SWING := 0.45
const BOB := 0.012
const WALK_K := 0.5
# The wearer's feet (the headset over the floor): a dog doesn't walk its chest closer than this toward them.
const FEET := 0.3
const PORCH := 0.45
# A Shiba jumps onto a bed (mattress top) up to this high, from a run-up this far before its front edge.
const JUMP_MAX := 0.9
const JUMP_HEADROOM := 0.65
const RUN_UP := 0.5
const LAND := 0.35
const FLIGHT := 0.5
const ARC := 0.2
const BED_EDGE := 0.35
const STUCK := 3

static var centres := {}

var rng := RandomNumberGenerator.new()
var start: String
var slot := AABB()
var outer := 1.0
var reach := {}
var parts := {}
var neck := Node3D.new()
# Where the dog is going and came from: {"pose", "c" (bounds centre in the parent), "bc" (in the dog), "yaw", "k"},
# plus the step's "arc" while jumping.
var from := {}
var to := {}
var blend := 1.0
var blend_time := 1.0
var gait_dir := 0.0
var plan := []
var hold := 0.0
# "den", "floor" or "bed".
var where := "den"
var path: Array[Vector3] = []
var path_hold := 0.0
var waited := 0.0
var fails := 0
var perch_z := 0.0
var time := 0.0
var look := Vector3.ZERO
var idle := Vector3.ZERO
var idle_left := 0.0
var watch_left := 0.0
var away_left := 0.0
var petting := -1
var pet_at := Vector3.ZERO
var stroke := 0.0
var wag := 0.0
var wag_phase := 0.0
var breath := 0.0
var breath_phase := 0.0
var blink_left := 0.0
var eyes := 1.0
var flick_left := 0.0
var flick_ear := 1.0
var gait := 0.0
var stride := 0.0
var sway: Array[float] = []


func _init(p_start: String, p_seed: int) -> void:
	start = p_start
	rng.seed = p_seed
	sway = [rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU]
	add_child(neck)
	for name in BODY:
		parts[name] = mesh(BODY[name][0], BODY[name][1])
		parts[name].name = name
		add_child(parts[name])
	for name in HEAD:
		parts[name] = mesh(HEAD[name][0], HEAD[name][1])
		parts[name].name = name
		neck.add_child(parts[name])
	blink_left = rng.randf_range(BLINK[0], BLINK[1])
	flick_left = rng.randf_range(2.0, 10.0)


func mesh(shape: String, colour: Color) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = unit_mesh(shape)
	m.material_override = Materials.fabric(colour)
	return m


static func part_basis(p: Array) -> Basis:
	return Basis(Vector3.UP, p[3] if p.size() > 3 else 0.0) * Basis(Vector3.BACK, p[2]) * Basis(Vector3.RIGHT, p[4] if p.size() > 4 else 0.0)


# Everything about a frame of the dog, as dog-frame transforms of each part (and the neck joint).
static func layout(pose: Dictionary, p_look := Vector3.ZERO, anim := {}) -> Dictionary:
	var out := {}
	var swell := Vector3(1, 1 + anim.get("breath", 0.0), 1)
	var stride_k: float = anim.get("stride", 0.0)
	for name in BODY:
		var p: Array = pose.parts[name]
		var size: Vector3 = p[0] * (swell if name in ["torso", "chest"] else Vector3.ONE)
		var joint := Basis.IDENTITY
		var pivot := Vector3.ZERO
		if name == "tail":
			pivot = Vector3(0, -size.y / 2, 0)
			joint = Basis(Vector3.RIGHT, anim.get("wag", 0.0))
		elif stride_k > 0 and (name.begins_with("leg") or name.begins_with("foot")):
			# Diagonal pairs swing together, each leg from its top.
			pivot = Vector3(0, size.y / 2, 0)
			joint = Basis(Vector3.BACK, SWING * stride_k * sin(anim.gait + (0.0 if name in ["leg_l", "foot_r"] else PI)))
		out[name] = Transform3D(part_basis(p), p[1]) * Transform3D(joint, pivot) * Transform3D(Basis.IDENTITY, -pivot) * shaped(BODY[name][0], size)
	var turn: Vector3 = pose.turn + p_look
	var neck_joint := Transform3D(Basis(Vector3.UP, turn.y) * Basis(Vector3.BACK, turn.z) * Basis(Vector3.RIGHT, turn.x), pose.head + NECK)
	out["neck"] = neck_joint
	var head := neck_joint * Transform3D(Basis.IDENTITY, -NECK)
	var open: float = anim.get("eyes", 1.0)
	for name in HEAD:
		var h: Array = HEAD[name]
		var size: Vector3 = h[2]
		var t := Transform3D(Basis.IDENTITY, h[3])
		if name.begins_with("eye"):
			size.y *= maxf(open, 0.08)
		if name.begins_with("ear"):
			var side := 1.0 if name == "ear_l" else -1.0
			var base := Vector3(h[3].x, h[3].y - size.y / 2, h[3].z)
			var flick: float = anim.get("flick", 0.0) if side == anim.get("flick_ear", 0.0) else 0.0
			t = Transform3D(Basis(Vector3.BACK, anim.get("ears_back", 0.0)) * Basis(Vector3.RIGHT, side * flick), base) * Transform3D(Basis.IDENTITY, h[3] - base)
		out[name] = head * t * shaped(h[0], size)
	return out


static func shaped(shape: String, size: Vector3) -> Transform3D:
	var fix := Basis.from_scale(Vector3(1, 1, 1 / TORUS_THICKNESS)) * Basis(Vector3.RIGHT, PI / 2) if shape == "ring" else Basis.IDENTITY
	return Transform3D(Basis.from_scale(size) * fix, Vector3.ZERO)


static func bounds(pose: Dictionary, p_look := Vector3.ZERO) -> AABB:
	var l := layout(pose, p_look)
	var shapes := BODY.merged(HEAD)
	return shapes.keys().map(func(n: String) -> AABB: return l[n] * (FLAT_RING if shapes[n][0] == "ring" else UNIT)
			).reduce(func(a: AABB, b: AABB) -> AABB: return a.merge(b))


# Bounds over every head turn within k of the look limits.
static func swept(pose: Dictionary, k: float) -> AABB:
	var out := bounds(pose)
	for yaw in [-YAW, 0.0, YAW]:
		for pitch in [-PITCH_DOWN, PITCH_UP]:
			for roll in [-ROLL, ROLL]:
				out = out.merge(bounds(pose, k * Vector3(roll, yaw, pitch)))
	return out


static func pose_of(name: String) -> Dictionary:
	return POSES["stand" if name == "spin" else name]


# Where the resting bounds centre sits in the dog frame, on the floor.
static func centre_of(name: String) -> Vector3:
	if not centres.has(name):
		var c := bounds(pose_of(name)).get_center()
		centres[name] = Vector3(c.x, 0, c.z)
	return centres[name]


static func mix(a: Dictionary, b: Dictionary, t: float) -> Dictionary:
	var out := {"head": a.head.lerp(b.head, t), "turn": a.turn.lerp(b.turn, t), "parts": {}}
	for name in a.parts:
		var p: Array = a.parts[name]
		var q: Array = b.parts[name]
		out.parts[name] = [p[0].lerp(q[0], t), p[1].lerp(q[1], t), lerpf(p[2], q[2], t),
				lerpf(p[3] if p.size() > 3 else 0.0, q[3] if q.size() > 3 else 0.0, t), lerpf(p[4] if p.size() > 4 else 0.0, q[4] if q.size() > 4 else 0.0, t)]
	return out


# Look reach that keeps the posture inside the slot; -1 if it doesn't fit even with the head still.
func fit_reach(name: String) -> float:
	if name == "spin":
		var b := bounds(POSES.stand)
		var c := b.get_center()
		var r := 0.0
		for i in 8:
			var e := b.get_endpoint(i) - c
			r = maxf(r, Vector2(e.x, e.z).length())
		return 0.0 if 2 * r + MARGIN <= minf(slot.size.x, slot.size.z) and b.end.y <= slot.size.y else -1.0
	for k in REACHES:
		var b := swept(POSES[name], k)
		if b.size.x + MARGIN <= slot.size.x + 1e-6 and b.size.z + MARGIN <= slot.size.z + 1e-6 and b.end.y <= slot.size.y + 1e-6 and b.position.y >= -1e-6:
			return k
	return -1.0


func settle(p_slot: AABB, p_outer: float) -> void:
	slot = p_slot
	outer = p_outer
	for name in HOLD.keys() + ["bow", "spin"]:
		reach[name] = fit_reach(name)
	var name: String = to.get("pose", start) if where == "den" else start
	if reach[name] < 0 or not HOLD.has(name):
		name = start
	to = stance(name, "edge")
	from = to
	blend = 1.0
	plan = []
	path.clear()
	where = "den"
	hold = rng.randf_range(HOLD[name][0], HOLD[name][1]) * 0.5
	look = Vector3.ZERO
	stride = 0.0
	apply(pose_now(1.0), {})


# A posture at home in the slot, facing out of the den.
func stance(name: String, anchor: String) -> Dictionary:
	var k: float = maxf(reach.get(name, 0.0), 0.0)
	var b := swept(pose_of(name), k) if name != "spin" else bounds(POSES.stand)
	var c := Vector3(slot.get_center().x, slot.position.y, slot.get_center().z)
	if anchor == "edge":
		c.x = slot.position.x + MARGIN + b.size.x / 2
		c.z = slot.position.z + MARGIN + b.size.z / 2 if outer < 0 else slot.end.z - MARGIN - b.size.z / 2
	return {"pose": name, "c": c, "bc": Vector3(b.get_center().x, 0, b.get_center().z), "yaw": PI, "k": k}


# A posture anywhere, its resting bounds centre at c.
static func posed(name: String, c: Vector3, yaw: float, k := WALK_K) -> Dictionary:
	return {"pose": name, "c": c, "bc": centre_of(name), "yaw": yaw, "k": k}


func asleep() -> bool:
	return to.pose == "curl" and blend >= 1.0


func posture() -> String:
	return to.pose


func forward() -> Vector3:
	return Vector3(cos(to.yaw), 0, -sin(to.yaw))


# Out of the den, or about to be.
func outing() -> bool:
	return where != "den" or not path.is_empty() or plan.any(func(s: Dictionary) -> bool: return s.has("walk"))


# Back to the starting posture at home, still.
func rest() -> void:
	to = {}
	where = "den"
	settle(slot, outer)
	breath = 0.0
	wag = 0.0
	petting = -1


func advance(dt: float, world: Dictionary) -> void:
	if not path.is_empty():
		walk(dt, world)
		return
	if blend < 1.0:
		blend = minf(1.0, blend + dt / blend_time)
		if blend >= 1.0:
			to.erase("arc")
			to.yaw = wrapf(to.yaw, -PI, PI)
			from = to
		return
	if hold > 0:
		hold -= dt
		return
	if plan.is_empty():
		plan = choose(world)
	if plan.is_empty():
		hold = 2.0
		return
	begin(plan.pop_front(), world)


func begin(step: Dictionary, world: Dictionary) -> void:
	if step.has("where"):
		where = step.where
	if not step.has("walk"):
		go(step)
		return
	var floor_y: float = world.grid.y
	path = world.grid.path(Vector3(to.c.x, floor_y, to.c.z), step.walk, ROOM, avoid(world))
	path_hold = step.get("hold", 0.0)
	if path.size() < 2:
		path.clear()
		fails += 1
		plan = []
		hold = 2.0
		if fails >= STUCK and where != "den":
			settle(slot, outer)
		return
	fails = 0
	path.pop_front()
	from = posed("stand", to.c, to.yaw)
	to = from


func go(step: Dictionary) -> void:
	from = to
	var name: String = step.pose
	var yaw: float = step.get("yaw", from.yaw)
	if step.has("anchor"):
		to = stance(name, step.anchor)
		yaw = PI
	elif step.has("c"):
		to = posed(name, step.c, yaw, step.get("k", WALK_K))
	else:
		to = posed(name, from.c - Basis(Vector3.UP, from.yaw) * (from.bc - centre_of(name)), yaw, step.get("k", WALK_K))
	to.yaw = from.yaw + (TAU * (1.0 if rng.randf() < 0.5 else -1.0) if name == "spin" else wrapf(yaw - from.yaw, -PI, PI))
	if step.has("arc"):
		to.arc = step.arc
	blend = 0.0
	blend_time = step.time
	gait_dir = step.get("gait", 0.0)
	hold = step.hold if step.has("hold") else rng.randf_range(HOLD[name][0], HOLD[name][1])


# Trot along the path: turn toward the next way point, slowing to turn on the spot when it's far round.
func walk(dt: float, world: Dictionary) -> void:
	var c: Vector3 = to.c
	var target := path[0]
	var flat := Vector2(target.x - c.x, target.z - c.z)
	if flat.length() < 0.1 and path.size() > 1:
		path.pop_front()
		target = path[0]
		flat = Vector2(target.x - c.x, target.z - c.z)
	var err := wrapf(atan2(-flat.y, flat.x) - to.yaw, -PI, PI) if flat.length() > 0.01 else 0.0
	var yaw: float = to.yaw + clampf(err, -TURN_SPEED * dt, TURN_SPEED * dt)
	var speed := WALK_SPEED * pow(maxf(cos(err), 0.0), 2)
	var ahead := Vector3(cos(yaw), 0, -sin(yaw))
	var feet: Variant = world.get("feet")
	var nose := Vector2(c.x + ahead.x * 0.3 - feet.x, c.z + ahead.z * 0.3 - feet.z) if feet != null else Vector2.INF
	if nose.length() < FEET and nose.length() < Vector2(c.x - feet.x, c.z - feet.z).length():
		speed = 0.0
		waited += dt
		if waited > 3.0:
			waited = 0.0
			var goal: Vector3 = path[-1]
			var far := path.size() > 1 or flat.length() > 0.3
			path.clear()
			hold = path_hold
			# Close enough to stop here; otherwise find a way round the wearer.
			if far:
				plan.push_front({"walk": goal, "hold": path_hold})
			return
	var moved := minf(speed * dt, flat.length())
	c += ahead * moved
	gait += moved / STRIDE * TAU + (TURN_SPEED * dt / 3.0 if absf(err) > 0.3 else 0.0)
	stride = move_toward(stride, 1.0, dt * 4.0)
	to = posed("stand", c, yaw)
	from = to
	if path.size() == 1 and flat.length() - moved < 0.03:
		path.clear()
		hold = path_hold


func avoid(world: Dictionary) -> Array:
	var out: Array = world.get("others", []).duplicate()
	var feet: Variant = world.get("feet")
	if feet != null:
		out.append(AABB(feet - Vector3(FEET, 0, FEET), Vector3(2 * FEET, 1, 2 * FEET)))
	return out


func home_c(name: String) -> Vector3:
	return stance(name, "edge").c


# What to do next, as a list of steps.
func choose(world: Dictionary) -> Array:
	var grid: Variant = world.get("grid")
	var may_leave: bool = grid != null and world.get("out", self) in [null, self] and reach.get("stand", -1.0) >= 0
	match where:
		"den":
			var options: Array = NEXT[to.pose].filter(func(seq: Array) -> bool: return seq.all(func(s: Array) -> bool: return reach[s[0]] >= 0)
					).map(func(seq: Array) -> Array: return seq.map(func(s: Array) -> Dictionary: return {"pose": s[0], "anchor": "centre" if s[0] == "spin" else s[1], "time": s[2]}.merged({"hold": s[3]} if s.size() > 3 else {})))
			if may_leave and to.pose != "curl":
				var leave := [{"pose": "stand", "anchor": "edge", "time": 1.0, "hold": 0.3}]
				var roam := roam_plan(world)
				if not roam.is_empty():
					options.append(leave + roam)
					options.append(leave + roam)
				if bed_ok(world):
					options.append(leave + bed_plan(world))
			return options[rng.randi() % options.size()] if not options.is_empty() else []
		"floor":
			var r := rng.randf()
			if r < 0.3:
				var roam := roam_plan(world)
				if not roam.is_empty():
					return roam
			if r < 0.55 and bed_ok(world):
				return bed_plan(world)
			return home_plan(world)
		"bed":
			if to.pose != "stand" and rng.randf() < 0.45:
				return down_plan(world)
			var choices: Array = ["curl", "curl", "lie", "sit"].filter(func(n: String) -> bool: return n != to.pose)
			return [{"pose": choices[rng.randi() % choices.size()], "time": 1.6}]
	return []


func roam_plan(world: Dictionary) -> Array:
	var cells: Array = world.grid.free_cells(LINGER_ROOM, avoid(world))
	if cells.is_empty():
		return []
	var goal: Vector3 = world.grid.point(cells[rng.randi() % cells.size()])
	var linger: String = ["stand", "sit", "sit", "lie"][rng.randi() % 4]
	return [{"walk": goal, "hold": 0.5, "where": "floor"}, {"pose": linger, "time": 1.2, "hold": rng.randf_range(6.0, 25.0)}]


func home_plan(world: Dictionary) -> Array:
	# Turned round out here, then backed in: the nearest spot straight out from the slot with room to turn.
	var porch := Vector3(slot.position.x - PORCH, world.grid.y, home_c("stand").z)
	for i in 10:
		var p := porch - Vector3(0.05 * i, 0, 0)
		if world.grid.clearance(p) >= LINGER_ROOM:
			porch = p
			break
	var back_in: float = (home_c("stand").x - porch.x) / 0.35 + 0.4
	var settle_in: String = "curl" if reach.get("curl", -1.0) >= 0 and rng.randf() < 0.5 else start
	return [
		{"pose": "stand", "time": 0.6, "hold": 0.1},
		{"walk": porch, "hold": 0.2},
		{"pose": "stand", "c": porch, "yaw": PI, "time": 1.2, "gait": 1.0, "hold": 0.1},
		{"pose": "stand", "anchor": "edge", "time": back_in, "gait": -1.0, "hold": 0.3, "where": "den"},
		{"pose": settle_in, "anchor": "edge", "time": 1.6},
	]


func bed_ok(world: Dictionary) -> bool:
	var bed: Dictionary = world.get("bed", {})
	if bed.is_empty() or bed.top - world.grid.y > JUMP_MAX or bed.headroom < JUMP_HEADROOM:
		return false
	if bed.rear - bed.front < 2 * BED_EDGE + 0.1 or bed.half < BED_EDGE + 0.05:
		return false
	return takeoff(world, home_c("stand").z) != null and bed_spot(world) != null


# A spot on the floor in front of the bed to turn and jump from, as near as can be to z; null if there is none.
func takeoff(world: Dictionary, z: float) -> Variant:
	var bed: Dictionary = world.bed
	var best: Variant = null
	for run in [RUN_UP, RUN_UP - 0.1, RUN_UP + 0.1]:
		var lim: float = bed.half - BED_EDGE
		var zz := -lim
		while zz <= lim:
			var p := Vector3(bed.front - run, world.grid.y, zz)
			if world.grid.clearance(p) >= LINGER_ROOM and (best == null or absf(zz - z) < absf(best.z - z)):
				best = p
			zz += 0.05
		if best != null:
			return best
	return null


# Somewhere on the mattress with room to stand up; null if every try is under something low.
func bed_spot(world: Dictionary) -> Variant:
	var bed: Dictionary = world.bed
	for i in 12:
		var p := Vector3(rng.randf_range(bed.front + BED_EDGE, bed.rear - BED_EDGE), bed.top, rng.randf_range(-bed.half + BED_EDGE, bed.half - BED_EDGE))
		if not bed.low.any(func(b: AABB) -> bool: return p.x > b.position.x - 0.25 and p.x < b.end.x + 0.25 and p.z > b.position.z - 0.25 and p.z < b.end.z + 0.25):
			return p
	return null


func bed_plan(world: Dictionary) -> Array:
	var bed: Dictionary = world.bed
	var off: Vector3 = takeoff(world, to.c.z if where == "floor" else home_c("stand").z)
	perch_z = off.z
	var land := Vector3(bed.front + LAND, bed.top, off.z)
	var spot: Vector3 = bed_spot(world)
	var settle_on: String = ["curl", "curl", "lie"][rng.randi() % 3]
	return [
		{"walk": off, "hold": 0.2, "where": "floor"},
		{"pose": "stand", "c": off, "yaw": 0.0, "time": 1.0, "gait": 1.0, "hold": 0.2},
		{"pose": "crouch", "c": off, "yaw": 0.0, "time": 0.35, "hold": 0.15, "k": 0.0},
		{"pose": "stand", "c": land, "yaw": 0.0, "time": FLIGHT, "arc": ARC, "hold": 0.0, "k": 0.0, "where": "bed"},
		{"pose": "crouch", "c": land, "yaw": 0.0, "time": 0.15, "hold": 0.05, "k": 0.0},
		{"pose": "stand", "time": 0.3, "hold": 0.3},
		{"pose": "stand", "c": spot, "yaw": rng.randf_range(-PI, PI), "time": 1.6, "gait": 1.0, "hold": 0.3},
		{"pose": settle_on, "time": 1.8},
	]


func down_plan(world: Dictionary) -> Array:
	var bed: Dictionary = world.bed
	var edge := Vector3(bed.front + LAND, bed.top, perch_z)
	var found: Variant = takeoff(world, perch_z)
	var off: Vector3 = found if found != null else Vector3(bed.front - RUN_UP, world.grid.y, perch_z)
	return [
		{"pose": "stand", "time": 1.0, "hold": 0.3},
		{"pose": "stand", "c": edge, "yaw": PI, "time": 1.6, "gait": 1.0, "hold": 0.3},
		{"pose": "crouch", "c": edge, "yaw": PI, "time": 0.35, "hold": 0.15, "k": 0.0},
		{"pose": "stand", "c": off, "yaw": PI, "time": FLIGHT, "arc": ARC * 0.5, "hold": 0.0, "k": 0.0, "where": "floor"},
		{"pose": "crouch", "c": off, "yaw": PI, "time": 0.15, "hold": 0.05, "k": 0.0},
	] + home_plan(world)


# Do something now (the page's dog buttons): a posture at home, or an outing.
func order(what: String, world: Dictionary) -> bool:
	var steps := []
	match what:
		"roam":
			steps = roam_plan(world) if world.get("grid") != null else []
			if where == "den" and not steps.is_empty():
				steps.push_front({"pose": "stand", "anchor": "edge", "time": 1.0, "hold": 0.3})
		"bed":
			steps = bed_plan(world) if world.get("grid") != null and bed_ok(world) and where != "bed" else []
			if where == "den" and not steps.is_empty():
				steps.push_front({"pose": "stand", "anchor": "edge", "time": 1.0, "hold": 0.3})
		"home":
			steps = home_plan(world) if where == "floor" and world.get("grid") != null else (down_plan(world) if where == "bed" else [])
		_:
			if not POSES.has(what):
				return false
			steps = [{"pose": what, "anchor": "edge", "time": 1.4}] if where == "den" else [{"pose": what, "time": 1.4}]
			if where == "den" and reach.get(what, -1.0) < 0:
				return false
	if steps.is_empty():
		return false
	path.clear()
	plan = steps
	hold = 0.0
	blend = 1.0
	from = to
	return true


func pose_now(t: float) -> Dictionary:
	var e := smoothstep(0.0, 1.0, t)
	var pose := mix(pose_of(from.pose), pose_of(to.pose), e)
	var arc: float = to.get("arc", 0.0)
	# A jump flies at an even pace on a parabola.
	var m := t if arc > 0 else e
	var c: Vector3 = from.c.lerp(to.c, m) + Vector3(0, 4 * arc * t * (1 - t), 0)
	var bc: Vector3 = from.bc.lerp(to.bc, e)
	var basis := Basis(Vector3.UP, lerpf(from.yaw, to.yaw, e))
	transform = Transform3D(basis, c - basis * bc)
	return pose


func limits() -> Vector3:
	var spinning: bool = to.pose == "spin" or from.pose == "spin"
	return Vector3(ROLL, YAW, PITCH_UP) * (0.0 if spinning or asleep() else minf(from.k, to.k))


# One frame. Senses in the parent's frame: {"eye": head position, "gaze": head forward, "hands": [palm positions]}.
# world: {"grid", "bed", "feet", "others", "out"} from Dogs. Returns haptic pulses as [hand index, amplitude, seconds].
func step(dt: float, senses: Dictionary, world := {}) -> Array:
	time += dt
	var pulses := []
	advance(dt, world)
	if path.is_empty():
		var gaiting := blend < 1.0 and gait_dir != 0.0
		stride = move_toward(stride, 1.0 if gaiting else 0.0, dt * 4.0)
		if gaiting:
			gait += gait_dir * dt * WALK_SPEED * 0.6 / STRIDE * TAU
	var pose := pose_now(blend)
	transform.origin.y += BOB * stride * absf(sin(gait))
	var inv := transform.affine_inverse()
	var joint: Vector3 = pose.head + NECK
	var eye: Vector3 = inv * senses.eye
	var hands: Array = senses.hands.map(func(h: Vector3) -> Vector3: return inv * h)
	var back: Vector3 = pose.parts.torso[1] + Vector3(0, pose.parts.torso[0].y / 2, 0)
	var nearest := -1
	var near_d := INF
	for i in hands.size():
		var d: float = minf(hands[i].distance_to(pose.head), hands[i].distance_to(back))
		if d < near_d:
			near_d = d
			nearest = i
	var was := petting
	petting = nearest if near_d < PET and to.pose != "spin" and not to.has("arc") else -1
	if petting >= 0:
		if was != petting:
			pulses.append([petting, 0.12, 0.03])
			stroke = 0.0
		else:
			stroke += hands[petting].distance_to(pet_at)
		pet_at = hands[petting]
		if stroke > 0.06:
			stroke = 0.0
			pulses.append([petting, 0.05, 0.015])
		if asleep():
			plan = []
			go({"pose": "lie", "anchor": "edge", "time": 1.6} if where == "den" else {"pose": "lie", "time": 1.6})
	var awake := not asleep()
	var to_eye := eye - joint
	var eye_yaw := atan2(-to_eye.z, to_eye.x)
	var sees_dan := to_eye.length() < SEE and absf(eye_yaw) < VIEW
	watch_left -= dt
	away_left -= dt
	if sees_dan and watch_left <= 0 and away_left <= 0:
		if rng.randf() < 0.5:
			away_left = rng.randf_range(1.5, 4.0)
		watch_left = rng.randf_range(4.0, 12.0)
	idle_left -= dt
	if idle_left <= 0:
		idle = Vector3(0, rng.randf_range(-0.8, 0.8) * YAW, rng.randf_range(-0.25, 0.15))
		idle_left = rng.randf_range(2.0, 7.0)
	var want := idle
	var attending := true
	if petting >= 0:
		want = aim(hands[petting] - joint, pose.turn)
		want.x = ROLL * signf(hands[petting].z - joint.z)
	elif near_d < HAND_LOOK:
		want = aim(hands[nearest] - joint, pose.turn)
	elif sees_dan and away_left <= 0:
		want = aim(to_eye, pose.turn)
	else:
		attending = false
	want += Vector3(0, 0.06 * sin(0.31 * time + sway[0]) + 0.03 * sin(0.83 * time + sway[1]), 0.04 * sin(0.47 * time + sway[2]))
	var lim := limits()
	var clamp_look := func(v: Vector3) -> Vector3:
		return Vector3(clampf(v.x, -lim.x, lim.x), clampf(v.y, -lim.y, lim.y), clampf(v.z, -PITCH_DOWN / PITCH_UP * lim.z, lim.z))
	look = clamp_look.call(look.lerp(clamp_look.call(want), 1.0 - exp(-TURN_RATE * dt)))
	var gazed: bool = senses.gaze.dot((transform * pose.head - senses.eye).normalized()) > GAZED and to_eye.length() < SEE
	var wants_wag := awake and (petting >= 0 or near_d < HAND_WAG or gazed)
	wag = move_toward(wag, 1.0 if wants_wag else 0.0, dt * 1.5)
	wag_phase += dt * TAU * WAG_HZ
	var b: Array = BREATH.asleep if asleep() else BREATH.awake
	breath_phase += dt * TAU * b[0]
	breath = b[1] * sin(breath_phase)
	blink_left -= dt
	if blink_left < -BLINK_TIME:
		blink_left = rng.randf_range(BLINK[0], BLINK[1])
	flick_left -= dt
	if flick_left < -0.3:
		flick_left = rng.randf_range(4.0, 12.0)
		flick_ear = 1.0 if rng.randf() < 0.5 else -1.0
	var drowsy: bool = to.pose in ["lie", "curl"] and not attending
	eyes = 0.0 if asleep() else (0.08 if blink_left < 0 else (0.35 if petting >= 0 else (DROWSY if drowsy else 1.0)))
	apply(pose, {
		"breath": breath, "wag": WAG * wag * sin(wag_phase), "eyes": eyes, "ears_back": -0.35 if asleep() else 0.0,
		"flick": 0.6 * sin(PI * -flick_left / 0.3) if flick_left < 0 and awake else 0.0, "flick_ear": flick_ear,
		"gait": gait, "stride": stride,
	})
	return pulses


# Look angles (roll, yaw, pitch) toward a dog-frame offset from the neck, relative to the posture's resting turn.
static func aim(v: Vector3, turn: Vector3) -> Vector3:
	return Vector3(0, wrapf(atan2(-v.z, v.x) - turn.y, -PI, PI), atan2(v.y, Vector2(v.x, v.z).length()) - turn.z)


func apply(pose: Dictionary, anim: Dictionary) -> void:
	var l := layout(pose, look, anim)
	neck.transform = l.neck
	var to_neck: Transform3D = l.neck.affine_inverse()
	for name in BODY:
		parts[name].transform = l[name]
	for name in HEAD:
		parts[name].transform = to_neck * l[name]


static func unit_mesh(shape: String) -> Mesh:
	match shape:
		"ball":
			var s := SphereMesh.new()
			s.radius = 0.5
			s.height = 1.0
			s.radial_segments = 10
			s.rings = 5
			return s
		"cone":
			var c := CylinderMesh.new()
			c.top_radius = 0.0
			c.bottom_radius = 0.5
			c.height = 1.0
			c.radial_segments = 3
			return c
		"ring":
			var t := TorusMesh.new()
			t.inner_radius = 0.5 - TORUS_THICKNESS
			t.outer_radius = 0.5
			t.rings = 12
			t.ring_segments = 6
			return t
	var b := BoxMesh.new()
	b.size = Vector3.ONE
	return b
