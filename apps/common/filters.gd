class_name Filters

# One Euro filter (Casiez 2012): heavy smoothing at rest, none in fast motion, so slow aiming shows no
# hops and fast moves no lag. Cutoff in Hz; beta scales it with speed in m/s.
class OneEuro:
	var min_cutoff := 0.6
	var beta := 4.0
	var d_cutoff := 1.0
	var x_prev := Vector3.ZERO
	var dx_prev := Vector3.ZERO
	var started := false

	static func alpha(cutoff: float, dt: float) -> float:
		return 1.0 / (1.0 + 1.0 / (TAU * cutoff * dt))

	func filter(x: Vector3, dt: float) -> Vector3:
		if not started:
			x_prev = x
			started = true
			return x
		var dx_hat := dx_prev.lerp((x - x_prev) / dt, alpha(d_cutoff, dt))
		var x_hat := x_prev.lerp(x, alpha(min_cutoff + beta * dx_hat.length(), dt))
		x_prev = x_hat
		dx_prev = dx_hat
		return x_hat

# Holds a tracked point through libsurvive's pose jumps: a single-frame step over `threshold` is held back
# until the new position has persisted for `persist` seconds (a jump that reverts never shows), then the
# point glides there. Ordinary motion, however long, is a run of small steps and passes through the One Euro.
class Settled:
	var pos := Vector3.ZERO
	var prev_raw := Vector3.ZERO
	var started := false
	var since := 0.0
	var euro := OneEuro.new()

	func update(raw: Vector3, delta: float, threshold: float, persist: float, tau: float) -> Vector3:
		if not started:
			pos = raw
			prev_raw = raw
			started = true
			since = 0.0
			euro.started = false
			return pos
		var step := raw.distance_to(prev_raw)
		prev_raw = raw
		if since == 0.0:
			if step < threshold:
				pos = euro.filter(raw, delta)
				return pos
			since = delta
			return pos
		if raw.distance_to(pos) < threshold:
			since = 0.0
			euro.started = false
			return pos
		since += delta
		if since < persist:
			return pos
		pos = pos.lerp(raw, 1.0 - exp(-delta / tau))
		if pos.distance_to(raw) < 0.002:
			since = 0.0
			euro.started = false
		return pos
