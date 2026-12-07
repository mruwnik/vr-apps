class_name SoarFlightLog
extends RefCounted

# What one flight did, for the summary after a landing or crash: sim time aloft, ground distance, best height above
# the ground, and the thermals used (THERMAL_USED_S in lift of at least THERMAL_LIFT from the same thermal).

const THERMAL_LIFT := 1.0
const THERMAL_USED_S := 15.0

var aloft_s := 0.0
var distance_m := 0.0
var max_agl := 0.0
var climbed_m := 0.0
var in_thermal := {}
var last := Vector3.INF


func reset() -> void:
	aloft_s = 0.0
	distance_m = 0.0
	max_agl = 0.0
	climbed_m = 0.0
	in_thermal = {}
	last = Vector3.INF


func record(pos: Vector3, agl: float, air: SoarAir, dt: float) -> void:
	aloft_s += dt
	max_agl = maxf(max_agl, agl)
	if last != Vector3.INF:
		distance_m += Vector2(pos.x - last.x, pos.z - last.z).length()
		climbed_m += maxf(pos.y - last.y, 0.0)
	last = pos
	for t: Dictionary in air.thermals:
		if air.thermal_lift(t, pos) < THERMAL_LIFT:
			continue
		# A thermal's centre never moves, so it names the thermal.
		var key := "%d,%d" % [roundi(t.x), roundi(t.z)]
		in_thermal[key] = in_thermal.get(key, 0.0) + dt


func thermals_used() -> int:
	return in_thermal.values().filter(func(s: float) -> bool: return s >= THERMAL_USED_S).size()


func summary(outcome: String) -> String:
	return "%s\ntime aloft  %d:%02d\ndistance  %.1f km\nhighest  %.0f m above ground\nclimbed  %.0f m\nthermals used  %d" % [
			outcome.to_upper(), int(aloft_s) / 60, int(aloft_s) % 60, distance_m / 1000.0, max_agl, climbed_m, thermals_used()]
