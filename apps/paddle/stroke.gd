class_name PaddleStroke
extends RefCounted

# A scripted paddler's hands (boat frame) at time t, for the puppet and the tests. Strokes alternate right, left at
# `rate` blade entries a minute; each is a drive (blade in, pulled from the feet to the hip, the torso turning with it)
# then a recovery that lifts it out and swings the shaft over to the other side's catch.
# params: rate, reverse (push the blade forward), skip ("left"/"right": that side stays out of the water),
# sweep (0 = forward stroke, 1 = wide arc from bow to stern), per side sweep_left/sweep_right, reach_left/reach_right.

const DRIVE := 0.6
const GRIP := 0.35
const SHOULDERS := Vector3(0.0, 0.55, 0.0)
const OUT := 0.65
const CATCH_Z := -1.2
const EXIT_Z := 0.4
const SWEEP_R := 1.2
const SWEEP_FROM := -1.2
const SWEEP_TO := 1.0
const DEEP := -0.35
const ABOVE := 0.3
const SKIPPED := 0.5
const SPRINT_RATE := 95.0


static func hands(t: float, params: Dictionary) -> Dictionary:
	var rate: float = params.get("rate", 60.0)
	if rate <= 0.0:
		return pose(paddle_at(1, 1.0, params))
	var cycle := t * rate / 60.0
	var k := floori(cycle)
	var q := (cycle - k) / DRIVE
	var side := 1 if k % 2 == 0 else -1
	if q <= 1.0:
		return pose(paddle_at(side, q, params))
	var w := smoothstep(0.0, 1.0, (cycle - k - DRIVE) / (1.0 - DRIVE))
	var from := paddle_at(side, 1.0, params)
	var to := paddle_at(-side, 0.0, params)
	return pose({"centre": from.centre.lerp(to.centre, w), "axis": from.axis.lerp(to.axis, w).normalized()})


static func pose(paddle: Dictionary) -> Dictionary:
	return {"left": paddle.centre - paddle.axis * GRIP, "right": paddle.centre + paddle.axis * GRIP}


# The shaft's centre and its left-to-right axis with side's blade at drive phase q (0 catch, 1 exit).
static func paddle_at(side: int, q: float, params: Dictionary) -> Dictionary:
	var name := "right" if side > 0 else "left"
	var sweep: float = params.get("sweep_" + name, params.get("sweep", 0.0))
	var reach: float = params.get("reach_" + name, 1.0)
	var along := 1.0 - q if params.get("reverse", false) else q
	var straight := Vector3(side * OUT, 0.0, lerpf(CATCH_Z * reach, EXIT_Z, along))
	var angle := lerpf(SWEEP_FROM * reach, SWEEP_TO, along)
	var arc := Vector3(side * SWEEP_R * cos(angle), 0.0, SWEEP_R * sin(angle))
	var tip := straight.lerp(arc, sweep)
	var dip := smoothstep(0.0, 0.2, q) * (1.0 - smoothstep(0.8, 1.0, q))
	tip.y = SKIPPED if params.get("skip", "") == name else lerpf(ABOVE, DEEP, dip)
	var centre := SHOULDERS + Vector3(side * 0.1, 0.0, 0.35 * tip.z)
	return {"centre": centre, "axis": (tip - centre).normalized() * side}


# Fastest either hand moves over a few strokes (m/s).
static func peak_hand_speed(params: Dictionary) -> float:
	var dt := 0.002
	var fastest := 0.0
	var before := hands(0.0, params)
	for i in range(1, 2000):
		var now := hands(i * dt, params)
		for h in ["left", "right"]:
			fastest = maxf(fastest, now[h].distance_to(before[h]) / dt)
		before = now
	return fastest
