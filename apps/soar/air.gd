class_name SoarAir
extends RefCounted

# The air the bird flies in: density, a steady horizontal wind, thermals and ridge lift over `terrain`.
# Thermals: a Gaussian core with a ring of sink around it (after Allen 2006, NASA TM-2006-213480, simplified),
# rising from the ground to cloudbase, leaning downwind with height, and living for `life` seconds with a fade in
# and out. Ridge lift: the wind follows the slope, so at the surface w = wind . grad(h), decaying with height above
# the ground over a ridge-sized scale (potential flow over a ridge falls off on the scale of its width).

const SINK_RING := 0.15
const RING_AT := 1.8
const RING_W := 0.6
const GROUND_RAMP_M := 120.0
const FADE_S := 60.0
const RIDGE_DECAY_M := 220.0
const AREA_M := 3000.0
const LEAN := 0.35

var density := 1.225
var wind := Vector3.ZERO
var terrain: SoarTerrain
var cloudbase := 1500.0
var thermals: Array = []
var thermal_count := 0
var thermal_strength := 2.5
var rng := RandomNumberGenerator.new()


func _init(p_terrain: SoarTerrain = null, seed_value := 11) -> void:
	terrain = p_terrain
	rng.seed = seed_value


func ground(x: float, z: float) -> float:
	return terrain.height(x, z) if terrain else -INF


func spawn_thermal() -> Dictionary:
	var x := rng.randf_range(-AREA_M, AREA_M)
	var z := rng.randf_range(-AREA_M, AREA_M * 0.5)
	var t := {"x": x, "z": z, "radius": rng.randf_range(50.0, 110.0), "strength": thermal_strength * rng.randf_range(0.6, 1.4),
			"age": 0.0, "life": rng.randf_range(600.0, 1200.0)}
	t.base = ground(x, z) if terrain else 0.0
	return t


# Fresh thermals at random points of their lives.
func reset() -> void:
	thermals = []
	for i in thermal_count:
		var t := spawn_thermal()
		t.age = rng.randf_range(0.0, 0.8) * t.life
		thermals.append(t)


# Ages the thermals; a dead one is replaced by a newborn elsewhere.
func step(dt: float) -> void:
	for t: Dictionary in thermals:
		t.age += dt
	thermals = thermals.filter(func(t: Dictionary) -> bool: return t.age < t.life).slice(0, thermal_count)
	while thermals.size() < thermal_count:
		thermals.append(spawn_thermal())


func fade(t: Dictionary) -> float:
	return clampf(t.age / FADE_S, 0.0, 1.0) * clampf((t.life - t.age) / FADE_S, 0.0, 1.0)


# Centre of a thermal's core at height y: it leans downwind as the air rises. Drifting with the full wind for the
# time the core's air takes to rise would lean it ~70 deg in the default 7 m/s; columns rooted on a hot spot lean less,
# and a cloud kilometres downwind of its lift is no cue, so the drift is LEAN of that.
func core(t: Dictionary, y: float) -> Vector2:
	var rise := LEAN * maxf(y - t.base, 0.0) / maxf(t.strength, 0.5)
	return Vector2(t.x + wind.x * rise, t.z + wind.z * rise)


func thermal_lift(t: Dictionary, p: Vector3) -> float:
	var agl: float = p.y - t.base
	if agl <= 0.0 or p.y > cloudbase:
		return 0.0
	var r: float = Vector2(p.x, p.z).distance_to(core(t, p.y)) / t.radius
	var shape := exp(-r * r) - SINK_RING * exp(-pow((r - RING_AT) / RING_W, 2.0))
	var height := smoothstep(0.0, GROUND_RAMP_M, agl) * (1.0 - smoothstep(0.85 * cloudbase, cloudbase, p.y))
	return t.strength * fade(t) * height * shape


func ridge_lift(p: Vector3) -> float:
	if terrain == null:
		return 0.0
	var agl := maxf(p.y - terrain.smooth(p.x, p.z), 0.0)
	var g := terrain.gradient(p.x, p.z)
	# Along a slope of gradient g the surface flow climbs at sin(atan |g|): never faster than the wind itself.
	return (wind.x * g.x + wind.z * g.y) / sqrt(1.0 + g.length_squared()) * exp(-agl / RIDGE_DECAY_M)


func updraft(p: Vector3) -> float:
	var w := ridge_lift(p)
	for t: Dictionary in thermals:
		w += thermal_lift(t, p)
	return w


func wind_at(p: Vector3) -> Vector3:
	return wind + Vector3(0.0, updraft(p), 0.0)
