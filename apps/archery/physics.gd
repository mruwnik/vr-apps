class_name ArcheryPhysics

const GRAVITY := 9.81
const AIR_DENSITY := 1.2
const DT := 1.0 / 900.0
const MAX_FLIGHT_S := 60.0
const LB_TO_N := 4.448222
const IN_TO_M := 0.0254
const GRAIN_TO_KG := 64.79891e-6
const FPS_TO_MS := 0.3048
const ENERGY_STEPS := 200

const TARGET_CENTRE_HEIGHT := 1.3
const BUTT_SIZE := 1.3
const BUTT_THICKNESS := 0.1


# Gusts are an Ornstein-Uhlenbeck perturbation of the mean wind. gust_ratio = 0 disables them.
class Wind:
	extends RefCounted

	var mean := Vector3.ZERO
	var gust := Vector3.ZERO
	var gust_ratio := 0.25
	var tau := 2.0
	var rng := RandomNumberGenerator.new()

	func step(dt: float) -> void:
		var sigma := gust_ratio * mean.length()
		if sigma == 0.0:
			gust = Vector3.ZERO
			return
		var kick := Vector3(rng.randfn(), rng.randfn(), rng.randfn())
		gust += -gust / tau * dt + sigma * sqrt(2.0 * dt / tau) * kick

	func value() -> Vector3:
		return mean + gust


# Meteorological "from" bearing: 0 = from -Z (blows toward +Z), 90 = from +X (blows toward -X).
static func wind_vector(speed: float, from_deg: float) -> Vector3:
	var a := deg_to_rad(from_deg)
	return Vector3(-sin(a), 0.0, cos(a)) * speed


# --- bow ---

static func force(bow: Dictionary, x: float) -> float:
	var stroke: float = bow.power_stroke_m
	var u := clampf(x, 0.0, bow.max_stroke_m) / stroke
	var w: float = bow.peak_n
	match bow.type:
		"longbow":
			return w * u * (1.0 + 0.15 * pow(u, 4.0)) / 1.15
		"recurve":
			return w * pow(u, 0.8)
		"horsebow":
			return w * pow(u, 0.7)
		"compound":
			if u < 0.35:
				return w * u / 0.35
			if u < 0.85:
				return w
			return w * lerpf(1.0, 1.0 - bow.letoff, (u - 0.85) / 0.15)
	push_error("unknown bow type %s" % bow.type)
	return 0.0


# Trapezoid integral of force from 0 to x. Past max draw the draw is clamped, so energy stops growing.
static func energy(bow: Dictionary, x: float) -> float:
	var top := clampf(x, 0.0, bow.max_stroke_m)
	var h := top / ENERGY_STEPS
	var sum := 0.5 * (force(bow, 0.0) + force(bow, top))
	for i in range(1, ENERGY_STEPS):
		sum += force(bow, h * i)
	return sum * h


# The virtual mass is the share of bow limb and string that has to be accelerated with the arrow.
static func launch_speed(bow: Dictionary, x: float, arrow_mass_kg: float) -> float:
	var virtual_kg: float = bow.virtual_mass_kg
	var ke := energy(bow, x) * arrow_mass_kg / (arrow_mass_kg + virtual_kg)
	return sqrt(2.0 * ke / arrow_mass_kg)


# --- flight ---

static func accel(vel: Vector3, arrow: Dictionary, wind: Vector3) -> Vector3:
	var rel := vel - wind
	var area := PI * pow(arrow.diameter_m * 0.5, 2.0)
	var drag: Vector3 = -0.5 * AIR_DENSITY * rel.length() * arrow.cd * area * rel / arrow.mass_kg
	return drag + Vector3(0.0, -GRAVITY, 0.0)


static func initial_state(pos: Vector3, vel: Vector3) -> Dictionary:
	return {"pos": pos, "vel": vel, "t": 0.0}


static func step(state: Dictionary, dt: float, arrow: Dictionary, wind: Vector3) -> Dictionary:
	var p: Vector3 = state.pos
	var v: Vector3 = state.vel
	var k1v := accel(v, arrow, wind)
	var k1p := v
	var k2v := accel(v + k1v * dt * 0.5, arrow, wind)
	var k2p := v + k1v * dt * 0.5
	var k3v := accel(v + k2v * dt * 0.5, arrow, wind)
	var k3p := v + k2v * dt * 0.5
	var k4v := accel(v + k3v * dt, arrow, wind)
	var k4p := v + k3v * dt
	return {
		"pos": p + (k1p + 2.0 * k2p + 2.0 * k3p + k4p) * dt / 6.0,
		"vel": v + (k1v + 2.0 * k2v + 2.0 * k3v + k4v) * dt / 6.0,
		"t": state.t + dt,
	}


static func fly(pos: Vector3, vel: Vector3, arrow: Dictionary, wind: Vector3, until: Callable, dt := DT) -> Array[Dictionary]:
	var state := initial_state(pos, vel)
	var states: Array[Dictionary] = [state]
	while not until.call(state) and state.t < MAX_FLIGHT_S:
		state = step(state, dt, arrow, wind)
		states.append(state)
	return states


# Position where the trajectory crosses y = 0, interpolated linearly between the last two states.
static func landing(states: Array[Dictionary]) -> Vector3:
	var last: Dictionary = states[-1]
	if states.size() < 2 or last.pos.y >= 0.0:
		return last.pos
	var prev: Dictionary = states[-2]
	var f: float = prev.pos.y / (prev.pos.y - last.pos.y)
	return prev.pos.lerp(last.pos, f)


# Visual only: the arrow axis relaxes toward the relative airflow direction.
static func relax_axis(axis: Vector3, vel: Vector3, wind: Vector3, dt: float, tau: float) -> Vector3:
	var rel := vel - wind
	if rel.is_zero_approx():
		return axis
	return axis.slerp(rel.normalized(), 1.0 - exp(-dt / tau))


# --- target ---

static func face_for_distance(distance_m: float) -> float:
	if distance_m >= 70.0:
		return 1.22
	if distance_m >= 30.0:
		return 0.8
	return 0.4


static func score(face_m: float, hit_offset: Vector2) -> int:
	var ring := face_m / 20.0
	return maxi(0, 10 - int(floor(hit_offset.length() / ring)))


static func is_x(face_m: float, hit_offset: Vector2) -> bool:
	return hit_offset.length() < face_m / 40.0
