class_name Coast

# A door let go keeps moving: its release speed from the last moments of the hand's drag, then friction, end stops
# that bounce or latch, and for lids their own weight. Positions are in the door's own units (radians, or a share of
# its travel); spec: lo, hi, friction (per s²), bounce (share of speed kept), latch ([lo, hi]), settle (slower
# than this an end stop just stops it).

const WINDOW := 0.1
const G := 9.81


# Least-squares slope of the (time, position) samples within WINDOW of the last.
static func velocity(samples: Array) -> float:
	if samples.is_empty():
		return 0.0
	var recent := samples.filter(func(s: Vector2) -> bool: return s.x >= samples[-1].x - WINDOW - 1e-6)
	var n := float(recent.size())
	var mt: float = recent.reduce(func(a: float, s: Vector2) -> float: return a + s.x, 0.0) / n
	var mq: float = recent.reduce(func(a: float, s: Vector2) -> float: return a + s.y, 0.0) / n
	var sxx: float = recent.reduce(func(a: float, s: Vector2) -> float: return a + (s.x - mt) * (s.x - mt), 0.0)
	var sxy: float = recent.reduce(func(a: float, s: Vector2) -> float: return a + (s.x - mt) * (s.y - mq), 0.0)
	return sxy / sxx if sxx > 0 else 0.0


# Keeps the samples a release needs.
static func record(samples: Array, t: float, q: float) -> void:
	samples.append(Vector2(t, q))
	while samples.size() > 2 and samples[0].x < t - 2 * WINDOW:
		samples.pop_front()


# Angular acceleration of a uniform lid of depth `depth` hinged at one edge, `q` up from closed.
static func lid_weight(q: float, depth: float) -> float:
	return -1.5 * G / depth * cos(q)


static func step(q: float, v: float, delta: float, accel: float, spec: Dictionary) -> Dictionary:
	v = move_toward(v + accel * delta, 0.0, spec.friction * delta)
	q += v * delta
	var event := ""
	for end in [0, 1]:
		var stop: float = spec.lo if end == 0 else spec.hi
		var into: bool = q < stop if end == 0 else q > stop
		if not into:
			continue
		q = stop
		if spec.latch[end]:
			event = "latch" if absf(v) > 0 else ""
			v = 0.0
		elif absf(v) > spec.settle:
			event = "bump"
			v = -v * spec.bounce
		else:
			v = 0.0
	var at_lo: bool = q <= spec.lo and accel <= 0
	var at_hi: bool = q >= spec.hi and accel >= 0
	return {"q": q, "v": v, "event": event, "rest": v == 0.0 and (accel == 0.0 or at_lo or at_hi)}
