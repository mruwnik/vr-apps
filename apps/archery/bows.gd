class_name Bows

const TYPES := {
	"longbow": {"virtual_mass_g": 10.0, "peak_lb": 50.0, "draw_in": 28.0, "brace_in": 6.5, "max_draw_in": 32.0, "length_in": 72.0},
	"recurve": {"virtual_mass_g": 5.0, "peak_lb": 40.0, "draw_in": 28.0, "brace_in": 8.5, "max_draw_in": 32.0, "length_in": 68.0},
	"horsebow": {"virtual_mass_g": 10.0, "peak_lb": 45.0, "draw_in": 28.0, "brace_in": 6.0, "max_draw_in": 32.0, "length_in": 54.0},
	"compound": {"virtual_mass_g": 5.0, "peak_lb": 60.0, "draw_in": 30.0, "brace_in": 7.0, "max_draw_in": 30.0, "letoff": 0.75, "length_in": 32.0},
}


static func names() -> Array:
	return TYPES.keys()


# Negative peak_lb / draw_in mean "use the type's default". Archer's-unit originals stay in the
# *_lb / *_in / *_g keys, SI values in *_n / *_m / *_kg.
static func get_bow(type: String, peak_lb := -1.0, draw_in := -1.0, length_in := -1.0) -> Dictionary:
	var base: Dictionary = TYPES[type]
	var peak: float = base.peak_lb if peak_lb < 0.0 else peak_lb
	var draw: float = base.draw_in if draw_in < 0.0 else draw_in
	var brace: float = base.brace_in
	var length: float = base.length_in if length_in < 0.0 else length_in
	var is_compound := type == "compound"
	var max_draw: float = draw if is_compound else maxf(base.max_draw_in, draw)
	return {
		"type": type,
		"peak_lb": peak,
		"peak_n": peak * ArcheryPhysics.LB_TO_N,
		"draw_in": draw,
		"draw_m": draw * ArcheryPhysics.IN_TO_M,
		"brace_in": brace,
		"brace_m": brace * ArcheryPhysics.IN_TO_M,
		"max_draw_in": max_draw,
		"power_stroke_m": (draw - brace) * ArcheryPhysics.IN_TO_M,
		"max_stroke_m": (max_draw - brace) * ArcheryPhysics.IN_TO_M,
		"virtual_mass_g": base.virtual_mass_g,
		"virtual_mass_kg": base.virtual_mass_g * 1e-3,
		"letoff": base.get("letoff", 0.0),
		"length_in": length,
		"length_m": length * ArcheryPhysics.IN_TO_M,
	}
