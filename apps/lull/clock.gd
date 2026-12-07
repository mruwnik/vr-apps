class_name LullClock
extends RefCounted

# Time follows movement: the world steps by real dt times `scale`. The rig, hands and HUD stay in real time, which is
# why this is a clock of its own and not Engine.time_scale.

var min_scale := 0.05
var max_scale := 1.0
# m/s of head motion (or weighted hand motion) at which time runs at max_scale.
var full_speed := 1.5
# Below this, motion is tracking noise and sway.
var deadzone := 0.05
var gamma := 1.0
var hand_weight := 0.5
var rise_s := 0.05
var fall_s := 0.25
var scale := 0.05
# While something the player threw is in the air, the clock runs at least this fast, so a throw arrives in good time
# even if you stand still to watch it.
var throw_floor := 0.3


func speed(head: float, hand: float) -> float:
	return maxf(head, hand * hand_weight)


func target(v: float) -> float:
	var u := clampf((v - deadzone) / maxf(full_speed - deadzone, 1e-6), 0.0, 1.0)
	return lerpf(min_scale, max_scale, pow(u, gamma))


func update(dt: float, head: float, hand: float, throwing := false) -> float:
	var want := maxf(target(speed(head, hand)), throw_floor) if throwing else target(speed(head, hand))
	var tau := rise_s if want > scale else fall_s
	scale = lerpf(scale, want, 1.0 - exp(-dt / maxf(tau, 1e-4)))
	return scale


static func throw_in_flight(items: Array) -> bool:
	return items.any(func(it: Dictionary) -> bool: return it.thrown and it.state == "flying")
