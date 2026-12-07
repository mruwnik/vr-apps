class_name Body
extends Node3D

# Arms from the shoulders to the hands: shoulders hang below and behind the head and turn with its smoothed yaw (not its
# pitch or roll); each arm is a two-bone analytic IK with the elbow toward down, out and a little back. Measurements
# come from a T-pose and are the wearer's, kept in user://body.json for every app. Lives in the play space (XROrigin3D),
# so everything here is in tracking coordinates. Purely visual: no collision, no input.

const SCHEMA := [
	{"key": "body", "type": "bool", "default": false, "label": "arms"},
	{"key": "shoulder_drop", "type": "float", "min": 0.1, "max": 0.45, "step": 0.01, "default": 0.25, "label": "eyes to shoulders", "unit": "m"},
	{"key": "shoulder_width", "type": "float", "min": 0.2, "max": 0.6, "step": 0.01, "default": 0.4, "label": "shoulder width", "unit": "m"},
	{"key": "upper_arm", "type": "float", "min": 0.15, "max": 0.5, "step": 0.01, "default": 0.31, "label": "upper arm", "unit": "m"},
	{"key": "forearm", "type": "float", "min": 0.15, "max": 0.5, "step": 0.01, "default": 0.26, "label": "forearm (to the wrist)", "unit": "m"},
	{"key": "weight_kg", "type": "float", "min": 30, "max": 200, "step": 1, "default": 75, "label": "body weight (for workout kcal)", "unit": "kg"},
]
# Shoulder joints sit behind the eyes; joint-to-joint width and upper arm share from adult proportions (span ~ stature).
const BACK := 0.07
const SHOULDER_SHARE := 0.26
const UPPER_SHARE := 0.55
# The wrist, in the wand's aim frame: just behind hands.gd's palm.
const WRIST := Hands.PALM_OFFSET + Vector3(0, 0, 0.05)
const YAW_RATE := 6.0
const COUNTDOWN := 3.0
const HOLD := 3.0
const SLEEVE := Color(0.32, 0.36, 0.42)
# The wands are told apart by where they are across the body: this far apart, and this far below the eyes.
const SPREAD := 0.3
const LOW := 0.2

# The wands changed hands (see holding_swapped).
signal regrip

var rig: Node3D
var settings := Settings.new(SCHEMA, "user://body.json")
var yaw := 0.0
var arms := {}
var calibrating := ""
var clock := 0.0
var samples := []
var prompt := Label3D.new()
# An arm whose bone passes nearer the eyes than FADE_FAR fades, and is gone by FADE_NEAR: up close a capsule fills the
# view (a paddle's recovery stroke, a hand raised to the visor).
const FADE_NEAR := 0.12
const FADE_FAR := 0.28
# Set by /body/pose: the wands count as tracked without a headset.
var posed := false
# True while the wand the runtime calls left is in the right hand. Wands are identical, so a wearer may hold either in
# either hand; apps ask wand(side) for the one in a hand.
var swapped := false
# side -> a node an app's hand model puts at its wrist (archery: the bow fist and the string hand); else the wand's.
var wrists := {}


func _init(p_rig: Node3D) -> void:
	rig = p_rig
	for side in ["left", "right"]:
		arms[side] = {"upper": bone(0.045, SLEEVE), "lower": bone(0.034, Hands.SKIN)}
	prompt.font_size = 64
	prompt.pixel_size = 0.0015
	prompt.outline_size = 12
	prompt.no_depth_test = true
	prompt.visible = false
	add_child(prompt)
	settings.changed.connect(apply)
	apply()


func bone(radius: float, colour: Color) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var c := CapsuleMesh.new()
	c.radius = radius
	var mat := StandardMaterial3D.new()
	mat.albedo_color = colour
	mat.roughness = 0.8
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
	c.material = mat
	m.mesh = c
	add_child(m)
	return m


# The wrist is always clamped into reach, so the bones keep their lengths and the capsules are only rebuilt here.
func apply() -> void:
	visible = settings.values.body or calibrating != ""
	for arm in arms.values():
		arm.upper.mesh.height = settings.values.upper_arm + 2 * arm.upper.mesh.radius
		arm.lower.mesh.height = settings.values.forearm + 2 * arm.lower.mesh.radius


# --- maths ---

# Where the shoulders are for a head at `head` facing `p_yaw` (radians about +Y, 0 = -Z): [left, right].
static func shoulders(head: Vector3, p_yaw: float, drop: float, width: float) -> Array:
	var forward := Vector3(-sin(p_yaw), 0, -cos(p_yaw))
	var right := forward.cross(Vector3.UP)
	var centre := head + Vector3.DOWN * drop - forward * BACK
	return [centre - right * width / 2, centre + right * width / 2]


# The wrist the arm can actually reach toward `wrist`.
static func reach(shoulder: Vector3, wrist: Vector3, upper: float, lower: float) -> Vector3:
	var d := wrist - shoulder
	var dir := d.normalized() if d.length() > 1e-6 else Vector3.DOWN
	return shoulder + dir * clampf(d.length(), absf(upper - lower), upper + lower)


# Two-bone IK: the elbow for a reachable wrist, bent toward `hint`.
static func elbow(shoulder: Vector3, wrist: Vector3, upper: float, lower: float, hint: Vector3) -> Vector3:
	var to := wrist - shoulder
	var d := clampf(to.length(), 1e-6, upper + lower)
	var dir := to / d if to.length() > 1e-6 else Vector3.DOWN
	var a := (upper * upper - lower * lower + d * d) / (2 * d)
	var h := sqrt(maxf(upper * upper - a * a, 0))
	var pole := hint - dir * hint.dot(dir)
	if pole.length() < 1e-6:
		pole = dir.cross(Vector3.RIGHT if absf(dir.x) < 0.9 else Vector3.FORWARD)
	return shoulder + dir * a + pole.normalized() * h


# Measurements from T-pose samples [{head, left, right}] (wrist positions).
static func measure(p_samples: Array) -> Dictionary:
	var n := float(p_samples.size())
	var head: Vector3 = p_samples.reduce(func(s: Vector3, x: Dictionary) -> Vector3: return s + x.head, Vector3.ZERO) / n
	var left: Vector3 = p_samples.reduce(func(s: Vector3, x: Dictionary) -> Vector3: return s + x.left, Vector3.ZERO) / n
	var right: Vector3 = p_samples.reduce(func(s: Vector3, x: Dictionary) -> Vector3: return s + x.right, Vector3.ZERO) / n
	var span := left.distance_to(right)
	var width := SHOULDER_SHARE * span
	var arm := (span - width) / 2
	return {"shoulder_drop": head.y - (left.y + right.y) / 2, "shoulder_width": width,
			"upper_arm": arm * UPPER_SHARE, "forearm": arm * (1 - UPPER_SHARE)}


# Whether the left-named wand is in the right hand, for a head facing `p_yaw`. Decided only with the wands clearly
# apart across the body and low (arms down or out); kept otherwise, as when a bow is drawn or hands meet.
static func holding_swapped(head: Vector3, p_yaw: float, left_wand: Vector3, right_wand: Vector3, was: bool) -> bool:
	var across := (right_wand - left_wand).dot(Vector3(cos(p_yaw), 0, -sin(p_yaw)))
	if absf(across) < SPREAD or maxf(left_wand.y, right_wand.y) > head.y - LOW:
		return was
	return across < 0.0


func wand(side: String) -> XRController3D:
	return rig.left if (side == "left") != swapped else rig.right


# --- per frame ---

func wrist(hand: XRController3D) -> Vector3:
	return hand.transform * WRIST


func wrist_of(side: String) -> Vector3:
	var at: Variant = wrists.get(side)
	return to_local(at.global_position) if is_instance_valid(at) and at.is_inside_tree() else wrist(wand(side))


func _process(delta: float) -> void:
	if calibrating != "":
		calibrate_step(delta)
	var head: Transform3D = rig.camera.transform
	var fwd := -head.basis.z
	var target := atan2(-fwd.x, -fwd.z)
	yaw = lerp_angle(yaw, target, 1.0 - exp(-YAW_RATE * delta))
	if posed or (rig.tracking(rig.left) and rig.tracking(rig.right)):
		var now := holding_swapped(head.origin, yaw, wrist(rig.left), wrist(rig.right), swapped)
		if now != swapped:
			swapped = now
			regrip.emit()
	if not visible:
		return
	var v: Dictionary = settings.values
	var s := shoulders(head.origin, yaw, v.shoulder_drop, v.shoulder_width)
	var forward := Vector3(-sin(yaw), 0, -cos(yaw))
	var right := forward.cross(Vector3.UP)
	for i in 2:
		var side: String = ["left", "right"][i]
		var hand := wand(side)
		var arm: Dictionary = arms[side]
		var on: bool = posed or rig.tracking(hand)
		arm.upper.visible = on
		arm.lower.visible = on
		if not on:
			continue
		var out := right * (-1.0 if side == "left" else 1.0)
		var w := reach(s[i], wrist_of(side), v.upper_arm, v.forearm)
		var e := elbow(s[i], w, v.upper_arm, v.forearm, Vector3.DOWN + out * 0.6 - forward * 0.3)
		span(arm.upper, s[i], e)
		span(arm.lower, e, w)
		for b: Array in [[arm.upper, s[i], e], [arm.lower, e, w]]:
			var a := fade(head.origin, b[1], b[2])
			b[0].visible = a > 0.0
			b[0].mesh.material.albedo_color.a = a


# 0 (hidden) to 1 (solid) by how near the bone from a to b passes the eye.
static func fade(eye: Vector3, a: Vector3, b: Vector3) -> float:
	var d := eye.distance_to(Geometry3D.get_closest_point_to_segment(eye, a, b))
	return clampf((d - FADE_NEAR) / (FADE_FAR - FADE_NEAR), 0.0, 1.0)


# Lays a capsule (its axis is Y) from a to b.
static func span(m: MeshInstance3D, a: Vector3, b: Vector3) -> void:
	var y := (b - a).normalized()
	var x := y.cross(Vector3.FORWARD if absf(y.z) < 0.9 else Vector3.RIGHT).normalized()
	m.transform = Transform3D(Basis(x, y, x.cross(y)), (a + b) / 2)


# --- T-pose calibration: a countdown in front of the head, then HOLD seconds of samples ---

func calibrate() -> void:
	calibrating = "countdown"
	clock = 0.0
	samples = []
	visible = true


func calibrate_step(delta: float) -> void:
	clock += delta
	var head: Transform3D = rig.camera.transform
	var fwd := -head.basis.z
	fwd.y = 0
	prompt.visible = true
	prompt.transform = Transform3D(Basis.looking_at(-fwd.normalized() if fwd.length() > 0.01 else Vector3.BACK), head.origin + fwd.normalized() * 1.2)
	if calibrating == "countdown":
		prompt.text = "arms out to the sides, level\nT-pose in %d" % ceili(COUNTDOWN - clock)
		if clock >= COUNTDOWN:
			calibrating = "hold"
			clock = 0.0
		return
	prompt.text = "hold still %d" % ceili(HOLD - clock)
	samples.append({"head": head.origin, "left": wrist(rig.left), "right": wrist(rig.right)})
	if clock < HOLD:
		return
	calibrating = ""
	prompt.visible = false
	settings.change(measure(samples).merged({"body": true}))


func describe() -> Dictionary:
	return settings.describe().merged({"calibrating": calibrating})


# /body: settings and calibration phase, ?key=value changes; /body/calibrate starts a T-pose capture;
# /body/pose?head=x,y,z&left=x,y,z&right=x,y,z places the head and wands (tracking space) for headless checks.
func add_routes(http: Node) -> void:
	http.route("/body", func(q: Dictionary) -> Dictionary:
		if not q.is_empty():
			settings.change(q)
		return describe())
	http.route("/body/calibrate", func(_q: Dictionary) -> Dictionary:
		calibrate()
		return describe())
	http.route("/body/pose", func(q: Dictionary) -> Dictionary:
		posed = true
		for k in q:
			var node: Node3D = {"head": rig.camera, "left": rig.left, "right": rig.right}.get(k)
			var xyz: PackedFloat64Array = q[k].split_floats(",")
			if node and xyz.size() == 3:
				node.position = Vector3(xyz[0], xyz[1], xyz[2])
		return describe())
