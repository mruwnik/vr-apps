class_name PaddleMeter
extends RefCounted

# What the paddler sees: strokes (a blade pulled through the water from its catch to its exit), stroke rate, split
# (time per 500 m), distance and power. A stroke's power is the work the paddler put into the blade against the water
# over the time from the previous catch, so it is what that stroke would take in real water (VR arms meet no
# resistance); the power shown is the median of the last few, so one sweep or a start from rest doesn't spike it.

signal stroke(info: Dictionary)

const IN := 0.3
# A blade pulled less than this through the water is no stroke (a wand set down in the water, a dip): the pull, not
# the work, since a gentle stroke on a gliding boat does little work yet keeps it moving.
const MIN_PULL_M := 0.2
# A tracking jump, not a blade's movement.
const JUMP_M := 0.4
const POWER_OF := 5
# Coaching: blades this far through the air with none dipped for COACH_S; strokes sweeping less than SHORT_ARC_DEG.
const AIR_M := 3.0
const COACH_S := 4.0
const SHORT_ARC_DEG := 45.0
const OUT := 0.05
const RATE_OF := 4
const IDLE_S := 3.0
const SPEED_TAU_S := 1.5
const POWER_TAU_S := 6.0
const FRESH_S := 2.0
const EFFICIENCY := 0.25
const W_PER_MET := 1.17

var time := 0.0
var strokes := 0
var distance_m := 0.0
# Through the water: the paddler's own going, which the split shows (a current adds to distance_m, not to this).
var water_m := 0.0
var speed := 0.0
var power := 0.0
var last_power := 0.0
var powers: Array[float] = []
var arc_deg := 0.0
var periods: Array[float] = []
var last_catch := -INF
var last_wet := 0.0
var air_m := 0.0
var tips := {}
var open := {}


# The paddler's effort in METs while strokes land: half `motion_met` (the workout layer's estimate from arm motion)
# and half the stroke power's at 25% muscular efficiency. VR arms meet no water, so neither alone is the work done.
# NAN once no stroke has landed for FRESH_S.
func met(motion_met: float, weight_kg: float) -> float:
	if time - last_catch > FRESH_S:
		return NAN
	return 0.5 * motion_met + 0.5 * (Effort.REST + power / EFFICIENCY / (W_PER_MET * weight_kg))


func rate() -> float:
	if periods.is_empty() or time - last_catch > IDLE_S:
		return 0.0
	return 60.0 * periods.size() / periods.reduce(func(a: float, b: float) -> float: return a + b, 0.0)


# Seconds per 500 m at the smoothed speed (INF when not moving forward).
func split() -> float:
	return 500.0 / speed if speed > 0.1 else INF


# "dip" (hands move, no blade goes in), "reach" (strokes too short to drive the boat) or "".
func coach() -> String:
	if time - last_wet > COACH_S and air_m > AIR_M:
		return "dip"
	if time - last_catch < FRESH_S and arc_deg < SHORT_ARC_DEG:
		return "reach"
	return ""


static func clock(seconds: float) -> String:
	if seconds == INF or seconds > 5999.0:
		return "-:--"
	return "%d:%02d" % [int(seconds) / 60, int(seconds) % 60]


func update(dt: float, boat: PaddleBoat) -> void:
	time += dt
	var ground := boat.vel.length()
	distance_m += ground * dt
	water_m += boat.forward_speed() * dt
	speed = lerpf(speed, boat.forward_speed(), 1.0 - exp(-dt / SPEED_TAU_S))
	if time - last_catch > IDLE_S:
		power = lerpf(power, 0.0, 1.0 - exp(-dt / POWER_TAU_S))
		powers.clear()
	for i in boat.blades.size():
		var b: Dictionary = boat.blades[i]
		var moved: float = (b.tip - tips.get(i, b.tip)).length()
		tips[i] = b.tip
		if moved > JUMP_M:
			moved = 0.0
		if not open.has(i) and b.submerged > IN:
			catch(i, "right" if b.tip.x > 0.0 else "left", b)
		elif open.has(i):
			open[i].work += b.work
			if b.submerged < OUT:
				exit(i, b)
			else:
				open[i].pull += moved
		else:
			air_m += moved
	if not open.is_empty():
		last_wet = time
		air_m = 0.0


func catch(i: int, side: String, b: Dictionary) -> void:
	open[i] = {"side": side, "from": time, "work": 0.0, "pull": 0.0, "angle": around(b.tip)}


func exit(i: int, b: Dictionary) -> void:
	var s: Dictionary = open[i]
	open.erase(i)
	if s.pull < MIN_PULL_M:
		return
	var period: float = s.from - last_catch
	if period < IDLE_S:
		periods.append(period)
		if periods.size() > RATE_OF:
			periods.pop_front()
	last_catch = s.from
	strokes += 1
	last_power = s.work / clampf(period, 0.3, IDLE_S)
	powers.append(last_power)
	if powers.size() > POWER_OF:
		powers.pop_front()
	var sorted := powers.duplicate()
	sorted.sort()
	power = sorted[sorted.size() / 2]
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
	water_m = 0.0
	speed = 0.0
	power = 0.0
	last_power = 0.0
	powers.clear()
	last_wet = 0.0
	air_m = 0.0
	tips.clear()
	arc_deg = 0.0
	periods.clear()
	last_catch = -INF
	open.clear()
