class_name PaddleMeter
extends RefCounted

# What the paddler sees: strokes (a blade's catch to its exit), stroke rate, split (time per 500 m), distance and
# power. A stroke's power is the work the paddler put into the blade against the water over the time from the previous
# catch, so it is what that stroke would take in real water (VR arms meet no resistance).

signal stroke(info: Dictionary)

const IN := 0.3
# Less work than this on a blade's way through the water is no stroke (a wand set down in the water, a dip).
const MIN_WORK := 5.0
const OUT := 0.05
const RATE_OF := 4
const IDLE_S := 3.0
const SPEED_TAU_S := 1.5
const POWER_TAU_S := 6.0

var time := 0.0
var strokes := 0
var distance_m := 0.0
var speed := 0.0
var power := 0.0
var last_power := 0.0
var arc_deg := 0.0
var periods: Array[float] = []
var last_catch := -INF
var open := {}


func rate() -> float:
	if periods.is_empty() or time - last_catch > IDLE_S:
		return 0.0
	return 60.0 * periods.size() / periods.reduce(func(a: float, b: float) -> float: return a + b, 0.0)


# Seconds per 500 m at the smoothed speed (INF when not moving forward).
func split() -> float:
	return 500.0 / speed if speed > 0.1 else INF


static func clock(seconds: float) -> String:
	if seconds == INF or seconds > 5999.0:
		return "-:--"
	return "%d:%02d" % [int(seconds) / 60, int(seconds) % 60]


func update(dt: float, boat: PaddleBoat) -> void:
	time += dt
	var ground := boat.vel.length()
	distance_m += ground * dt
	speed = lerpf(speed, boat.forward_speed(), 1.0 - exp(-dt / SPEED_TAU_S))
	if time - last_catch > IDLE_S:
		power = lerpf(power, 0.0, 1.0 - exp(-dt / POWER_TAU_S))
	for i in boat.blades.size():
		var b: Dictionary = boat.blades[i]
		if not open.has(i) and b.submerged > IN:
			catch(i, "right" if b.tip.x > 0.0 else "left", b)
		elif open.has(i):
			open[i].work += b.work
			if b.submerged < OUT:
				exit(i, b)


func catch(i: int, side: String, b: Dictionary) -> void:
	open[i] = {"side": side, "from": time, "work": 0.0, "angle": around(b.tip)}


func exit(i: int, b: Dictionary) -> void:
	var s: Dictionary = open[i]
	open.erase(i)
	if s.work < MIN_WORK:
		return
	var period: float = s.from - last_catch
	if period < IDLE_S:
		periods.append(period)
		if periods.size() > RATE_OF:
			periods.pop_front()
	last_catch = s.from
	strokes += 1
	last_power = s.work / clampf(period, 0.3, IDLE_S)
	power = lerpf(power, last_power, 0.3)
	var swept := rad_to_deg(absf(angle_difference(s.angle, around(b.tip))))
	arc_deg = lerpf(arc_deg, swept, 0.3)
	stroke.emit({"time": time, "side": s.side, "work": s.work, "power": last_power, "seconds": time - s.from,
			"rate": rate(), "arc_deg": swept, "speed": speed})


# A blade's angle around the seat, from the bow: the torso's rotation carries it from far forward to the hip.
static func around(tip: Vector3) -> float:
	return atan2(absf(tip.x), -tip.z)


func reset() -> void:
	time = 0.0
	strokes = 0
	distance_m = 0.0
	speed = 0.0
	power = 0.0
	last_power = 0.0
	arc_deg = 0.0
	periods.clear()
	last_catch = -INF
	open.clear()
