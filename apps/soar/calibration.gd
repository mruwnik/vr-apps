class_name SoarCalibration
extends RefCounted

# Guided wing set-up: the rider shows each pose, and holding it still for HOLD_S records it. From the records come the
# rider's own ranges (SoarWingMap.normalise), saved per wearer in SAVE. Steps after the first are judged against the
# spread pose (they must actually differ from it), so standing still in the wrong pose records nothing. meters() says
# per arm how far toward its target the pose is (1 = there), for the rider to see; skip() takes the defaults for a step.
# `ghost` per side: what the figure demonstrates, as shares of reach and angles in the rider's frame.

const SAVE := "user://soar_calib.json"
const HOLD_S := 1.0
const STILL_MS := 0.2
const SMOOTH_S := 0.15
const FLAP_RANGE := 0.6
const FLAP_HOME := 0.25
const STEPS := [
	{"id": "spread", "text": "Spread your arms out level like wings,\nwands pointing forward. Hold still.",
			"ghost": {"left": [0.9, 0.0, 0.0, 0.0], "right": [0.9, 0.0, 0.0, 0.0]}},
	{"id": "forward", "text": "Sweep both arms forward,\nas far as is comfortable. Hold.",
			"ghost": {"left": [0.85, -0.6, 0.0, 0.0], "right": [0.85, -0.6, 0.0, 0.0]}},
	{"id": "back", "text": "Sweep both arms back,\nas far as is comfortable. Hold.",
			"ghost": {"left": [0.85, 0.5, 0.0, 0.0], "right": [0.85, 0.5, 0.0, 0.0]}},
	{"id": "left_up", "text": "Raise your LEFT arm high\nand lower your right. Hold.",
			"ghost": {"left": [0.9, 0.0, 0.8, 0.0], "right": [0.9, 0.0, -0.6, 0.0]}},
	{"id": "right_up", "text": "Now raise your RIGHT arm high\nand lower your left. Hold.",
			"ghost": {"left": [0.9, 0.0, -0.6, 0.0], "right": [0.9, 0.0, 0.8, 0.0]}},
	{"id": "twist_up", "text": "Arms out. Roll both wrists\nso the wands point UP. Hold.",
			"ghost": {"left": [0.9, 0.0, 0.0, 0.8], "right": [0.9, 0.0, 0.0, 0.8]}},
	{"id": "twist_down", "text": "Arms out. Roll both wrists\nso the wands point DOWN. Hold.",
			"ghost": {"left": [0.9, 0.0, 0.0, -0.6], "right": [0.9, 0.0, 0.0, -0.6]}},
	{"id": "fold", "text": "Fold your arms in,\nhands near your shoulders. Hold.",
			"ghost": {"left": [0.35, 0.3, -0.3, 0.0], "right": [0.35, 0.3, -0.3, 0.0]}},
	{"id": "flap", "text": "One big flap: sweep both arms\ndown, then back up to level.", "ghost": {}},
]

var step := 0
var held := 0.0
var records := {}
var last := {}
var still := false
var meter := {"left": 0.0, "right": 0.0}
var flap := {"low": INF, "high": -INF}


func done() -> bool:
	return step >= STEPS.size()


func current() -> Dictionary:
	return {} if done() else STEPS[step]


func progress() -> float:
	return clampf(held / HOLD_S, 0.0, 1.0)


func start() -> void:
	step = 0
	held = 0.0
	records = {}
	last = {}
	reset_flap()


func reset_flap() -> void:
	flap = {"low": INF, "high": -INF}


# Back to the step before (its record is dropped and shown again).
func redo() -> void:
	step = maxi(step - 1, 0)
	records.erase(STEPS[step].id)
	held = 0.0
	reset_flap()


# Leave this step to the defaults.
func skip() -> void:
	if done():
		return
	print("soar set-up: %s skipped" % STEPS[step].id)
	advance()


# raws: {left, right} from SoarWingMap.measure; hands: {left, right} room positions. True when a step was recorded.
func feed(raws: Dictionary, hands: Dictionary, dt: float) -> bool:
	if done():
		return false
	var id: String = STEPS[step].id
	# Hand speed from smoothed positions: tracking jitter alone moves a hand ~1 mm a frame (0.09 m/s at 90 Hz).
	var k := 1.0 - exp(-dt / SMOOTH_S) if dt > 0.0 else 1.0
	var smoothed := {}
	for side in ["left", "right"]:
		smoothed[side] = hands[side] if last.size() < 2 else last[side].lerp(hands[side], k)
	still = last.size() == 2 and dt > 0.0 and ["left", "right"].all(
			func(s: String) -> bool: return smoothed[s].distance_to(last[s]) / dt < STILL_MS)
	last = smoothed
	if id == "flap":
		return feed_flap(raws)
	meter = meters(id, raws)
	held = held + dt if still and meter.left >= 1.0 and meter.right >= 1.0 else 0.0
	if held < HOLD_S:
		return false
	records[id] = raws.duplicate(true)
	print("soar set-up: %s recorded %s" % [id, JSON.stringify(raws)])
	advance()
	return true


func advance() -> void:
	step += 1
	held = 0.0
	meter = {"left": 0.0, "right": 0.0}
	reset_flap()


# The stroke must swing through FLAP_RANGE of dihedral (both arms together) and come back near level.
func feed_flap(raws: Dictionary) -> bool:
	var zero := mean(base(), "dihedral")
	var now := mean(raws, "dihedral")
	flap.low = minf(flap.low, now)
	flap.high = maxf(flap.high, now)
	held = clampf((flap.high - flap.low) / FLAP_RANGE, 0.0, 1.0)
	meter = {"left": held, "right": held}
	if flap.high - flap.low < FLAP_RANGE or absf(now - zero) > FLAP_HOME:
		return false
	records.flap = {"low": flap.low - zero, "high": flap.high - zero}
	print("soar set-up: flap recorded %s" % JSON.stringify(records.flap))
	advance()
	return true


static func mean(raws: Dictionary, key: String) -> float:
	return 0.5 * (raws.left[key] + raws.right[key])


# The spread pose the others are judged against: as recorded, or level arms if that step was skipped.
func base() -> Dictionary:
	var level := {"reach": 0.6, "sweep": 0.0, "dihedral": 0.0, "twist": 0.0}
	return records.get("spread", {"left": level, "right": level})


# Per arm, how far the pose has gone toward the step's target: 1 = far enough.
func meters(id: String, raws: Dictionary) -> Dictionary:
	var b := base()
	var out := {}
	for side in ["left", "right"]:
		var r: Dictionary = raws[side]
		var o: Dictionary = b[side]
		var raised: bool = (side == "left") == (id == "left_up")
		out[side] = maxf(0.0, match_step(id, r, o, raised))
	return out


static func match_step(id: String, r: Dictionary, o: Dictionary, raised: bool) -> float:
	match id:
		"spread":
			return minf(r.reach / 0.3, 1.0 if absf(r.dihedral) < 0.4 else 0.4 / absf(r.dihedral))
		"forward":
			return (o.sweep - r.sweep) / 0.15
		"back":
			return (r.sweep - o.sweep) / 0.15
		"left_up", "right_up":
			return (r.dihedral - o.dihedral) / 0.25 if raised else (o.dihedral - r.dihedral) / 0.15
		"twist_up":
			return (r.twist - o.twist) / 0.25
		"twist_down":
			return (o.twist - r.twist) / 0.2
		"fold":
			return (o.reach - r.reach) / (0.25 * o.reach)
	return 0.0


# Per side {spread, fold, sweep, dihedral, twist} for SoarWingMap.normalise; skipped steps take default_side(body).
func ranges(body: Dictionary) -> Dictionary:
	var out := {}
	for side in ["left", "right"]:
		var d := SoarWingMap.default_side(body)
		var other := "right" if side == "left" else "left"
		var got := func(id: String, key: String, fallback: float) -> float:
			return records[id][side][key] if records.has(id) else fallback
		var zero: float = got.call("spread", "dihedral", d.dihedral[1])
		var up: float = got.call(side + "_up", "dihedral", d.dihedral[2])
		var down: float = got.call(other + "_up", "dihedral", d.dihedral[0])
		if records.has("flap"):
			up = maxf(up, zero + records.flap.high)
			down = minf(down, zero + records.flap.low)
		out[side] = {"spread": got.call("spread", "reach", d.spread), "fold": got.call("fold", "reach", d.fold),
				"sweep": [got.call("forward", "sweep", d.sweep[0]), got.call("spread", "sweep", d.sweep[1]), got.call("back", "sweep", d.sweep[2])],
				"dihedral": [down, zero, up],
				"twist": [got.call("twist_down", "twist", d.twist[0]), got.call("spread", "twist", d.twist[1]), got.call("twist_up", "twist", d.twist[2])]}
	return out
