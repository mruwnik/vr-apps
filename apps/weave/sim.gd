class_name WeaveSim
extends RefCounted
# Geometry of weave, in the player's frame: everything is placed relative to the stance (the head where the song
# started), which rides the rail with the player, so enemies, bullets and the map's positions never depend on the
# rail's speed. Same numbers as tools/weaveflow.py.

# The head is a ball HEAD_R round the eye against bullets (BULLET_R more for the bullet); against obstacles its
# crown is HEAD_TOP above the eye and its sides HEAD_SIDE out from it.
const HEAD_R := 0.11
const BULLET_R := 0.07
const HEAD_TOP := 0.12
const HEAD_SIDE := 0.1
# Enemies fly in from further out and above over their telegraph, easing in.
const IN_M := 14.0
const IN_UP_M := 5.0
# Hit shapes for the player's bullets: balls per kind, and enemy bullets are easier to hit than to see.
const HIT_R := {"sentry": 0.42, "brute": 0.62, "wisp": 0.3}
const HP := {"sentry": 1, "brute": 2, "wisp": 1}
const BULLET_SHOT_R := 0.2
const ASSIST_DEG := 2.5
const RAY_M := 60.0
# The player's bullets: hitscan at the pull (the beat belongs to the pull), drawn flying this fast.
const SHOT_SPEED := 80.0


# az degrees clockwise from forward (-Z) seen from above, el degrees above the horizontal, dist horizontal metres.
static func polar(az: float, el: float, dist: float) -> Vector3:
	var a := deg_to_rad(az)
	return Vector3(sin(a) * dist, dist * tan(deg_to_rad(el)), -cos(a) * dist)


# Where enemy e is relative to the stance at song time t, flying in over its telegraph and holding once landed.
static func enemy_pos(e: Dictionary, t: float, beat_s: float) -> Vector3:
	var land := polar(e.az, e.el, e.dist)
	var s := clampf((e.t - t) / maxf(e.tele * beat_s, 1e-6), 0.0, 1.0)
	var out := Vector3(land.x, 0, land.z).normalized()
	return land + (out * IN_M + Vector3.UP * IN_UP_M) * pow(s, 3.0)


# A bullet's line: from its enemy's landing spot to its aim in the stance's head plane.
static func bullet_from(e: Dictionary) -> Vector3:
	return polar(e.az, e.el, e.dist)


static func bullet_to(shot: Dictionary) -> Vector3:
	return Vector3(shot.aim[0], shot.aim[1], 0.0)


static func bullet_pos(from: Vector3, to: Vector3, fire_t: float, at: float, t: float) -> Vector3:
	return from + (to - from) * (t - fire_t) / (at - fire_t)


# The head moved from h0 to h1 while the bullet moved from b0 to b1: did they touch?
static func bullet_hits(b0: Vector3, b1: Vector3, h0: Vector3, h1: Vector3) -> bool:
	var rel0 := b0 - h0
	var rel1 := b1 - h1
	return Geometry3D.get_closest_point_to_segment(Vector3.ZERO, rel0, rel1).length() < HEAD_R + BULLET_R


# Distance from a head offset (x, y in the stance's head plane) to a bullet's line, as tools/weaveflow.py measures.
static func line_dist(from: Vector3, to: Vector3, head: Vector2) -> float:
	var p := Vector3(head.x, head.y, 0.0)
	return p.distance_to(Geometry3D.get_closest_point_to_segment_uncapped(p, from, to))


# Obstacles by the head's offset from the stance: a bar's `y` is its underside, a wall covers the `side` half up to `x`.
static func obstacle_hits(o: Dictionary, head: Vector2, margin := 0.0) -> bool:
	if o.kind == "bar":
		return head.y + HEAD_TOP + margin > o.y
	if o.side == "l":
		return head.x - HEAD_SIDE - margin < o.x
	return head.x + HEAD_SIDE + margin > o.x


# How far (as a share of the distance) a ray misses a ball of radius r at `at`, the aim assist included; <= 0 hits.
static func ray_miss(origin: Vector3, dir: Vector3, at: Vector3, r: float) -> float:
	var d := origin.distance_to(at)
	var closest := Geometry3D.get_closest_point_to_segment(at, origin, origin + dir * RAY_M)
	return (closest.distance_to(at) - r - d * tan(deg_to_rad(ASSIST_DEG))) / maxf(d, 1e-6)
