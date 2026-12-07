class_name DrumsWorld
extends RefCounted
# A chart's notes against the sticks. Strikes come from the tips' paths (DrumsSim.cross), timed where the path goes
# through the face, so judging does not depend on the frame rate. Each is judged against the open notes on its drum:
# BeatJudge's timing points, plus as much again times the strike's strength, times the combo. Misses cost only score.

const FORMAT := "drums/1"
# A strike further than this from a note is not for it.
const WINDOW_S := 0.15
# The second stick of a big hit, within this of the first, scores the hit again.
const BOTH_S := 0.08
# A roll wants this many hits a second (tools/drumsflow.py ROLL_HZ); each scores ROLL_POINTS times (1 + strength).
const ROLL_MIN_HZ := 4.0
const ROLL_POINTS := 10
# A strike on the wrong part of the drum (skin for rim, rim for skin) scores this share of a hit's points.
const WRONG_SHARE := 0.25
# The advice: a lean in the hits' median offset at least LEAN_S, with LEAN_SHARE of them on that side, over LEAN_HITS
# hits or more, points at the latency setting; a song under WEAK_ACCURACY suggests easy.
const LEAN_S := 0.06
const LEAN_SHARE := 0.75
const LEAN_HITS := 8
const WEAK_ACCURACY := 0.7
# A tip must come back this far in front of a face before it can strike it again.
const REARM_M := 0.015

var drums := {}
var notes: Array[Dictionary] = []
var min_strike := DrumsSim.MIN_STRIKE
var score := 0
var streak := 0
var best_streak := 0
var hits := 0
var misses := 0
var wrong := 0
var roll_hits := 0
var strikes := 0
var last_timing := ""
var timings := {"on": 0, "early": 0, "late": 0}
var stance := Vector3.ZERO
var happened: Array[Dictionary] = []
# The notes before `first` are done with.
var first := 0
var tips := {}
var spent := {}


func new_game(chart: Array, p_stance: Vector3) -> void:
	stance = p_stance
	drums = DrumsSim.place(stance)
	notes.clear()
	for n: Dictionary in chart:
		notes.append(n.merged({"state": "open", "sides": [], "count": 0}))
	score = 0
	streak = 0
	best_streak = 0
	hits = 0
	misses = 0
	wrong = 0
	roll_hits = 0
	strikes = 0
	last_timing = ""
	timings = {"on": 0, "early": 0, "late": 0}
	first = 0
	tips.clear()
	spent.clear()


static func ends(n: Dictionary) -> float:
	return (n.end if n.kind == "roll" else n.t + (BOTH_S if n.kind == "big" else 0.0)) + WINDOW_S


# now_tips: {side: tip position} for the tracked sticks at song time t; dt since the last step.
func step(t: float, dt: float, now_tips: Dictionary) -> void:
	var found: Array[Dictionary] = []
	for side: String in now_tips:
		var to: Vector3 = now_tips[side]
		for id: String in drums:
			var key := side + id
			var d: Dictionary = drums[id]
			var hit := DrumsSim.cross(d, tips[side], to, dt) if tips.has(side) and not spent.get(key, false) else {}
			if not hit.is_empty():
				spent[key] = true
				found.append(hit.merged({"t": t - dt + hit.at * dt, "side": side, "drum": id}))
			if (to - d.centre).dot(d.normal) > REARM_M:
				spent[key] = false
	tips = now_tips.duplicate()
	found.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.t < b.t)
	for h in found:
		strike(h)
	close(t)


func strike(h: Dictionary) -> void:
	if h.speed < min_strike:
		happened.append(h.merged({"kind": "tap"}))
		return
	strikes += 1
	var s := DrumsSim.strength(h.speed, min_strike)
	var i := note_for(h)
	var e := h.merged({"kind": "stray", "strength": s, "rim": h.rim})
	if i < 0:
		happened.append(e)
		return
	var n := notes[i]
	if n.kind == "roll":
		n.count += 1
		roll_hits += 1
		score += roundi(ROLL_POINTS * (1.0 + s))
		happened.append(e.merged({"kind": "roll", "note": i, "count": n.count}, true))
		return
	if n.state == "hit":
		n.sides.append(h.side)
		score += n.points
		happened.append(e.merged({"kind": "big", "note": i, "points": n.points}, true))
		return
	var offset: float = h.t - n.t
	var base := BeatJudge.shot_points(offset)
	if (n.kind == "rim") != h.rim:
		n.state = "wrong"
		n.points = maxi(roundi(base * (1.0 + s) * WRONG_SHARE), 1)
		wrong += 1
		score += n.points
		last_timing = "wrong part"
		happened.append(e.merged({"kind": "wrong", "note": i, "offset": offset, "points": n.points}, true))
		return
	streak = streak + 1 if absf(offset) <= BeatJudge.NEAR_BEAT_S else 0
	best_streak = maxi(best_streak, streak)
	n.state = "hit"
	n.sides.append(h.side)
	n.offset = offset
	n.points = (base + roundi(base * s)) * BeatJudge.combo_mult(streak)
	hits += 1
	score += n.points
	last_timing = BeatJudge.label(offset)
	timings[BeatJudge.timing(offset)] += 1
	happened.append(e.merged({"kind": "hit", "note": i, "offset": offset, "points": n.points, "streak": streak, "timing": last_timing}, true))


# The open note on the strike's drum it is for (-1 for none): a rim strike wants a rim note, a face strike a don, a
# big hit (or its second stick) or a roll; the nearest in time. Failing that, a don or rim note on the other part.
func note_for(h: Dictionary) -> int:
	var best := -1
	var best_off := INF
	for i in range(first, notes.size()):
		var n := notes[i]
		if n.t - WINDOW_S > h.t:
			break
		var other: bool = (n.kind == "rim") != h.rim
		if n.drum != h.drum or (other and n.kind not in ["don", "rim"]):
			continue
		# The right part wins over any note on the wrong one.
		var off: float = absf(h.t - n.t) + (WINDOW_S * 2.0 if other else 0.0)
		var ok: bool
		match n.kind:
			"roll":
				ok = h.t >= n.t - WINDOW_S and h.t <= n.end + WINDOW_S
				off = 0.0
			"big":
				ok = off <= WINDOW_S and (n.state == "open" or (n.sides.size() == 1 and h.side not in n.sides and h.t - n.t - n.offset <= BOTH_S))
			_:
				ok = absf(h.t - n.t) <= WINDOW_S and n.state == "open"
		if ok and off < best_off:
			best = i
			best_off = off
	return best


# Notes whose time is up: an unhit one is a miss and ends the combo; a roll just closes.
func close(t: float) -> void:
	while first < notes.size() and ends(notes[first]) < t:
		var n := notes[first]
		if n.state == "open" and n.kind != "roll":
			n.state = "miss"
			misses += 1
			streak = 0
			last_timing = "miss"
			happened.append({"kind": "miss", "note": first, "t": n.t, "drum": n.drum})
		first += 1


# Of the notes judged so far (rolls aside), the share hit.
func accuracy() -> float:
	return float(hits) / maxi(hits + misses, 1)


func short_rolls() -> int:
	return notes.filter(func(n: Dictionary) -> bool: return n.kind == "roll" and n.count < roll_needs(n)).size()


func single_bigs() -> int:
	return notes.filter(func(n: Dictionary) -> bool: return n.kind == "big" and n.sides.size() < 2).size()


static func roll_needs(n: Dictionary) -> int:
	return floori((n.end - n.t) * ROLL_MIN_HZ)


func full_combo() -> bool:
	return misses == 0 and wrong == 0 and short_rolls() == 0 and single_bigs() == 0 and first == notes.size()


# A line for the results: the hits' steady lean, if any, pointing at the latency setting; a weak song on anything above
# easy suggesting easy. "" when all's well.
func advice(difficulty: String) -> String:
	var lines: Array[String] = []
	var offsets: Array = notes.filter(func(n: Dictionary) -> bool: return n.state == "hit").map(func(n: Dictionary) -> float: return n.offset)
	offsets.sort()
	if offsets.size() >= LEAN_HITS:
		var median: float = offsets[offsets.size() / 2]
		var same := offsets.filter(func(o: float) -> bool: return signf(o) == signf(median)).size()
		if absf(median) >= LEAN_S and same >= LEAN_SHARE * offsets.size():
			lines.append("you're hitting ~%d ms %s: try the latency setting" % [roundi(absf(median) * 1000.0), "late" if median > 0.0 else "early"])
	if difficulty != "easy" and accuracy() < WEAK_ACCURACY:
		lines.append("tough going? try easy")
	return "\n".join(lines)
