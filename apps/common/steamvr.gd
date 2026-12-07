class_name SteamVR
extends RefCounted

# SteamVR's own room files, for importing a room once and for the lighthouse db (moor draws the base stations). Nothing
# needs them. Monado's steamvr_lh driver applies the chaperone's "standing" of the first universe in the lighthouse db
# that the chaperone describes, as p' = R(yaw) (p + t) with R turning by yaw about -Y, so with it the stage is
# SteamVR's room.

const STEAM := "~/.local/share/Steam/config/"
const CHAPERONE := STEAM + "chaperone_info.vrchap"
const LIGHTHOUSE_DB := STEAM + "lighthouse/lighthousedb.json"


static func expand(file: String) -> String:
	return file.replace("~", OS.get_environment("HOME"))


static func load_json(file: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(expand(file)))
	return parsed if parsed is Dictionary else {}


static func universe(chaperone: Dictionary, known: Array) -> Dictionary:
	for id in known:
		for u in chaperone.get("universes", []):
			if u.universeID == id:
				return u
	return {}


static func known_universes() -> Array:
	return load_json(LIGHTHOUSE_DB).get("known_universes", []).map(func(u: Dictionary) -> String: return u.id)


static func universe_to_stage(standing: Dictionary) -> Transform3D:
	var t: Array = standing.translation
	var turn := Basis(Vector3.UP, -standing.yaw)
	return Transform3D(turn, turn * Vector3(t[0], t[1], t[2]))


# The universe's standing that the runtime applies, identity when there is none.
static func standing() -> Transform3D:
	var u := universe(load_json(CHAPERONE), known_universes())
	return universe_to_stage(u.standing) if u.has("standing") else Transform3D.IDENTITY


# A room config from the chaperone: the stage already is SteamVR's room, so floor, centre and forward are the identity.
# The boundary comes from the drawn walls (quads, bottom edge first) only: the play-area rectangle is often a default.
static func import_room(chaperone: Dictionary, known: Array) -> Dictionary:
	var u := universe(chaperone, known)
	if u.is_empty():
		return {}
	var walls: Array = u.get("collision_bounds", [])
	return {"version": 1, "floor": 0.0, "centre": [0.0, 0.0], "yaw": 0.0,
			"boundary": walls.map(func(q: Array) -> Array: return [q[0][0], q[0][2]]),
			"obstacles": [], "source": "SteamVR chaperone, universe %s" % u.universeID}


static func import_current() -> Dictionary:
	return import_room(load_json(CHAPERONE), known_universes())
