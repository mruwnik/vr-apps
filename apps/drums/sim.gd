class_name DrumsSim
extends RefCounted
# Where the drums stand and what a stick's tip does to them. layout.json (shared with tools/drumsflow.py) is in metres
# for an eye height of `eye`; the drums stand round the stance (the head when the song starts, facing -Z) and scale
# with the player's eye height. The rim is a band `rim` wide round each face.

const LAYOUT := "res://drums/layout.json"
const MIN_SCALE := 0.8
const MAX_SCALE := 1.25
# Tip speed into the face (m/s): below MIN_STRIKE a touch is no hit; FULL_STRIKE and up is a hit at full strength.
const MIN_STRIKE := 1.2
const FULL_STRIKE := 5.0
# From the wand's frame to the stick's tip, along its -Z.
const STICK_M := 0.38

static var layout: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(LAYOUT))


# {id: {id, centre, normal, r, pose}} for a player whose standing eye is at stance.
static func place(stance: Vector3) -> Dictionary:
	var s := clampf(stance.y / float(layout.eye), MIN_SCALE, MAX_SCALE)
	var out := {}
	for id: String in layout.drums:
		var d: Dictionary = layout.drums[id]
		var a := deg_to_rad(float(d.az))
		var tilt := deg_to_rad(float(d.tilt))
		var dist: float = d.dist * s
		var toward := Vector3(-sin(a), 0.0, cos(a))
		out[id] = {"id": id, "centre": Vector3(stance.x + sin(a) * dist, float(d.y) * s, stance.z - cos(a) * dist),
				"normal": Vector3.UP * cos(tilt) + toward * sin(tilt), "r": float(d.r), "pose": d.pose}
	return out


static func tip(hand: Transform3D, stick := STICK_M) -> Vector3:
	return hand * Vector3(0.0, 0.0, -stick)


# The tip going from `from` to `to` in dt through a drum's face or rim from the front: {} if it doesn't, else
# {"at": share of dt when it went through, "pos", "rim", "speed": m/s into the face}.
static func cross(drum: Dictionary, from: Vector3, to: Vector3, dt: float) -> Dictionary:
	var n: Vector3 = drum.normal
	var c: Vector3 = drum.centre
	var a := (from - c).dot(n)
	var b := (to - c).dot(n)
	if a <= 0.0 or b > 0.0:
		return {}
	var f := a / (a - b)
	var p := from.lerp(to, f)
	var off := (p - c).length()
	if off > float(drum.r) + float(layout.rim):
		return {}
	return {"at": f, "pos": p, "rim": off > drum.r, "speed": (a - b) / dt}


static func strength(speed: float, min_strike := MIN_STRIKE) -> float:
	return clampf((speed - min_strike) / (FULL_STRIKE - min_strike), 0.0, 1.0)


# Drumming's effort (MET) from hits and hits on the low drums a second: MET_BASE for taiko-style drumming, more the
# faster, at most MET_CAP until a real session or a heart-rate strap says otherwise.
const MET_BASE := 3.5
const MET_PER_HIT_HZ := 0.4
const MET_PER_SQUAT_HZ := 0.6
const MET_CAP := 6.0


static func met(hit_hz: float, squat_hz: float) -> float:
	return minf(MET_BASE + MET_PER_HIT_HZ * hit_hz + MET_PER_SQUAT_HZ * squat_hz, MET_CAP)
