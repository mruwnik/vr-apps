class_name Effort
extends RefCounted

# Energy expenditure estimated from head and hand motion, in METs (1 MET = 3.5 ml O2/kg/min, about 1 kcal/kg/h).
# Model (gross METs, so rest is included):
#   MET = REST + min(ARM * hand speed, ARM_MAX) + WALK * head floor speed + LIFT * head rise rate, capped at MAX
# - hand speed: mean of both hands' speed relative to the head (arm work, not walking), m/s
# - head floor speed: horizontal head speed (walking about the room), m/s
# - head rise rate: upward head travel per second (squats, ducks), m/s; descents are free
# Every position passes a backlash ("rope") filter first: only travel beyond SLACK counts, so tracking jitter, a shaky
# player's tremor (the puppet's 3 cm RMS reads ~1.5, idle) and the head's walking bob add nothing, while a real movement
# (a punch, a swing, a step) loses just the slack at each turn. Sampled at 30 Hz so a quick punch's path isn't cut short.
# Anchors, Ainsworth et al. 2011 Compendium of Physical Activities (Med Sci Sports Exerc 43(8):1575-81):
#   standing quietly 1.3 (REST); walking 2.0-2.5 mph 2.8-3.0 (WALK: +1.7 per m/s); boxing, punching bag 5.5 and
#   sparring 7.8 (ARM: about 1.0 and 1.6 m/s mean hand speed after the slack); calisthenics (squats, jumping jacks), vigorous 8.0.
#   Arm-only work tops out at sparring (ARM_MAX): arm-cranking peaks well below leg work, and chopping wood runs about
#   4.5-8. No real session has checked these yet, so the arm term errs low.
# LIFT is physics, not a fit: raising the body at v m/s costs g*v W/kg of work at ~25% muscular efficiency, and 1 MET
# is ~1.17 W/kg; full squats (head 0.5 m down) every 2 s give ~8, the Compendium's 8.0.
# kcal/min = MET * 3.5 * kg / 200 (ACSM). Zones: sedentary < 1.5 (Tremblay et al. 2017, SBRN), light < 3,
# moderate < 6, vigorous >= 6 (2018 Physical Activity Guidelines for Americans).

const SAMPLE := 1.0 / 30.0
const REST := 1.3
const ARM := 4.0
const ARM_MAX := 6.0
const WALK := 1.7
const LIFT := 9.81 / 0.25 / 1.17
const MAX := 14.0
# Rope lengths: tremor and jitter up to a few cm (hands, head across the floor), and the head's 4-5 cm walking bob.
const SLACK := 0.05
const BOB := 0.04
# Seconds the shown MET averages over: steady enough to read, quick enough that the zone follows a 3-minute interval.
const SMOOTH := 3.0
const ZONES := [[1.5, "idle"], [3.0, "light"], [6.0, "moderate"], [INF, "vigorous"]]
# Guideline activity (the 150 minutes a week): moderate and up.
const ACTIVE := 3.0
# A held crouch (crouch_hold): nothing for the first CROUCH_FREE m below standing (posture, a glance down), rising
# evenly to CROUCH_MET above rest at CROUCH_FULL (thighs near parallel). Isometric squat holds aren't in the Compendium;
# CROUCH_MET puts a full held squat near 4 MET, below moving squats (8.0) and about the Compendium's moderate
# calisthenics (3.8). A guess: about 50% sure it is within 1 MET.
const CROUCH_FREE := 0.05
const CROUCH_FULL := 0.5
const CROUCH_MET := 2.7

var weight_kg := 75.0
var met := REST
var peak := REST
var kcal := 0.0
var seconds := 0.0
var met_seconds := 0.0
var zones := {"light": 0.0, "moderate": 0.0, "vigorous": 0.0}
# Each motion term's MET above rest, smoothed like `met` and kept under a hint; "hint" is the hint's, above rest.
var parts := {"arm": 0.0, "walk": 0.0, "lift": 0.0, "hint": 0.0}
# What the motion model alone says, smoothed like `met`, hinted or not (an app blending its own estimate reads this).
var motion_met := REST
# Filtered positions: "head" (floor plane), "rise" (head height), and one per tracked hand relative to the head.
var ropes := {}


static func zone(m: float) -> String:
	for z in ZONES:
		if m < z[0]:
			return z[1]
	return ZONES[-1][1]


# METs above rest for holding the head `depth_m` below standing height (for an app that knows the standing height).
static func crouch_hold(depth_m: float) -> float:
	return CROUCH_MET * clampf((depth_m - CROUCH_FREE) / (CROUCH_FULL - CROUCH_FREE), 0.0, 1.0)


static func kcal_per_min(m: float, kg: float) -> float:
	return m * 3.5 * kg / 200.0


# Moves the rope's end `key` toward `to` and returns how far it went; a new end starts where it is.
func pull(key: String, to: Vector3, slack: float) -> float:
	if not ropes.has(key):
		ropes[key] = to
		return 0.0
	var gap: Vector3 = to - ropes[key]
	if gap.length() <= slack:
		return 0.0
	var moved := gap.length() - slack
	ropes[key] += gap.normalized() * moved
	return moved


# One sample: head and the tracked hands' positions in tracking space (a hand missing = untracked). `hint` > 0 is an
# app's own MET estimate and replaces the motion model.
func sample(dt: float, head: Vector3, hands: Dictionary, hint := 0.0) -> void:
	var walk := pull("head", Vector3(head.x, 0, head.z), SLACK) / dt
	var before: float = ropes.get("rise", head).y
	pull("rise", Vector3(0, head.y, 0), BOB)
	var rise := maxf(ropes.rise.y - before, 0.0) / dt
	var arm := 0.0
	for side in ["left", "right"]:
		if not hands.has(side):
			ropes.erase(side)
			continue
		arm += pull(side, hands[side] - head, SLACK) / dt / 2.0
	var terms := {"arm": minf(ARM * arm, ARM_MAX), "walk": WALK * walk, "lift": LIFT * rise, "hint": maxf(hint - REST, 0.0)}
	var motion := minf(REST + terms.arm + terms.walk + terms.lift, MAX)
	var now := hint if hint > 0 else motion
	var k := minf(dt / SMOOTH, 1.0)
	met += (now - met) * k
	motion_met += (motion - motion_met) * k
	for t in terms:
		parts[t] += (terms[t] - parts[t]) * k
	peak = maxf(peak, met)
	seconds += dt
	met_seconds += now * dt
	kcal += kcal_per_min(now, weight_kg) * dt / 60.0
	var z := zone(met)
	if zones.has(z):
		zones[z] += dt


# Seconds out of idle: light and up.
func moving_s() -> float:
	return zones.light + zones.moderate + zones.vigorous


func summary() -> Dictionary:
	return {"duration_s": roundf(seconds), "active_s": roundf(zones.moderate + zones.vigorous),
			"light_s": roundf(zones.light), "kcal": snappedf(kcal, 0.1),
			"active_kcal": snappedf(maxf(kcal - kcal_per_min(REST, weight_kg) * seconds / 60.0, 0.0), 0.1),
			"avg_met": snappedf(met_seconds / maxf(seconds, 1e-6), 0.01), "peak_met": snappedf(peak, 0.01),
			"zones": zones.keys().reduce(func(d: Dictionary, k: String) -> Dictionary:
				d[k] = roundf(zones[k])
				return d, {}), "weight_kg": weight_kg}
