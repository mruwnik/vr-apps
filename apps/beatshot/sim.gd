class_name BeatshotSim
extends RefCounted

const HEAD_R := 0.25
const TORSO_R := 0.2
const TORSO_DROP := 0.8
const BAR_HEAD_MARGIN := 0.12
const WALL_HEAD_MARGIN := 0.15
const EPS := 1e-9

# Map positions are polar about the player at the target's beat: az degrees clockwise from -Z seen from above (front
# arc only), el degrees above the horizontal at EYE, dist horizontal metres (README "Map format").
const EYE := 1.5
# Moves, as in tools/beatshotflow.py rel_pos.
const IN_M := 8.0
const RISE_M := 3.0
const DROP_M := 4.0
const STEP_M := 1.6
const STEP_SHARE := 0.4
const STRAFE_V := 1.2
const ADVANCE_V := 1.0
# Hit spheres per kind; a gunner stands on the floor, so its sphere is stretched into a capsule down to its knees.
const HIT_R := {"drone": 0.35, "gunner": 0.32, "heavy": 0.5}
const GUNNER_DOWN_M := 0.7
const GUNNER_UP_M := 0.55
const HP := {"drone": 1, "gunner": 1, "heavy": 2}
# Aim assist: a ray this many degrees off a target's hit shape still hits it. Hands wobble a degree or two, and a
# drone 15 m away is only 2.7 deg wide.
const ASSIST_DEG := 2.5
# Bullets are judged at the trigger pull (hitscan, so the beat judgement is the pull time); this is how fast the
# visible bullet flies to what it hit, and so when the kill shows.
const BULLET_SPEED := 70.0
const MISS_M := 40.0
const RAY_M := 60.0


# Obstacle approach and rail speed: metres per beat at bpm, in m/s.
static func speed(bpm: float, m_per_beat: float) -> float:
	return bpm / 60.0 * m_per_beat


static func polar(az: float, el: float, dist: float) -> Vector3:
	var a := deg_to_rad(az)
	return Vector3(sin(a) * dist, EYE + dist * tan(deg_to_rad(el)), -cos(a) * dist)


static func appear_time(e: Dictionary, beat_s: float) -> float:
	return e.t - e.tele * beat_s


static func side_of(move: String) -> float:
	return -1.0 if move.ends_with("-l") else 1.0


# Where target e is relative to the player at song time t, the player gliding forward (-Z) at rail m/s.
static func target_pos(e: Dictionary, t: float, beat_s: float, rail: float) -> Vector3:
	var u: float = t - e.t
	var tele_s: float = maxf(e.tele * beat_s, EPS)
	var s := clampf(-u / tele_s, 0.0, 1.0)
	var a := deg_to_rad(e.az)
	var out := Vector3(sin(a), 0, -cos(a))
	var right := Vector3(cos(a), 0, sin(a))
	var off := Vector3.ZERO
	match e.move:
		"in":
			off = out * IN_M * pow(s, 3.0)
		"rise":
			off = Vector3.DOWN * RISE_M * pow(s, 3.0)
		"drop":
			off = Vector3.UP * DROP_M * pow(s, 3.0)
		"step-l", "step-r":
			off = right * side_of(e.move) * STEP_M * smoothstep(0.0, 1.0, minf(s / STEP_SHARE, 1.0))
		"strafe-l", "strafe-r":
			off = right * side_of(e.move) * STRAFE_V * u
		"advance":
			off = -out * ADVANCE_V * u
	return polar(e.az, e.el, e.dist) + off + Vector3(0, 0, rail * u)


# Where a step target hides until it steps out.
static func cover_pos(e: Dictionary, t: float, rail: float) -> Vector3:
	var a := deg_to_rad(e.az)
	return polar(e.az, e.el, e.dist) + Vector3(cos(a), 0, sin(a)) * side_of(e.move) * STEP_M + Vector3(0, 0, rail * (t - e.t))


# How far (metres) the ray misses the target's hit shape beyond the allowance, the assist included; <= 0 is a hit.
static func ray_miss(origin: Vector3, dir: Vector3, kind: String, at: Vector3) -> float:
	var end := origin + dir * RAY_M
	var lo := at - Vector3(0, GUNNER_DOWN_M, 0) if kind == "gunner" else at
	var hi := at + Vector3(0, GUNNER_UP_M, 0) if kind == "gunner" else at
	return seg_dist(origin, end, lo, hi) - HIT_R[kind] - origin.distance_to(at) * tan(deg_to_rad(ASSIST_DEG))


static func bar_hits(bar_y: float, head_y: float) -> bool:
	return head_y + BAR_HEAD_MARGIN > bar_y


# `side_x` is the sign of the half the wall covers in the face's frame; the head must be leaned clear of the centre line.
static func wall_hits(side_x: float, head_x: float) -> bool:
	return signf(side_x) * head_x + WALL_HEAD_MARGIN > 0.0


static func bolt_hits(from: Vector3, to: Vector3, head: Vector3) -> bool:
	if seg_dist(from, to, head, head) <= HEAD_R:
		return true
	return seg_dist(from, to, head, head - Vector3(0, TORSO_DROP, 0)) <= TORSO_R


# Closest distance between segments p1-q1 and p2-q2 (Ericson, Real-Time Collision Detection 5.1.9).
static func seg_dist(p1: Vector3, q1: Vector3, p2: Vector3, q2: Vector3) -> float:
	var d1 := q1 - p1
	var d2 := q2 - p2
	var r := p1 - p2
	var a := d1.dot(d1)
	var e := d2.dot(d2)
	var f := d2.dot(r)
	var s := 0.0
	var t := 0.0
	if a <= EPS and e <= EPS:
		return p1.distance_to(p2)
	if a <= EPS:
		t = clampf(f / e, 0.0, 1.0)
		return p1.distance_to(p2 + d2 * t)
	var c := d1.dot(r)
	if e <= EPS:
		s = clampf(-c / a, 0.0, 1.0)
		return (p1 + d1 * s).distance_to(p2)
	var b := d1.dot(d2)
	var denom := a * e - b * b
	s = clampf((b * f - c * e) / denom, 0.0, 1.0) if denom > EPS else 0.0
	t = (b * s + f) / e
	if t < 0.0:
		t = 0.0
		s = clampf(-c / a, 0.0, 1.0)
	elif t > 1.0:
		t = 1.0
		s = clampf((b - c) / a, 0.0, 1.0)
	return (p1 + d1 * s).distance_to(p2 + d2 * t)
