class_name SoarWingMap

# From the rider's head and wand poses (room frame) to one wing's shape, in two steps:
# measure: each arm from its shoulder in the rider's frame (the yaw the rider faced at calibration), mirrored so both
#   wings read like the right one (x out along the arm, y up, z back): reach in metres, sweep (hand behind the shoulder
#   positive), dihedral (hand up positive), twist (the wand's pitch about the arm, nose-up positive).
# normalise: the rider's own ranges (SoarCalibration, or defaults from body.json) map onto the bird's, so each
#   comfortable full deflection is the bird's full deflection: reach folded..spread -> span min_span..1, and for sweep,
#   dihedral and twist the recorded [low, neutral, high] -> [-limit, 0, +limit], piecewise linear, clamped.

# Shoulder joints sit behind the eyes (as body.gd).
const BACK := 0.07
# The wand's ring is about this far past the wrist.
const RING := 0.15
const LIMIT := 1.05
# The bird's full deflections. Twist: +0.3 rad trims just past the stall, -0.2 a steep dive.
const BIRD := {"sweep": [-0.6, 0.6], "dihedral": [-0.7, 0.7], "twist": [-0.2, 0.3]}
# A recorded range narrower than this is treated as this wide, so a lazy calibration can't make the gain absurd.
const MIN_RANGE := {"sweep": 0.15, "dihedral": 0.2, "twist": 0.15}
const MIN_REACH_RANGE := 0.1


static func reach_of(body: Dictionary) -> float:
	return body.upper_arm + body.forearm + RING


static func shoulder(head: Vector3, side: int, yaw: float, body: Dictionary) -> Vector3:
	var rider := Basis(Vector3.UP, yaw)
	return head + Vector3(0.0, -body.shoulder_drop, 0.0) + rider * Vector3(side * 0.5 * body.shoulder_width, 0.0, BACK)


# body: {shoulder_drop, shoulder_width, upper_arm, forearm}; hold: "forward" or "outward" (where the wand points).
static func measure(head: Vector3, hand: Transform3D, side: int, yaw: float, body: Dictionary, hold: String) -> Dictionary:
	var to_rider := Basis(Vector3.UP, yaw).inverse()
	var mirror := Vector3(side, 1.0, 1.0)
	var r: Vector3 = (to_rider * (hand.origin - shoulder(head, side, yaw, body))) * mirror
	var flat := Vector2(r.x, r.z).length()
	return {"reach": r.length(), "sweep": clampf(atan2(r.z, maxf(r.x, 0.01)), -LIMIT, LIMIT),
			"dihedral": clampf(atan2(r.y, flat), -LIMIT, LIMIT),
			"twist": wand_pitch(r, (to_rider * -hand.basis.z) * mirror, (to_rider * hand.basis.y) * mirror, hold)}


# The hand (wand held forward) for an arm pose g = [share of reach, sweep, dihedral, wand pitch]: measure's inverse.
static func hand_for(head: Vector3, side: int, yaw: float, body: Dictionary, g: Array) -> Transform3D:
	var rider := Basis(Vector3.UP, yaw)
	var dir := Vector3(side * cos(g[2]) * cos(g[1]), sin(g[2]), cos(g[2]) * sin(g[1]))
	return Transform3D(rider * Basis(dir, g[3] * side), shoulder(head, side, yaw, body) + rider * dir * reach_of(body) * g[0])


# One side's ranges when nobody has calibrated: reach from body.json, angles as the bird's (twist at gain 0.4).
static func default_side(body: Dictionary) -> Dictionary:
	var reach := reach_of(body)
	return {"spread": 0.9 * reach, "fold": 0.45 * reach, "sweep": [-0.6, 0.0, 0.6], "dihedral": [-0.7, 0.0, 0.7],
			"twist": [-0.5, 0.0, 0.75]}


static func normalise(raw: Dictionary, cal: Dictionary, min_span: float) -> Dictionary:
	var lo: float = cal.fold
	var hi: float = maxf(cal.spread, lo + MIN_REACH_RANGE)
	var out := {"ext": (raw.reach - lo) / (hi - lo), "span": clampf(remap(raw.reach, lo, hi, min_span, 1.0), min_span, 1.0)}
	for key in BIRD:
		out[key] = deflect(raw[key], cal[key], MIN_RANGE[key], BIRD[key])
	return out


# [low, neutral, high] recorded -> [bird low, 0, bird high].
static func deflect(x: float, rec: Array, min_range: float, bird: Array) -> float:
	var zero: float = rec[1]
	if x >= zero:
		return clampf((x - zero) / maxf(rec[2] - zero, min_range), 0.0, 1.0) * bird[1]
	return clampf((zero - x) / maxf(zero - rec[0], min_range), 0.0, 1.0) * bird[0]


# Signed angle of the wand's chord line above the rider's forward direction, about the arm (mirrored frame, so
# nose-up is positive on both sides). A wand held forward is the chord itself; one held outward along the arm gives
# the chord as its top face's normal crossed with the arm.
static func wand_pitch(r: Vector3, forward: Vector3, up: Vector3, hold: String) -> float:
	var spar := r.normalized() if r.length() > 0.05 else Vector3.RIGHT
	var chord := forward if hold == "forward" else up.cross(spar)
	var c := (chord - spar * chord.dot(spar))
	var ref := Vector3.FORWARD - spar * Vector3.FORWARD.dot(spar)
	if c.length() < 1e-3 or ref.length() < 1e-3:
		return 0.0
	return ref.signed_angle_to(c, spar)
