class_name GhostSim

const RING_Z := 0.575
const HEAD_HALF := 0.125
const CLUB_R := 0.06
const MISSILE_R := 0.06
const CORE_R := 0.12
const CORE_Y := 1.3
const BODY_R := 0.3
const BODY_LO := 0.3
const BODY_HI := 1.5
const HEAD_R := 0.12
const TORSO_R := 0.2
const PARRY_M := 0.2
const PARRY_SPEED := 2.0
const CORE_SPEED := 4.0
const WHACK_SPEED := 3.0
const RESTITUTION := 0.9
const ARC_M := 0.5
const STANDOFF_M := 0.45
const MIN_TELEGRAPH_S := 0.2
const TELEGRAPH_DECAY := 0.9
const MAX_GHOSTS := 6
const HEAD_FIT := 4
const LANTERN_M := 6.0


# Club transforms have the head capsule's centre at the origin and the wand's -Z along the club.
static func head_ends(t: Transform3D) -> Array[Vector3]:
	return [t * Vector3(0.0, 0.0, HEAD_HALF), t * Vector3(0.0, 0.0, -HEAD_HALF)]


static func club_ends(t: Transform3D) -> Array[Vector3]:
	return [t * Vector3(0.0, 0.0, RING_Z), t * Vector3(0.0, 0.0, -HEAD_HALF)]


# club = {"from": Transform3D, "to": Transform3D, "vel": head velocity}
static func parries(club: Dictionary, path_a: Vector3, path_b: Vector3) -> bool:
	if club.vel.length() <= PARRY_SPEED:
		return false
	var a := club_ends(club.from)
	var b := club_ends(club.to)
	return not Sweep.segment_segment(a[0], a[1], b[0], b[1], path_a, path_b, PARRY_M).is_empty()


# Head strikes are a hook across, torso strikes a diagonal chop; both are ARC_M long and centred STANDOFF_M
# in front of the target, so the club meets the arm before the arm meets the player.
static func strike_path(target: Vector3, kind: String, from: Vector3) -> Array[Vector3]:
	var facing := Vector3(target.x - from.x, 0.0, target.z - from.z).normalized()
	var right := facing.cross(Vector3.UP)
	var dir := right if kind == "head" else (right + Vector3.DOWN).normalized()
	var mid := target - facing * STANDOFF_M
	return [mid - dir * ARC_M / 2.0, mid + dir * ARC_M / 2.0]


static func reflect(v_missile: Vector3, v_club: Vector3, normal: Vector3, e := RESTITUTION) -> Vector3:
	var v_rel := v_missile - v_club
	return v_club + v_rel - (1.0 + e) * v_rel.dot(normal) * normal


static func ghost_count(wave: int) -> int:
	return mini(1 + wave, MAX_GHOSTS)


static func missile_speed(base: float, wave: int) -> float:
	return base + wave - 1


static func telegraph_s(base: float, wave: int) -> float:
	return maxf(MIN_TELEGRAPH_S, base * pow(TELEGRAPH_DECAY, wave - 1))


# Least-squares slope through evenly spaced samples.
static func fit_velocity(points: Array, dt: float) -> Vector3:
	var n := points.size()
	if n < 2:
		return Vector3.ZERO
	var mid := (n - 1) / 2.0
	var num := Vector3.ZERO
	var den := 0.0
	for i in n:
		num += points[i] * (i - mid)
		den += (i - mid) * (i - mid)
	return num / (den * dt)
