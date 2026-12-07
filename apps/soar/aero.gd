class_name SoarAero

# Section coefficients against angle of attack (radians), quasi-steady. Attached flow: thin-aerofoil lift slope
# corrected for finite aspect ratio (Helmbold, 2 pi A / (A + 2)), camber as cl0, induced drag from the wing's aspect
# ratio. Past the stall the flow separates and the section behaves as a flat plate (normal force ~ 2 sin a, Hoerner),
# blended over STALL_BLEND so a stall is abrupt but not a step.

const STALL_BLEND := 0.02
const PLATE := 0.9
# Birds stall less readily with the wing upside down: negative stall at this share of cl_max.
const NEGATIVE_SHARE := 0.6


static func lift_slope(aspect: float) -> float:
	return TAU * aspect / (aspect + 2.0)


static func stall_angle(cl0: float, cl_max: float, aspect: float) -> float:
	return (cl_max - cl0) / lift_slope(aspect)


# Share of separated flow at angle a, 0 attached .. 1 stalled.
static func separation(a: float, cl0: float, cl_max: float, aspect: float) -> float:
	var slope := lift_slope(aspect)
	var hi := (cl_max - cl0) / slope
	var lo := (-NEGATIVE_SHARE * cl_max - cl0) / slope
	var over := maxf(a - hi, lo - a)
	return 1.0 / (1.0 + exp(-over / STALL_BLEND))


# {cl, cd, stall} for one wing section. e: span efficiency.
static func coefficients(a: float, cl0: float, cl_max: float, cd0: float, aspect: float, e: float) -> Dictionary:
	var s := separation(a, cl0, cl_max, aspect)
	var cl_att := cl0 + lift_slope(aspect) * a
	var cd_att := cd0 + cl_att * cl_att / (PI * e * aspect)
	var cl_sep := PLATE * sin(2.0 * a)
	var cd_sep := cd0 + 2.0 * PLATE * sin(a) * sin(a)
	return {"cl": lerpf(cl_att, cl_sep, s), "cd": lerpf(cd_att, cd_sep, s), "stall": s}
