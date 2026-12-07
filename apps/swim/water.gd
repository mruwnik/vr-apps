class_name SwimBody
extends RefCounted

# The swimmer as a point at the shoulders, in the world (water surface at y = 0). Quadratic drag much lower along
# the heading than across it (a swimmer is a streamlined hull), buoyancy that floats the shoulders at the surface,
# and the breath held while the eyes are under. Each axis integrates its drag implicitly, so the result does not
# depend on the tick rate.

# Body plus the water it carries along (added mass).
const MASS := 95.0
# Drag F = k v^2 per axis; along the body about the active drag of a recreational swimmer (Toussaint: ~30 v^2).
const DRAG_ALONG := 30.0
const DRAG_ACROSS := 160.0
const DRAG_UP := 160.0
# Near the surface buoyancy is a spring around floating level; deeper, the lungs' lift (up to FLOAT_N).
const SPRING := 400.0
const FLOAT_N := 25.0
const DIVE_N := 60.0
# Out of breath: a gentle rise (about 0.55 m/s), not a yank.
const SURFACE_N := 50.0
const REFILL_S := 3.0
const OUT_OF_BREATH_SCORE_S := 5.0

var pos := Vector3.ZERO
var vel := Vector3.ZERO
var heading := 0.0
var breath := 1.0
var hold_s := 30.0
var score := 0.0
# Out of breath: diving is off and the body rises until the eyes are out.
var surfacing := false
var speed_cap := 2.0


func forward() -> Vector3:
	return Vector3(-sin(heading), 0.0, -cos(heading))


func lift(dive: bool) -> float:
	if surfacing:
		return SURFACE_N
	if dive:
		return -DIVE_N
	return clampf(-pos.y * SPRING, -SPRING, FLOAT_N)


# thrust: the water's push on the hands (N, world); eye_y: the eyes' height over the surface (m).
func step(dt: float, thrust: Vector3, dive: bool, eye_y: float) -> void:
	var along := forward()
	var across := Vector3.UP.cross(along)
	var f := thrust + Vector3(0.0, lift(dive), 0.0)
	var v := Vector3(vel.dot(along), vel.dot(across), vel.y)
	var fa := Vector3(f.dot(along), f.dot(across), f.y)
	var k := Vector3(DRAG_ALONG, DRAG_ACROSS, DRAG_UP)
	for i in 3:
		var w := v[i] + fa[i] / MASS * dt
		v[i] = w / (1.0 + k[i] / MASS * absf(w) * dt)
	vel = along * v.x + across * v.y + Vector3.UP * v.z
	var flat := Vector3(vel.x, 0.0, vel.z)
	if flat.length() > speed_cap:
		vel = flat.normalized() * speed_cap + Vector3.UP * vel.y
	pos += vel * dt
	breathe(dt, eye_y)


func breathe(dt: float, eye_y: float) -> void:
	if eye_y >= 0.0:
		breath = minf(breath + dt / REFILL_S, 1.0)
		surfacing = false
		return
	breath = maxf(breath - dt / hold_s, 0.0)
	if breath > 0.0:
		return
	surfacing = true
	score = maxf(score - OUT_OF_BREATH_SCORE_S * dt, 0.0)
