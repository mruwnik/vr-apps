class_name RifleSim
# Pure functions: bullet and clay flight in closed form (so any tick rate sees the same paths), zeroing, intercepts,
# hit tests within one tick, hold sway.

const G := 9.81
const GRAVITY := Vector3(0, -G, 0)


# No drag: a subsonic rimfire loses ~10% of its speed by 100 m; the drop is what the player has to read.
static func bullet_at(origin: Vector3, vel: Vector3, t: float) -> Vector3:
	return origin + vel * t + 0.5 * GRAVITY * t * t


# Bore elevation over the sight line (h above the bore) so the bullet crosses the sight line at `zero_m`.
static func zero_angle(h: float, zero_m: float, speed: float) -> float:
	var theta := 0.0
	for i in 4:
		var c := cos(theta)
		theta = atan((h + G * zero_m * zero_m / (2.0 * speed * speed * c * c)) / zero_m)
	return theta


# Linear drag (rate k per s): the clay slows and its fall steepens, still in closed form.
static func clay_at(origin: Vector3, vel: Vector3, k: float, t: float) -> Vector3:
	if k <= 0.0:
		return bullet_at(origin, vel, t)
	var terminal := GRAVITY / k
	return origin + terminal * t + (vel - terminal) * (1.0 - exp(-k * t)) / k


static func clay_vel(vel: Vector3, k: float, t: float) -> Vector3:
	if k <= 0.0:
		return vel + GRAVITY * t
	var terminal := GRAVITY / k
	return terminal + (vel - terminal) * exp(-k * t)


# Bore direction that meets `target_at(t)` (absolute time) with a bullet of `speed` from `origin` fired at `now`:
# lead for the flight time and holdover for the drop.
static func intercept(origin: Vector3, speed: float, target_at: Callable, now: float) -> Vector3:
	var flight: float = (target_at.call(now) - origin).length() / speed
	var need := Vector3.FORWARD
	for i in 12:
		var aim: Vector3 = target_at.call(now + flight)
		need = (aim - origin - 0.5 * GRAVITY * flight * flight) / flight
		flight *= need.length() / speed
	return need.normalized()


# First s in [0, 1] where |d0 + s dd| = r (the relative path within a tick), or -1.
static func sphere_entry(d0: Vector3, dd: Vector3, r: float) -> float:
	var a := dd.length_squared()
	var b := 2.0 * d0.dot(dd)
	var c := d0.length_squared() - r * r
	if c <= 0.0:
		return 0.0
	if a < 1e-12:
		return -1.0
	var disc := b * b - 4.0 * a * c
	if disc < 0.0:
		return -1.0
	var s := (-b - sqrt(disc)) / (2.0 * a)
	return s if s >= 0.0 and s <= 1.0 else -1.0


# s in [0, 1] of the closest approach of d0 + s dd.
static func closest(d0: Vector3, dd: Vector3) -> float:
	var a := dd.length_squared()
	return 0.0 if a < 1e-12 else clampf(-d0.dot(dd) / a, 0.0, 1.0)


# A hand's tremor: two incommensurate sines per axis, `amp` radians peak-ish, as (yaw, pitch).
static func sway(t: float, amp: float) -> Vector2:
	return amp * Vector2(0.6 * sin(TAU * 0.31 * t) + 0.4 * sin(TAU * 0.83 * t + 1.3),
			0.6 * sin(TAU * 0.23 * t + 0.7) + 0.4 * sin(TAU * 0.67 * t + 2.1))
