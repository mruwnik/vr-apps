class_name SoarFlight
extends RefCounted

# Six-degree-of-freedom rigid body: each wing is ELEMENTS blade elements (quasi-steady section lift and drag with
# stall, SoarAero) at their quarter-chord points, plus a tail surface, an optional virtual fin (stability assist) and
# body drag. Moments come from where each force acts, so asymmetric wings roll and yaw the bird by themselves.
# Body frame: origin at the centre of gravity, -Z forward, +Y up, +X right. Integration: semi-implicit Euler in
# substeps of at most MAX_SUBSTEP (the roll mode's time constant is ~10 ms).

const ELEMENTS := 8
const MAX_SUBSTEP := 0.002
const TAIL_CL_MAX := 1.0
const TAIL_EFFICIENCY := 0.7
const SIDES := {"left": -1, "right": 1}
# Pitching moment (N m) per rad of pitch away from the held attitude, and per rad/s of pitch rate, at assist 1.
const HOLD_PITCH := 15.0
const HOLD_RATE := 3.0
const ATTITUDE_S := 6.0
# Roll moment (N m) per rad of bank and per rad/s of roll rate, at level 1.
const LEVEL_ROLL := 25.0
const LEVEL_RATE := 5.0

var species: SoarSpecies
var air: SoarAir
var pos := Vector3.ZERO
var vel := Vector3.ZERO
var basis := Basis.IDENTITY
# Angular velocity in the body frame, rad/s.
var omega := Vector3.ZERO
# Wing shapes (SoarWingMap.shape: span, sweep, dihedral, twist) and the elements they give, body frame.
var shapes := {}
var elements := {"left": [], "right": []}
# Tail incidence and twist (radians), from the rider's head.
var tail_pitch := 0.0
var tail_twist := 0.0
# Stability assist: a virtual fin of this share of the tail area, and a pitch damper that holds the attitude the bird
# has kept for the last ATTITUDE_S (a bird's reflexes against the phugoid, the slow swoop trading speed for height).
# 0 = the bird's own aerodynamics alone.
var assist := 0.0
var pitch_ref := 0.0
# Training wheels: a roll moment back toward wings-level, at this share of LEVEL_ROLL (0 = none).
var level := 0.0
var feather := 0.0
# Wind at the centre and both wing tips, world frame, sampled once per step.
var wind := {"centre": Vector3.ZERO, "left": Vector3.ZERO, "right": Vector3.ZERO}
var telemetry := {}


func _init(p_species: SoarSpecies, p_air: SoarAir = null) -> void:
	species = p_species
	air = p_air if p_air else SoarAir.new()
	feather = species.data.stroke_feather
	var spread := {"span": 1.0, "sweep": 0.0, "dihedral": 0.0, "twist": 0.0}
	set_wings(spread, spread, 0.0)


static func neutral() -> Dictionary:
	return {"span": 1.0, "sweep": 0.0, "dihedral": 0.0, "twist": 0.0}


# One wing's elements in the body frame: {pos, chord, normal, span_dir, area, flap}.
static func wing_elements(sp: SoarSpecies, shape: Dictionary, side: int) -> Array:
	var d := Vector3(side * cos(shape.dihedral) * cos(shape.sweep), sin(shape.dihedral), cos(shape.dihedral) * sin(shape.sweep))
	var root := Vector3(side * sp.root(), 0.0, sp.data.wing_behind_cg_m)
	var length: float = sp.semi_span() * shape.span
	var area: float = 0.5 * sp.data.wing_area_m2 * pow(shape.span, sp.data.fold_area_exponent)
	var taper: float = sp.data.chord_taper
	var mean_shape := 1.0 - taper / 3.0
	var forward := (Vector3.FORWARD - d * Vector3.FORWARD.dot(d)).normalized()
	var out := []
	for i in ELEMENTS:
		var eta := (i + 0.5) / ELEMENTS
		var chord_m := (1.0 - taper * eta * eta) / mean_shape * area / length
		var incidence: float = deg_to_rad(sp.data.incidence_deg - sp.data.washout_deg * eta) + shape.twist
		var chord := forward.rotated(d, side * incidence)
		out.append({"pos": root + d * length * eta, "chord": chord, "normal": d.cross(chord) * side, "span_dir": d,
				"area": chord_m * length / ELEMENTS, "flap": Vector3.ZERO})
	return out


# New wing shapes; dt (sim seconds since the last ones) turns the change into each element's stroke velocity.
func set_wings(left: Dictionary, right: Dictionary, dt: float) -> void:
	shapes = {"left": left, "right": right}
	for side in SIDES:
		var fresh := wing_elements(species, shapes[side], SIDES[side])
		var old: Array = elements[side]
		if dt > 0.0 and old.size() == fresh.size():
			for i in fresh.size():
				fresh[i].flap = (fresh[i].pos - old[i].pos) / dt
		elements[side] = fresh


func aspect(side: String) -> float:
	var span: float = 2.0 * (species.root() + species.semi_span() * shapes[side].span)
	var area := 0.0
	for e: Dictionary in elements[side]:
		area += e.area
	return span * span / (2.0 * area)


func tail_surface() -> Dictionary:
	var arm: float = species.data.tail_arm_m
	var twist := Basis(Vector3.BACK, tail_twist)
	var chord := twist * Vector3.FORWARD.rotated(Vector3.RIGHT, tail_pitch)
	var span_dir := twist * Vector3.RIGHT
	return {"pos": Vector3(0.0, 0.0, arm), "chord": chord, "normal": span_dir.cross(chord), "span_dir": span_dir,
			"area": species.data.tail_area_m2, "flap": Vector3.ZERO}


func fin_surface() -> Dictionary:
	return {"pos": Vector3(0.0, 0.0, species.data.tail_arm_m), "chord": Vector3.FORWARD, "normal": Vector3.RIGHT,
			"span_dir": Vector3.UP, "area": species.data.tail_area_m2 * assist, "flap": Vector3.ZERO}


func sample_wind() -> void:
	var tip := species.semi_span() + species.root()
	wind = {"centre": air.wind_at(pos), "left": air.wind_at(pos + basis * Vector3(-tip, 0, 0)),
			"right": air.wind_at(pos + basis * Vector3(tip, 0, 0))}


# Wind at a body-frame point, body frame: linear across the span between the tips and the centre.
func wind_body(p: Vector3, to_body: Basis) -> Vector3:
	var tip := species.semi_span() + species.root()
	var u := clampf(p.x / tip, -1.0, 1.0)
	var w: Vector3 = wind.centre.lerp(wind.right if u > 0.0 else wind.left, absf(u))
	return to_body * w


# Force and moment of one surface (body frame), and its angle of attack and separation for the telemetry.
func surface(e: Dictionary, v_body: Vector3, to_body: Basis, cl0: float, cl_max: float, cd0: float, aspect_ratio: float, eff: float) -> Dictionary:
	var flow: Vector3 = wind_body(e.pos, to_body) - (v_body + omega.cross(e.pos) + e.flap)
	flow -= e.span_dir * flow.dot(e.span_dir)
	var speed := flow.length()
	if speed < 1e-3 or e.area <= 0.0:
		return {"force": Vector3.ZERO, "moment": Vector3.ZERO, "alpha": 0.0, "stall": 0.0}
	var along := flow / speed
	# Feathers twist under the stroke's load (the hand wing pronates on the downstroke): a share of the inflow angle the
	# stroke adds is taken off the section's angle of attack.
	var stroke := atan2(-e.flap.dot(e.normal), maxf(v_body.length(), 1.0))
	var alpha := atan2(flow.dot(e.normal), -flow.dot(e.chord)) - feather * stroke
	var c := SoarAero.coefficients(alpha, cl0, cl_max, cd0, aspect_ratio, eff)
	var lift_dir: Vector3 = e.normal - along * e.normal.dot(along)
	lift_dir = lift_dir.normalized() if lift_dir.length() > 1e-4 else Vector3.ZERO
	var q: float = 0.5 * air.density * speed * speed * e.area
	var force: Vector3 = q * (c.cl * lift_dir + c.cd * along)
	return {"force": force, "moment": e.pos.cross(force), "alpha": alpha, "stall": c.stall}


# Total force (world frame, gravity included) and moment (body frame); fills the telemetry.
func loads() -> Dictionary:
	var to_body := basis.inverse()
	var v_body := to_body * vel
	var d: Dictionary = species.data
	var force := Vector3.ZERO
	var moment := Vector3.ZERO
	var tele := {}
	for side in SIDES:
		var ar := aspect(side)
		var area := 0.0
		var alpha := 0.0
		var stall := 0.0
		var lift := 0.0
		for e: Dictionary in elements[side]:
			var s := surface(e, v_body, to_body, d.cl0, d.cl_max, d.wing_cd0, ar, d.span_efficiency)
			force += s.force
			moment += s.moment
			area += e.area
			alpha += s.alpha * e.area
			stall += s.stall * e.area
			lift += s.force.y
		tele[side] = {"alpha": alpha / area, "stall": stall / area, "lift": lift}
	var tail_area: float = d.tail_area_m2
	var tail_ar: float = d.tail_span_m * d.tail_span_m / tail_area
	for e: Dictionary in [tail_surface(), fin_surface()]:
		var s := surface(e, v_body, to_body, 0.0, TAIL_CL_MAX, d.wing_cd0, tail_ar, TAIL_EFFICIENCY)
		force += s.force
		moment += s.moment
	var air_body: Vector3 = wind_body(Vector3.ZERO, to_body) - v_body
	force += 0.5 * air.density * air_body.length() * air_body * d.body_frontal_m2 * d.body_cd
	tele.airspeed = air_body.length()
	if assist > 0.0:
		var pitch := asin(clampf(-basis.z.y, -1.0, 1.0))
		moment.x -= assist * (HOLD_PITCH * (pitch - pitch_ref) + HOLD_RATE * omega.x)
	if level > 0.0:
		moment.z -= level * (LEVEL_ROLL * asin(clampf(basis.x.y, -1.0, 1.0)) + LEVEL_RATE * omega.z)
	telemetry = tele
	return {"force": basis * force + Vector3(0.0, -species.weight(), 0.0), "moment": moment}


func step(dt: float) -> void:
	sample_wind()
	var n := maxi(1, ceili(dt / MAX_SUBSTEP))
	var h := dt / n
	var inertia := species.inertia()
	pitch_ref = lerpf(pitch_ref, asin(clampf(-basis.z.y, -1.0, 1.0)), 1.0 - exp(-dt / ATTITUDE_S))
	for i in n:
		var l := loads()
		vel += l.force / species.mass() * h
		pos += vel * h
		var spin: Vector3 = l.moment - omega.cross(inertia * omega)
		omega += spin / inertia * h
		if omega.length() > 0.0:
			basis = (basis * Basis(omega.normalized(), omega.length() * h)).orthonormalized()
	telemetry.climb = vel.y



# Steady straight glide in still air with the current wings: Newton's method on airspeed, flight path angle and pitch
# until vertical and horizontal force and pitching moment vanish. Puts the bird in that state and returns
# {ok, speed, sink, glide, alpha, stall}; ok is false if it found no balance (e.g. past the stall).
func trim(guess_speed := 14.0) -> Dictionary:
	var x := Vector3(guess_speed, -0.07, 0.0)
	var r := Vector3.ZERO
	for it in 40:
		r = trim_residual(x)
		if r.length() < 1e-4:
			break
		var jac := Basis()
		for k in 3:
			var dx := Vector3.ZERO
			dx[k] = 1e-4
			jac[k] = (trim_residual(x + dx) - r) / 1e-4
		x -= (jac.inverse() * r).clamp(Vector3(-2.0, -0.05, -0.05), Vector3(2.0, 0.05, 0.05))
		x.x = maxf(x.x, 3.0)
	r = trim_residual(x)
	var stall: float = maxf(telemetry.left.stall, telemetry.right.stall)
	return {"ok": r.length() < 1e-3 and stall < 0.5, "speed": x.x, "sink": x.x * -sin(x.y), "glide": -1.0 / tan(x.y),
			"alpha": telemetry.right.alpha, "stall": stall}


func trim_residual(x: Vector3) -> Vector3:
	pos = Vector3.ZERO
	omega = Vector3.ZERO
	vel = x.x * Vector3(0.0, sin(x.y), -cos(x.y))
	basis = Basis(Vector3.RIGHT, x.z)
	pitch_ref = x.z
	sample_wind()
	var l := loads()
	return Vector3(l.force.y / species.weight(), l.force.z / species.weight(), l.moment.x / species.weight())
