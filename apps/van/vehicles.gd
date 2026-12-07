class_name Vehicles
extends RefCounted

# The base vehicles in assets/vehicles/, one JSON file per variant; vehicles.md is the schema.

const DIR := "res://van/assets/vehicles/"
const DEFAULT := "sprinter-l2h2"
# Settings' x and length maxima, so the longest van's floor is reachable whichever vehicle is chosen.
const LONGEST := 5.0
const CLASSES := ["large van", "mid van", "car"]
# Dotted key -> "n" number, "s" string, "a" array, "d" dictionary, "b" bool, "p" [x, y].
const REQUIRED := {
	"name": "s", "class": "s", "twins": "a", "floor_length": "n", "cross_section": "a", "sources": "d", "guessed": "a",
	"exterior.body_width": "n", "exterior.roof_above_floor": "n", "exterior.end_thickness": "n",
	"wheel_arches.x_front": "n", "wheel_arches.x_rear": "n", "wheel_arches.height": "n", "wheel_arches.intrusion": "n",
	"sliding_door.x_front": "n", "sliding_door.x_rear": "n", "sliding_door.head_height": "n",
	"sliding_door.kind": "s", "sliding_door.both_sides": "b",
	"rear_doors.opening_width": "n", "rear_doors.opening_height": "n", "rear_doors.kind": "s",
	"weights.gvw": "n", "weights.kerb": "n", "weights.payload": "n",
	"cab.overall.length": "n", "cab.overall.wheelbase": "n", "cab.overall.front_overhang": "n",
	"cab.overall.rear_overhang": "n", "cab.overall.height": "n", "cab.overall.width_body": "n",
	"cab.axles_x.front": "n", "cab.axles_x.rear": "n", "cab.track.front": "n", "cab.track.rear": "n",
	"cab.floor_height_above_ground.value": "n", "cab.windscreen.base": "p", "cab.windscreen.top": "p",
	"cab.profile_side_xy.front_fascia_bottom.x": "n", "cab.profile_side_xy.front_fascia_bottom.y": "n",
	"cab.profile_side_xy.front_fascia_top_grille.x": "n", "cab.profile_side_xy.front_fascia_top_grille.y": "n",
	"cab.profile_side_xy.bonnet_leading_edge.x": "n", "cab.profile_side_xy.bonnet_leading_edge.y": "n",
	"cab.front_door.front_edge_x_at_belt": "n", "cab.front_door.rear_edge_x": "n",
	"cab.dashboard.rear_face_x": "n", "cab.dashboard.top_y": "n", "cab.steering_wheel_hub.x": "n", "cab.steering_wheel_hub.y": "n",
	"cab.driver_seat.cushion_front_x": "n", "cab.driver_seat.backrest_bottom_x": "n", "cab.driver_seat.cushion_top_y": "n",
	"cab.driver_seat.backrest_top": "p",
}


static func ids() -> Array[String]:
	var out: Array[String] = []
	for f in DirAccess.get_files_at(DIR):
		if f.ends_with(".json"):
			out.append(f.get_basename())
	out.sort()
	return out


# id -> the file's name, for the setting's buttons.
static func labels() -> Dictionary:
	var out := {}
	for id in ids():
		out[id] = read(id).name
	return out


static func read(id: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(DIR + id + ".json"))


static func at(d: Dictionary, key: String) -> Variant:
	var v: Variant = d
	for part in key.split("."):
		if not v is Dictionary or not v.has(part):
			return null
		v = v[part]
	return v


static func fits(v: Variant, kind: String) -> bool:
	match kind:
		"n":
			return v is float or v is int
		"s":
			return v is String
		"a":
			return v is Array
		"d":
			return v is Dictionary
		"b":
			return v is bool
		"p":
			return v is Array and v.size() == 2 and v.all(func(x: Variant) -> bool: return x is float or x is int)
	return false


# Everything the shell can't be built from, each starting with the key it is about; empty when the file is usable.
static func problems(d: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for key in REQUIRED:
		if not fits(at(d, key), REQUIRED[key]):
			out.append("%s missing or not %s" % [key, REQUIRED[key]])
	if not out.is_empty():
		return out
	if not d["class"] in CLASSES:
		out.append("class %s not one of %s" % [d["class"], CLASSES])
	var cs: Array = d.cross_section
	var ys := cs.map(func(c: Variant) -> float: return c.get("y", -1.0) if c is Dictionary else -1.0)
	var ok: bool = cs.size() >= 3 and ys[0] == 0.0 and range(1, ys.size()).all(func(i: int) -> bool: return ys[i] > ys[i - 1])
	if not ok:
		out.append("cross_section must start at y 0 and rise: %s" % [ys])
		return out
	if cs[-1].get("half_width", -1.0) != 0.0 or cs.slice(0, -1).any(func(c: Dictionary) -> bool: return not c.get("half_width", 0.0) > 0.0):
		out.append("cross_section half widths must be positive, ending at 0 on the roof centre")
		return out
	var roof: float = ys[-1]
	for key in ["sliding_door.head_height", "rear_doors.opening_height"]:
		if not at(d, key) < roof:
			out.append("%s %s not below the roof %s" % [key, at(d, key), roof])
	if not d.cab.windscreen.top[1] < roof:
		out.append("cab.windscreen.top %s not below the roof %s" % [d.cab.windscreen.top[1], roof])
	var w: Dictionary = d.wheel_arches
	if not (0.0 <= w.x_front and w.x_front < w.x_rear and w.x_rear <= d.floor_length and w.height < roof and w.intrusion < cs[0].half_width):
		out.append("wheel_arches outside the load floor: %s" % w)
	var door: Dictionary = d.sliding_door
	if not (door.x_front < door.x_rear and door.x_rear <= d.floor_length):
		out.append("sliding_door.x outside the load floor: %s..%s" % [door.x_front, door.x_rear])
	if not door.kind in ["sliding", "hinged"]:
		out.append("sliding_door.kind %s" % door.kind)
	if not d.rear_doors.kind in ["barn", "tailgate"]:
		out.append("rear_doors.kind %s" % d.rear_doors.kind)
	return out
