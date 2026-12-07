class_name SoarSpecies
extends RefCounted

# An animal's flight data (species/<id>.json) and what follows from it. Body frame: origin at the centre of gravity,
# -Z forward, +Y up, +X right.

const DIR := "res://soar/species"
const G := 9.81
# Full arm strokes a standing person keeps up comfortably; the default time scale slows the world until the species'
# wingbeat matches them.
const HUMAN_FLAP_HZ := 1.2

var data: Dictionary


static func ids() -> Array:
	return Array(DirAccess.get_files_at(DIR)).filter(func(f: String) -> bool: return f.ends_with(".json")).map(func(f: String) -> String: return f.get_basename())


static func named(id: String) -> SoarSpecies:
	var s := SoarSpecies.new()
	s.data = JSON.parse_string(FileAccess.get_file_as_string("%s/%s.json" % [DIR, id]))
	return s


func mass() -> float:
	return data.mass_kg


func weight() -> float:
	return data.mass_kg * G


func semi_span() -> float:
	return 0.5 * data.span_m - root()


func root() -> float:
	return 0.5 * data.body_width_m


func aspect_ratio() -> float:
	return data.span_m * data.span_m / data.wing_area_m2


func wing_loading() -> float:
	return weight() / data.wing_area_m2


# Real time per sim second at which the species' wingbeat takes one comfortable human stroke.
func default_time_scale() -> float:
	return clampf(HUMAN_FLAP_HZ / data.flap_hz, 0.02, 1.0)


# Principal moments of inertia about body X (pitch), Y (yaw), Z (roll). Wings: two uniform rods from the root to the
# tip carrying wing_mass_share of the mass; body: a rod along Z.
func inertia() -> Vector3:
	var wing_m: float = data.mass_kg * data.wing_mass_share * 0.5
	var body_m: float = data.mass_kg - 2.0 * wing_m
	var a := root()
	var b: float = 0.5 * data.span_m
	var wing_rod: float = wing_m * (b * b * b - a * a * a) / (3.0 * (b - a))
	var body_rod: float = body_m * data.body_length_m * data.body_length_m / 12.0
	var body_round: float = body_m * a * a * 0.5
	return Vector3(body_rod, 2.0 * wing_rod + body_rod, 2.0 * wing_rod + body_round)
