class_name SoarPilot
extends RefCounted

# The rider's body as the bird's controls: both arms -> wing shapes (SoarWingMap.measure, then normalised to the
# rider's calibrated ranges), head pitch and yaw -> tail. All poses in the room (tracking) frame. Shapes are smoothed
# with time constant `smoothing` (real seconds) before the flight model sees them.
# Arm tilt (one arm up, the other down, like an aeroplane banking) also twists the raised wing up and the lowered one
# down by `tilt_roll` of the tilt: on its own a tilted wing barely rolls the bird, and tilting is what people do.

const SAVE := "user://soar_calib.json"
const SHAPE_KEYS := ["span", "sweep", "dihedral", "twist"]
const LEAN_LAUNCH_M := 0.12
const SPREAD_LAUNCH := 0.8
# Glancing at the instruments or around the view must not steer.
const HEAD_DEADZONE := 0.3
# From the eyes to the neck's pivot, in the head's frame.
const NECK := Vector3(0.0, -0.1, 0.08)
const FACE_SPAN_M := 0.6
# Arms out enough to fly an airborne start: a relaxed hold, well short of the recorded full spread, and near level.
const SPREAD_TO_FLY := 0.5
const LEVEL_TO_FLY := 0.25
const HOLD_EXT := 0.6
const HOLD_MET := 2.5

var body := {}
var hold := "forward"
var min_span := 0.35
var tilt_roll := 0.2
# The highest twist the wings may take (the tutorial lowers it to keep a stall margin).
var twist_cap := INF
var smoothing := 0.08
var tail_pitch_gain := 0.0
var tail_yaw_gain := 0.0
# Which way the rider faces, where the head is in the glide pose, and per side the ranges (SoarWingMap.normalise).
var cal := {"yaw": 0.0, "head": Vector3(0.0, 1.6, 0.0), "saved": false}
var raw := {}
var shapes := {"left": SoarFlight.neutral(), "right": SoarFlight.neutral()}
var tail := {"pitch": 0.0, "twist": 0.0}
var head_rel := Vector3.ZERO


func _init() -> void:
	var saved: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE)) if FileAccess.file_exists(SAVE) else null
	if saved is Dictionary:
		cal = {"yaw": saved.yaw, "head": Vector3(saved.head[0], saved.head[1], saved.head[2]), "left": saved.left,
				"right": saved.right, "saved": true}


func ranges(side: String) -> Dictionary:
	return cal[side] if cal.has(side) else SoarWingMap.default_side(body)


static func yaw_of(b: Basis) -> float:
	var f := -b.z
	return atan2(-f.x, -f.z)


func measure(head: Transform3D, left: Transform3D, right: Transform3D) -> Dictionary:
	var at := steady(head)
	return {"left": SoarWingMap.measure(at, left, -1, cal.yaw, body, hold),
			"right": SoarWingMap.measure(at, right, 1, cal.yaw, body, hold)}


# Where the eyes would be looking level and ahead: the headset swings ~10 cm about the neck when the rider looks down
# at an arm or turns to the ghost, and the shoulders (measured from the head) must not swing with it.
func steady(head: Transform3D) -> Vector3:
	return head.origin + head.basis * NECK - Basis(Vector3.UP, cal.yaw) * NECK


# One tick of the wing set-up. While the arms are spread, the rider's facing is taken square to the line between the
# hands, not from the headset, which may be looking anywhere when the set-up starts.
func calibrate(c: SoarCalibration, head: Transform3D, left: Transform3D, right: Transform3D, dt: float) -> void:
	var across := (right.origin - left.origin) * Vector3(1.0, 0.0, 1.0)
	if c.current().get("id", "") == "spread" and across.length() > FACE_SPAN_M:
		var ahead := Vector3.UP.cross(across.normalized())
		cal.yaw = atan2(-ahead.x, -ahead.z)
		cal.head = head.origin
	c.feed(measure(head, left, right), {"left": left.origin, "right": right.origin}, dt)


# Reads the poses; dt in real seconds. Returns the smoothed shapes.
func read(head: Transform3D, left: Transform3D, right: Transform3D, dt: float) -> Dictionary:
	var k := 1.0 if smoothing <= 0.0 else 1.0 - exp(-dt / smoothing)
	var measured := measure(head, left, right)
	for side in ["left", "right"]:
		raw[side] = SoarWingMap.normalise(measured[side], ranges(side), min_span)
	var tilt: float = 0.5 * (raw.right.dihedral - raw.left.dihedral) * tilt_roll
	raw.right.twist += tilt
	raw.left.twist -= tilt
	for side in ["left", "right"]:
		raw[side].twist = minf(raw[side].twist, twist_cap)
		for key in SHAPE_KEYS:
			shapes[side][key] = lerpf(shapes[side][key], raw[side][key], k)
	var rider := Basis(Vector3.UP, cal.yaw)
	head_rel = rider.inverse() * (head.origin - cal.head)
	var look := rider.inverse() * -head.basis.z
	var down := -asin(clampf(look.y, -1.0, 1.0))
	var turn := atan2(-look.x, -look.z)
	tail.pitch = lerpf(tail.pitch, beyond(down) * tail_pitch_gain, k)
	tail.twist = lerpf(tail.twist, beyond(turn) * tail_yaw_gain, k)
	return shapes


static func beyond(angle: float) -> float:
	return signf(angle) * maxf(absf(angle) - HEAD_DEADZONE, 0.0)


# Arms spread and a lean forward (or a jump off the ledge) launches.
func wants_launch() -> bool:
	return raw.size() == 2 and raw.left.ext > SPREAD_LAUNCH and raw.right.ext > SPREAD_LAUNCH and -head_rel.z > LEAN_LAUNCH_M


# The rider faces the bird's forward with the head where it is now.
func face(head: Transform3D) -> void:
	cal.yaw = yaw_of(head.basis)
	cal.head = head.origin


# raw: normalised arms per side (read() fills `raw`).
static func arms_out(arms: Dictionary) -> bool:
	return arms.has("left") and ["left", "right"].all(func(s: String) -> bool:
			return arms[s].ext > SPREAD_TO_FLY and absf(arms[s].dihedral) < LEVEL_TO_FLY)


# MET for the workout log. Arms held out as wings are a posture hold the motion model can't see (Compendium 2011 has no
# arm-abduction hold; hatha yoga is 2.5, and under 3 a still glide stays light); motion_met already counts flaps.
static func effort(arms: Dictionary, motion_met: float) -> float:
	var held: bool = arms.has("left") and arms.left.ext > HOLD_EXT and arms.right.ext > HOLD_EXT
	return maxf(motion_met, HOLD_MET) if held else motion_met


# What a session opens with: "setup", "tutorial" or "fly".
static func opening(calibrated: bool, tutorial_done: bool) -> String:
	if not calibrated:
		return "setup"
	return "fly" if tutorial_done else "tutorial"


# A finished calibration: facing and head from its spread pose, ranges per side.
func adopt(c: SoarCalibration) -> void:
	var r := c.ranges(body)
	cal.left = r.left
	cal.right = r.right
	cal.saved = true
	FileAccess.open(SAVE, FileAccess.WRITE).store_string(JSON.stringify({"yaw": cal.yaw,
			"head": [cal.head.x, cal.head.y, cal.head.z], "left": cal.left, "right": cal.right}))
