class_name SwimStrokes
extends RefCounted

# Strokes from the hands' water forces. A pull is a stretch of a hand pushing the body forward (over PULL_N) in the
# water. When a pull ends it is judged: if the other hand pulled at the same time (overlap over SYNC of this pull)
# it is one stroke of both arms (butterfly when both came forward through the air, else breaststroke), otherwise
# front crawl. Each stroke gets checked for its catch (how far ahead of the shoulder the pull began), its pull
# (palm facing the way the hand moves, and pulled through far enough) and its recovery (crawl and butterfly through
# the air; breaststroke slid forward under water without braking), and the first failing check becomes the tip.

const PULL_N := 15.0
const END_N := 5.0
const MIN_PULL_S := 0.15
const SYNC := 0.4
const KEEP := 60
const RATE_S := 6.0
const NAMES := {"crawl": "front crawl", "breast": "breaststroke", "fly": "butterfly"}
# Share of the arm's length ahead of the shoulder where the pull starts.
const CATCH := {"crawl": 0.45, "breast": 0.4, "fly": 0.45}
# How far back the hand travels while pulling, m.
const PULL_M := {"crawl": 0.35, "breast": 0.2, "fly": 0.35}
const ALIGN := 0.6
# Breaststroke: the slide and glide may brake as much as the pull pushed (palms forward brake several times that).
const SLIDE_BRAKE := 1.0
const TIPS := {
	"crawl": {"catch": "reach further forward before you pull", "align": "turn your palm to face back as you pull",
			"pull": "pull all the way through to your hip", "air": "bring your arm forward through the air"},
	"fly": {"catch": "reach both arms further forward before you pull", "align": "turn both palms to face back as you pull",
			"pull": "pull both arms through to your hips", "air": "swing both arms forward through the air"},
	"breast": {"catch": "start with your hands together out in front", "align": "angle your palms out and back as you sweep",
			"pull": "sweep out wider and pull back to your chest", "slide": "slide your hands forward together, palms in"},
}

var arm := 0.6
var strokes: Array[Dictionary] = []
var hands := {"left": fresh(), "right": fresh()}


func reset() -> void:
	strokes.clear()
	hands = {"left": fresh(), "right": fresh()}


static func fresh() -> Dictionary:
	return {"pulling": false, "start": -INF, "end": -INF, "impulse": 0.0, "aligned": 0.0, "work": 0.0, "reach": 0.0,
			"from_z": 0.0, "to_z": 0.0, "aired": false, "braked": 0.0, "recovered": false, "brake": 0.0, "paired": false}


# One tick of one hand. push: the water's force along the body's heading (N); wet: in the water; align: |cos| between
# the palm normal and the hand's motion through the water; power: work done on the water (W); at: the hand in the
# body frame from the shoulders (x right, y up, -z ahead). Returns the stroke it completes, else {}.
func feed(t: float, side: String, push: float, wet: bool, align: float, power: float, at: Vector3, dt: float) -> Dictionary:
	var h: Dictionary = hands[side]
	if not h.pulling:
		h.aired = h.aired or not wet
		h.braked += maxf(-push, 0.0) * dt if wet else 0.0
		if not wet or push < PULL_N:
			return {}
		h.merge({"pulling": true, "start": t, "impulse": 0.0, "aligned": 0.0, "work": 0.0, "reach": -at.z, "from_z": at.z,
				"to_z": at.z, "recovered": h.aired, "brake": h.braked, "paired": false}, true)
	h.impulse += maxf(push, 0.0) * dt
	h.aligned += align * maxf(push, 0.0) * dt
	h.work += power * dt
	h.to_z = maxf(h.to_z, at.z)
	if wet and push > END_N:
		return {}
	h.pulling = false
	h.end = t
	h.aired = false
	h.braked = 0.0
	if t - h.start < MIN_PULL_S or h.paired:
		return {}
	return judge(t, h, hands["right" if side == "left" else "left"])


func judge(t: float, h: Dictionary, o: Dictionary) -> Dictionary:
	var o_end: float = t if o.pulling else o.end
	var overlap: float = maxf(minf(t, o_end) - maxf(h.start, o.start), 0.0) / (t - h.start)
	var both: bool = overlap > SYNC
	o.paired = both and o.pulling
	var kind := "crawl"
	if both:
		kind = "fly" if h.recovered and o.recovered else "breast"
	var align: float = h.aligned / maxf(h.impulse, 1e-6)
	var recovery: bool = h.recovered if kind != "breast" else h.brake < SLIDE_BRAKE * h.impulse
	var checks := {"catch": h.reach / arm >= CATCH[kind], "align": align >= ALIGN, "pull": h.to_z - h.from_z >= PULL_M[kind],
			"air" if kind != "breast" else "slide": recovery}
	var failed: Array = checks.keys().filter(func(k: String) -> bool: return not checks[k])
	var s := {"kind": kind, "t": t, "seconds": t - h.start, "catch": h.reach / arm, "align": align, "length": h.to_z - h.from_z,
			"recovery": recovery, "impulse": h.impulse, "work": h.work * (2.0 if both else 1.0),
			"tip": TIPS[kind][failed[0]] if failed.size() > 0 else ""}
	strokes.append(s)
	if strokes.size() > KEEP:
		strokes.pop_front()
	return s


func counts() -> Dictionary:
	var c := {}
	for s in strokes:
		c[s.kind] = c.get(s.kind, 0) + 1
	return c


# Strokes a minute over the last RATE_S up to `now` (crawl counts each arm, the others both arms together); 0 once
# you stop.
func rate(now: float) -> float:
	var recent := strokes.filter(func(s: Dictionary) -> bool: return s.t > now - RATE_S)
	if recent.size() < 2:
		return 0.0
	return 60.0 * (recent.size() - 1) / maxf(recent[-1].t - recent[0].t, 1e-3)


func last() -> Dictionary:
	return strokes[-1] if strokes.size() > 0 else {}
