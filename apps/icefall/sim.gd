class_name IcefallSim
extends RefCounted

# The climb, in the wearer's room frame ("body"): the world is that frame shifted by `lift`, which pulls on anchored
# axes and stands on kicked crampons push up the wall. The wall is the plane z = WALL_Z facing +Z, in world and body
# alike: lift has no z until the top-out steps onto the plateau. Rates are per second and moves are deltas, so the
# tick rate doesn't matter.

const WALL_Z := -0.55
const WALL_HALF_W := 2.0
# The axe frame as woodcut's: -Z up the shaft from the fist, the pick toward -X.
const GRIP := Controls.VIVE_GRIP.basis * Basis(Vector3.BACK, PI / 2.0)
const SHAFT_M := 0.5
const PICK_M := 0.17
const TIP_LOCAL := Vector3(-PICK_M, 0.0, -SHAFT_M)
# Shaft up, pick into the wall: the axe as it lands.
const AXE_UP := Basis(Vector3(0, 0, 1), Vector3(-1, 0, 0), Vector3(0, -1, 0))
const MAX_INCIDENCE_DEG := 60.0
const MAX_PICK_DEG := 50.0
const REARM_M := 0.03
const GRAB_GRACE_S := 0.5
const CRACK_S := 1.5
const KICK_MPS := 0.8
const KICK_WINDOW_S := 0.1
const FEET_REACH_M := 0.6
const ROPE_M := 1.0
const FALL_MPS := 3.0
const LET_GO_S := 0.15
# Crampons in, you balance a moment longer before toppling off.
const FEET_LET_GO_S := 0.5
const FLOOR_EPS := 0.02
const STRAIGHT_M := 0.35
const PUMP_REST := -0.3
const PUMP_RECOVER := -0.08
const PUMP_HANG := 0.02
const PUMP_BENT := 0.07
const ONE_AXE := 2.0
const FEET_SHARE := 0.5
const PUMP_RESET := 0.5
const FALL_PENALTY := 100
# Effort on the wall beyond what head and wand motion show (standing in the room, no body weight on the arms):
# holding still, moving, at par pace (8 m a minute, every route's par: a pull and squat-stand every ~6 s), and a cap
# where unloaded arm work tops out.
const STILL_MPS := 0.05
const PAR_MPS := 8.0 / 60.0
const STILL_MET := 2.5
const WALL_MET := 3.5
const PAR_MET := 5.5
const MAX_MET := 6.0
# Topping out steps you back from the lip onto the plateau, at walking pace.
const TOP_STEP_M := 1.2
const TOP_STEP_MPS := 1.0
# On the plateau, a swing at a sign picks what's next, once you've stood there this long.
const TOP_REST_S := 2.0
const SIGN_MPS := 2.0
const SIGN_HALF := Vector2(0.3, 0.2)
# Waist high, a chop down, clear of GameFlow's prompt at eye height.
const SIGNS := {"again": Vector3(-0.35, 1.15, -0.65), "next": Vector3(0.35, 1.15, -0.65)}
# Each a different read: ribbon is the lesson (one brittle patch beside the line), curtain zig-zags between brittle
# bands that each leave one side clear, pillar has a brittle bulge in the middle to go round and rests every 5 m,
# cascade is the long one that ends the session. Pars are about 1.5x the ideal puppet's time.
const ROUTES := [
	{"name": "ribbon", "height": 6.0, "par_s": 45.0, "brittle": [Rect2(0.7, 3.0, 0.8, 0.9)], "ledges": []},
	{"name": "curtain", "height": 12.0, "par_s": 90.0, "brittle": [Rect2(-1.6, 2.6, 1.8, 0.9), Rect2(-0.2, 5.6, 1.8, 0.9),
			Rect2(-1.6, 9.2, 1.8, 0.9)], "ledges": [4.0, 8.0]},
	{"name": "pillar", "height": 20.0, "par_s": 150.0, "brittle": [Rect2(-0.6, 2.6, 1.2, 1.0), Rect2(-1.6, 7.0, 1.3, 1.6),
			Rect2(0.3, 11.5, 1.3, 1.6), Rect2(-0.7, 16.5, 1.4, 1.0)], "ledges": [5.0, 10.0, 15.0]},
	{"name": "cascade", "height": 30.0, "par_s": 230.0, "brittle": [Rect2(-1.6, 3.0, 1.8, 1.0), Rect2(-0.2, 8.0, 1.8, 1.2),
			Rect2(-0.7, 13.0, 1.4, 1.2), Rect2(-0.6, 19.0, 1.2, 1.0), Rect2(-0.2, 24.0, 1.8, 1.2)], "ledges": [10.0, 20.0],
			"steep": [Rect2(-2.0, 14.0, 4.0, 4.0), Rect2(-2.0, 25.0, 4.0, 3.5)]},
]

var route_index := 0
var route: Dictionary
var bite_mps := 3.0
var max_mps := 2.0
var fall_mps := FALL_MPS

var lift := Vector3.ZERO
# ready (before the first bite), climbing, falling, rope (hanging on it), top.
var state := "ready"
var axes := {}
var feet := false
var feet_at := 0.0
var feet_x := 0.0
var pump := 0.0
var pumped := false
var falls := 0
var time_s := 0.0
var peak_m := 0.0
var score := 0
var climbed_m := 0.0
var fall_to := 0.0
var unsupported_s := 0.0
var head_trail: Array = []
var clock := 0.0
var top_s := 0.0
# A workout circuit's break or end card: the climb holds still.
var quieted := false
# Summed over the routes topped since the session began; it ends once every route is topped.
var session := {}


func _init(p_route := 0) -> void:
	new_session()
	restart(p_route)


func new_session() -> void:
	session = {"topped": [], "time_s": 0.0, "falls": 0, "climbed_m": 0.0}


func session_done() -> bool:
	return ROUTES.all(func(r: Dictionary) -> bool: return session.topped.has(r.name))


func restart(p_route := route_index) -> void:
	route_index = clampi(p_route, 0, ROUTES.size() - 1)
	route = ROUTES[route_index]
	lift = Vector3.ZERO
	state = "ready"
	axes = {"left": fresh_axe(), "right": fresh_axe()}
	feet = false
	pump = 0.0
	pumped = false
	falls = 0
	time_s = 0.0
	peak_m = 0.0
	score = 0
	climbed_m = 0.0
	unsupported_s = 0.0
	head_trail.clear()


static func fresh_axe() -> Dictionary:
	return {"stuck": false, "at": Vector3.ZERO, "basis": Basis.IDENTITY, "held": false, "grace": 0.0, "crack": INF,
			"tip": Vector3.INF, "armed": true, "grip": Vector3.INF}


static func axe_basis(hand: Transform3D) -> Basis:
	return (hand.basis * GRIP).orthonormalized()


static func tip_of(hand: Transform3D) -> Vector3:
	return hand.origin + hand.basis * GRIP * TIP_LOCAL


# Where a hand holding an axe of this pose has its pick tip at `tip`.
static func hand_for_tip(tip: Vector3, axe := AXE_UP) -> Transform3D:
	return Transform3D(axe * GRIP.inverse(), tip - axe * TIP_LOCAL)


# Moves the climber and the grips they hold.
func shift(by: Vector3) -> void:
	lift += by
	for a: Dictionary in axes.values():
		a.grip += by if a.grip != Vector3.INF else Vector3.ZERO


# Where set crampons bite the ice, in the world.
func feet_spot() -> Vector3:
	return Vector3(feet_x, feet_at + 0.1, WALL_Z)


func floor_below(y: float) -> float:
	return route.ledges.reduce(func(f: float, l: float) -> float: return l if l <= y + FLOOR_EPS and l > f else f, 0.0)


func on_floor() -> bool:
	return lift.y - floor_below(lift.y) < FLOOR_EPS


func brittle_at(world: Vector3) -> bool:
	return route.brittle.any(func(r: Rect2) -> bool: return r.has_point(Vector2(world.x, world.y)))


func steep_at(world: Vector3) -> bool:
	return route.get("steep", []).any(func(r: Rect2) -> bool: return r.has_point(Vector2(world.x, world.y)))


func on_steep() -> bool:
	return anchored().any(func(s: String) -> bool: return steep_at(axes[s].at))


func anchored() -> Array:
	return ["left", "right"].filter(func(s: String) -> bool: return axes[s].stuck and axes[s].held)


# Out of quiet, a swing is measured from where the axe is then, not where it was.
func quiet(on: bool) -> void:
	quieted = on
	for a: Dictionary in axes.values():
		a.tip = Vector3.INF


# One frame. head and hands are body-frame poses, hold says which fists are closed, kick is a pad/stick step forward.
func tick(dt: float, head: Vector3, hands: Dictionary, hold: Dictionary, kick := false) -> Array:
	if quieted:
		return []
	clock += dt
	var events: Array = []
	if state == "top":
		top_s += dt
		lift.z = move_toward(lift.z, -TOP_STEP_M, TOP_STEP_MPS * dt)
		for side in ["left", "right"]:
			events.append_array(choose(side, hands[side], dt))
	else:
		for side in ["left", "right"]:
			events.append_array(swing(side, hands[side], dt))
			events.append_array(grip(side, hold.get(side, false), dt))
	if pump >= 1.0 and not pumped:
		pumped = true
		for side in ["left", "right"]:
			release(side)
		events.append({"kind": "pumped"})
	if pumped and pump < PUMP_RESET:
		pumped = false
	var on := anchored()
	events.append_array(crampons(dt, head, kick))
	if state == "falling":
		events.append_array(fall(dt))
	elif state != "top":
		climb(dt, hands, on)
		events.append_array(support(dt, on))
	pump = clampf(pump + pump_rate(on, head, hands) * dt, 0.0, 1.0)
	if state not in ["ready", "top"]:
		time_s += dt
	peak_m = maxf(peak_m, lift.y)
	if state != "top" and lift.y >= route.height:
		events.append_array(top_out())
	return events


func swing(side: String, hand: Transform3D, dt: float) -> Array:
	var a: Dictionary = axes[side]
	var tip := tip_of(hand) + lift
	var from: Vector3 = a.tip
	a.tip = tip
	if a.stuck or state == "falling" or from == Vector3.INF:
		return []
	if tip.z > WALL_Z + REARM_M:
		a.armed = true
	if not a.armed or from.z <= WALL_Z or tip.z > WALL_Z:
		return []
	a.armed = false
	var at := from.lerp(tip, (from.z - WALL_Z) / (from.z - tip.z))
	if absf(at.x) > WALL_HALF_W:
		return []
	var vel := (tip - from) / dt
	var pick := axe_basis(hand) * Vector3.LEFT
	var why := ""
	if pumped:
		why = "pumped"
	elif vel.length() < bite_mps:
		why = "weak"
	elif rad_to_deg(vel.angle_to(Vector3.FORWARD)) > MAX_INCIDENCE_DEG:
		why = "glancing"
	elif rad_to_deg(pick.angle_to(Vector3.FORWARD)) > MAX_PICK_DEG:
		why = "angle"
	if why:
		return [{"kind": "skid", "why": why, "side": side, "at": at, "mps": vel.length()}]
	a.stuck = true
	a.at = at
	a.basis = axe_basis(hand)
	a.grace = GRAB_GRACE_S
	a.crack = CRACK_S if brittle_at(at) else INF
	if state in ["ready", "rope"]:
		state = "climbing"
	return [{"kind": "bite", "side": side, "at": at, "mps": vel.length(), "brittle": a.crack < INF}]


# A stuck axe holds while its fist stays closed; never gripped it comes loose, let go it comes out, loaded in
# brittle ice it cracks out.
func grip(side: String, hold: bool, dt: float) -> Array:
	var a: Dictionary = axes[side]
	if not a.stuck:
		a.held = false
		return []
	if a.held and not hold:
		release(side)
		return [{"kind": "released", "side": side}]
	a.held = hold
	if not hold:
		a.grace -= dt
		if a.grace <= 0.0:
			release(side)
			return [{"kind": "loose", "side": side}]
		return []
	a.crack -= dt
	if a.crack <= 0.0:
		release(side)
		return [{"kind": "crack", "side": side, "at": a.at}]
	return []


func release(side: String) -> void:
	axes[side].grip = Vector3.INF
	axes[side].stuck = false
	axes[side].held = false
	axes[side].armed = false


func crampons(dt: float, head: Vector3, kick: bool) -> Array:
	head_trail.append([clock, head])
	while head_trail.size() > 2 and clock - head_trail[1][0] >= KICK_WINDOW_S:
		head_trail.pop_front()
	if feet and lift.y - feet_at > FEET_REACH_M:
		feet = false
		return [{"kind": "feet_off"}]
	if feet or state in ["falling", "top"]:
		return []
	var span: float = clock - head_trail[0][0]
	var lunge: bool = span >= KICK_WINDOW_S - dt / 2.0 and (head_trail[0][1].z - head.z) / span >= KICK_MPS
	if not (kick or lunge):
		return []
	feet = true
	feet_at = lift.y
	feet_x = lift.x + head.x
	return [{"kind": "feet", "at": feet_spot()}]


# An anchored fist stays where it closed on its axe: the world moves opposite to the fists in the room (their mean),
# no further than they do. Standing on something (crampons, a ledge, the ground) you can't be let down by the
# arms, and you can't go through a floor: fists pushing that way leave their grips, which follow them.
func climb(dt: float, hands: Dictionary, on: Array) -> void:
	for side in on:
		if axes[side].grip == Vector3.INF:
			axes[side].grip = hands[side].origin + lift
	if on.is_empty():
		return
	var want: Vector3 = on.reduce(func(sum: Vector3, s: String) -> Vector3: return sum + axes[s].grip - hands[s].origin,
			Vector3.ZERO) / on.size()
	want.z = lift.z
	var held := want
	if feet or on_floor():
		held.y = maxf(held.y, lift.y)
	held.y = maxf(held.y, floor_below(lift.y))
	held.x = clampf(held.x, -WALL_HALF_W + 0.5, WALL_HALF_W - 0.5)
	for side in on:
		axes[side].grip += held - want
	var before := lift.y
	lift += (held - lift).limit_length(max_mps * dt)
	climbed_m += maxf(lift.y - before, 0.0)


func support(dt: float, on: Array) -> Array:
	if not on.is_empty():
		state = "climbing" if state == "rope" else state
		unsupported_s = 0.0
		return []
	if on_floor() or state in ["rope", "ready"]:
		unsupported_s = 0.0
		return []
	unsupported_s += dt
	if unsupported_s < (FEET_LET_GO_S if feet else LET_GO_S):
		return []
	state = "falling"
	falls += 1
	feet = false
	fall_to = maxf(floor_below(lift.y), lift.y - ROPE_M)
	return [{"kind": "fall", "from": lift.y, "to": fall_to}]


func fall(dt: float) -> Array:
	lift.y = move_toward(lift.y, fall_to, fall_mps * dt)
	if lift.y > fall_to:
		return []
	unsupported_s = 0.0
	state = "climbing" if on_floor() else "rope"
	return [{"kind": "caught", "on": state}]


func pump_rate(on: Array, head: Vector3, hands: Dictionary) -> float:
	if on.is_empty():
		return PUMP_REST
	var standing := feet or on_floor()
	# Steep ice leans out over you: standing on both axes is no rest there.
	if on.size() == 2 and standing and not on_steep():
		return PUMP_RECOVER
	var above: float = on.reduce(func(sum: float, s: String) -> float: return sum + hands[s].origin.y - head.y, 0.0) / on.size()
	var bend := clampf((STRAIGHT_M - above) / STRAIGHT_M, 0.0, 1.0)
	return lerpf(PUMP_HANG, PUMP_BENT, bend) * (ONE_AXE if on.size() == 1 else 1.0) * (FEET_SHARE if standing else 1.0)


func top_out() -> Array:
	state = "top"
	top_s = 0.0
	lift.y = route.height
	for side in ["left", "right"]:
		release(side)
	score = running_score()
	session.topped.append(route.name)
	session.time_s += time_s
	session.falls += falls
	session.climbed_m += climbed_m
	return [{"kind": "top", "score": score, "time_s": time_s}]


# Where a sign stands in the world, in front of the plateau's top-out spot.
func sign_at(what: String) -> Vector3:
	return Vector3(lift.x, route.height, -TOP_STEP_M) + SIGNS[what]


func choose(side: String, hand: Transform3D, dt: float) -> Array:
	var a: Dictionary = axes[side]
	var tip := tip_of(hand) + lift
	var from: Vector3 = a.tip
	a.tip = tip
	if from == Vector3.INF or top_s < TOP_REST_S:
		return []
	for what: String in SIGNS:
		var at := sign_at(what)
		if from.z <= at.z or tip.z > at.z:
			continue
		var hit := from.lerp(tip, (from.z - at.z) / (from.z - tip.z)) - at
		if absf(hit.x) <= SIGN_HALF.x and absf(hit.y) <= SIGN_HALF.y and (tip - from).length() >= SIGN_MPS * dt:
			return [{"kind": "choose", "what": what, "side": side}]
	return []


# gain: the recent rate of height gained (m/s). 0 off the wall.
func met(gain: float) -> float:
	if state not in ["climbing", "rope"] or (anchored().is_empty() and on_floor()):
		return 0.0
	if gain < STILL_MPS:
		return STILL_MET
	return minf(WALL_MET + (PAR_MET - WALL_MET) * gain / PAR_MPS, MAX_MET)


func pace_s() -> float:
	return lift.y / route.height * route.par_s - time_s


func running_score() -> int:
	return maxi(0, roundi(1000.0 * (route_index + 1) + (route.par_s - time_s) * 10.0) - falls * FALL_PENALTY)


func status() -> Dictionary:
	return {"route": route.name, "state": state, "height_m": snappedf(lift.y, 0.01), "top_m": route.height,
			"time_s": snappedf(time_s, 0.1), "pump": snappedf(pump, 0.01), "falls": falls, "feet": feet,
			"left": axe_word("left"), "right": axe_word("right"), "score": score if state == "top" else null,
			"climbed_m": snappedf(climbed_m, 0.01)}


func axe_word(side: String) -> String:
	var a: Dictionary = axes[side]
	return "free" if not a.stuck else ("anchored" if a.held else "stuck")
