class_name PadSim
extends RefCounted
# Geometry and judging of pad work, in the player's frame: offsets from the stance eye (the head where the round
# started), x right, y up, -z forward. Same numbers as tools/padflow.py. Maps are orthodox (left hand leads); a
# southpaw plays them mirrored (hand_for, target_for).

# Name: [hand, kind], orthodox.
const PUNCHES := {"jab": ["l", "straight"], "cross": ["r", "straight"], "lead_hook": ["l", "hook"],
		"rear_hook": ["r", "hook"], "lead_upper": ["l", "upper"], "rear_upper": ["r", "upper"]}
const TARGETS := {"jab": Vector3(-0.1, -0.05, -0.5), "cross": Vector3(0.04, -0.05, -0.52),
		"lead_hook": Vector3(-0.16, -0.06, -0.38), "rear_hook": Vector3(0.16, -0.06, -0.38),
		"lead_upper": Vector3(-0.12, -0.28, -0.35), "rear_upper": Vector3(0.12, -0.28, -0.35)}
const NUMBERS := {"jab": 1, "cross": 2, "lead_hook": 3, "rear_hook": 4, "lead_upper": 5, "rear_upper": 6}
const KIND_WORDS := {"straight": "straight", "hook": "hook", "upper": "uppercut"}
const SIDE_WORDS := {"l": "left", "r": "right"}
const SWINGS := ["hook_l", "hook_r", "straight"]
const CALL_BEATS := 2

# Guess, tune in the headset: the knuckles of a fist round a Vive wand's handle, from its aim pose at the ring.
const FIST := Vector3(0.0, -0.02, 0.05)
# A fist lands when it comes within this of the mitt's centre from outside it, heading at the mitt (within
# APPROACH_DEG) at least LAND_SPEED fast: a hand drifting past or back to guard lands nothing.
const CONTACT_M := 0.16
const APPROACH_DEG := 60.0
const LAND_SPEED := 1.0
# A fist that has landed carries on through the mitt; it lands nothing else for this long.
const REARM_S := 0.35
# A mitt takes its punch this long before and after the beat.
const EARLY_S := 0.35
const LATE_S := 0.3
# Hooks and uppercuts travel forward too: one counts once its own direction is this share of the forward part
# (31° off straight). A compact hook into a mitt in front of the lead shoulder lands at about 70° off.
const BENT := 0.6

# The coach's glove (a ball) against the head (a ball round the eye). The coach stands COACH_Z in front; a hook
# swings on an arc of HOOK_R round the coach's shoulder on the side it comes from, at HOOK_Y, crossing in front of
# the stance eye on the beat, over HOOK_SWEEP_DEG in SWING_S. A straight drives from the coach's other shoulder
# to the stance eye, arriving on the beat.
const HEAD_R := 0.11
const GLOVE_R := 0.09
# How close glove and head centres may pass, per defence setting: gentle lets a 9 cm duck or 7 cm lean clear it.
const CLEAR_M := {"full": HEAD_R + GLOVE_R, "gentle": 0.07}
const SWING_S := 0.4
const COACH_Z := -1.0
const SHOULDER := Vector3(0.2, -0.25, -0.9)
const HOOK_Y := -0.02
const HOOK_R := 0.9
const HOOK_SWEEP_DEG := 120.0
const STRAIGHT_TO := Vector3(0, -0.02, 0)

# Effort: about 3 MET of footwork and guard, plus each punch a minute at full speed. Normal's ~52 a minute is
# about 7 MET, the middle of the Compendium's boxing range (punching bag 5.5, sparring 7.8); sustained pad work is
# no harder than sparring, hence the cap.
const MET_BASE := 3.0
const MET_PER_PUNCH := 0.08
const MET_SPEED := 4.0
const MET_MAX := 8.5


static func fists(left: Transform3D, right: Transform3D) -> Dictionary:
	return {"l": left * FIST, "r": right * FIST}


static func other(hand: String) -> String:
	return "r" if hand == "l" else "l"


# The hand and mitt of a map punch for the stance: a southpaw's lead is the right.
static func hand_for(punch: String, southpaw: bool) -> String:
	var h: String = PUNCHES[punch][0]
	return other(h) if southpaw else h


static func target_for(at: Vector3, southpaw: bool) -> Vector3:
	return Vector3(-at.x, at.y, at.z) if southpaw else at


# What the coach calls it: jab and cross, else the side and kind ("left hook", "right uppercut").
static func say(punch: String, hand: String) -> String:
	var kind: String = PUNCHES[punch][1]
	if kind == "straight":
		return punch
	return "%s %s" % [SIDE_WORDS[hand], KIND_WORDS[kind]]


# The kind of a punch from the fist's velocity at impact, for the given hand.
static func classify(v: Vector3, hand: String) -> String:
	var forward := -v.z
	var inward := v.x * (1.0 if hand == "l" else -1.0)
	if v.y >= inward and v.y >= forward * BENT:
		return "upper"
	if inward >= forward * BENT:
		return "hook"
	return "straight"


# Points: the beat's (BeatJudge), up to double as speed nears good_speed, halved for the wrong hand or kind.
# `faults` say what to change; none means good.
static func judge(punch: String, want_hand: String, hand: String, v: Vector3, offset: float, good_speed: float) -> Dictionary:
	var want: String = PUNCHES[punch][1]
	var kind := classify(v, hand)
	var speed := v.length()
	var faults := []
	if hand != want_hand:
		faults.append("use your %s" % SIDE_WORDS[want_hand])
	if kind != want:
		faults.append("%s, not %s" % [KIND_WORDS[kind], KIND_WORDS[want]])
	if speed < good_speed:
		faults.append("slow: %.1f of %.1f m/s" % [speed, good_speed])
	if absf(offset) > BeatJudge.NEAR_BEAT_S:
		faults.append(BeatJudge.label(offset))
	var points := roundi(BeatJudge.shot_points(offset) * 2.0 * minf(speed / good_speed, 1.0))
	if hand != want_hand or kind != want:
		points /= 2
	return {"good": faults.is_empty(), "faults": faults, "thrown": kind, "speed": speed, "points": points,
			"timing": BeatJudge.timing(offset), "offset": offset}


# The coach's shoulder a swing comes from: hooks from their side of you, the straight from your right.
static func swing_shoulder(swing: String) -> Vector3:
	return Vector3(-SHOULDER.x if swing == "hook_l" else SHOULDER.x, SHOULDER.y, SHOULDER.z)


# The glove at `dt` seconds from the swing's beat, as an offset from the stance eye; null when it is not swinging.
static func glove(swing: String, dt: float) -> Variant:
	if swing == "straight":
		if dt < -SWING_S or dt > 0.0:
			return null
		return STRAIGHT_TO.lerp(swing_shoulder(swing), -dt / SWING_S)
	if absf(dt) > SWING_S / 2.0:
		return null
	return hook_at(swing, deg_to_rad(HOOK_SWEEP_DEG) * dt / SWING_S)


# On a hook's arc, `turn` radians past the point in front of the stance eye.
static func hook_at(swing: String, turn: float) -> Vector3:
	var sh := swing_shoulder(swing)
	var side := 1.0 if swing == "hook_l" else -1.0
	var a := asin(clampf(-sh.x * side / HOOK_R, -1.0, 1.0)) + turn
	return Vector3(sh.x + side * HOOK_R * sin(a), HOOK_Y, sh.z + HOOK_R * cos(a))


# The head moved h0 -> h1 while the glove moved g0 -> g1 (all relative to the stance eye): did they touch?
static func glove_hits(g0: Vector3, g1: Vector3, h0: Vector3, h1: Vector3, clear: float = HEAD_R + GLOVE_R) -> bool:
	return Geometry3D.get_closest_point_to_segment(Vector3.ZERO, g0 - h0, g1 - h1).length() < clear


# METs from punches landed per minute and their mean speed.
static func met(per_minute: float, speed: float) -> float:
	return minf(MET_BASE + MET_PER_PUNCH * per_minute * clampf(speed / MET_SPEED, 0.5, 1.25), MET_MAX)


# Metres from the mitt nearest the play-area edge to it, either stance, negative past it; to_room maps a world point
# to the boundary's (x, z).
static func room_margin(boundary: Array, to_room: Callable, stance: Vector3) -> float:
	var margin := INF
	for t: Vector3 in TARGETS.values():
		for p in [t, target_for(t, true)]:
			margin = minf(margin, Room.edge_distance(boundary, to_room.call(stance + p)))
	return margin
