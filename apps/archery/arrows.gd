class_name Arrows

const TYPES := {
	"carbon_target": {"mass_gr": 350.0, "shaft_mm": 5.5, "length_in": 29.0, "cd": 1.8, "align_tau": 0.15},
	"aluminium": {"mass_gr": 450.0, "shaft_mm": 8.0, "length_in": 29.0, "cd": 2.0, "align_tau": 0.12},
	"wood_feather": {"mass_gr": 550.0, "shaft_mm": 9.0, "length_in": 30.0, "cd": 2.8, "align_tau": 0.08},
}


static func names() -> Array:
	return TYPES.keys()


# Negative mass_gr means "use the type's default".
static func get_arrow(type: String, mass_gr := -1.0) -> Dictionary:
	var base: Dictionary = TYPES[type]
	var mass: float = base.mass_gr if mass_gr < 0.0 else mass_gr
	return {
		"type": type,
		"mass_gr": mass,
		"mass_kg": mass * ArcheryPhysics.GRAIN_TO_KG,
		"shaft_mm": base.shaft_mm,
		"diameter_m": base.shaft_mm * 1e-3,
		"length_in": base.length_in,
		"length_m": base.length_in * ArcheryPhysics.IN_TO_M,
		"cd": base.cd,
		"align_tau": base.align_tau,
	}
