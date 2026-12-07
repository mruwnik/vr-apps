class_name PadWorld
extends RefCounted
# Game state, no nodes: the workout's guided warm-up, rounds and rests, each round's punches and swings, the
# judging. Positions in the room; the map's are offsets from `stance`, the head where the workout started. Events
# for the view, sound and haptics go to `happened`. Each round plays one song of the plan from the top (the app
# plays it on "bell") and ends with it, or at round_s if that comes first.

const FORMAT := "pads/1"
const HURT_POINTS := 100
const SLIP_POINTS := 25
const WARNING_S := 10.0
# Punch rate and speed for the effort estimate are over this long.
const RATE_WINDOW_S := 20.0
# The warm-up: one of each punch, waiting for it, then a hook to duck and a straight to slip, each until dodged.
const GUIDE := [
	{"punch": "jab"}, {"punch": "cross"}, {"punch": "lead_hook"}, {"punch": "rear_hook"},
	{"punch": "lead_upper"}, {"punch": "rear_upper"}, {"swing": "hook_l"}, {"swing": "straight"},
]
const GUIDE_BEAT_S := 0.6
const GUIDE_LEAD_S := 1.0
const GUIDE_NEXT_S := 1.2
# A warm-up swing comes this many times at most: some players can't duck or lean far enough.
const GUIDE_TRIES := 3

var good_speed := 3.0
# full, gentle (PadSim.CLEAR_M) or off: no swings.
var defence := "full"
var southpaw := false
var beat_s := 0.5
var stance := Vector3(0, 1.6, 0)
# One entry per song, rounds take them in turn: {"slug", "events", "bpm", "length"}.
var plan: Array = []
var rounds := 3
var round_s := 180.0
var rest_s := 60.0

# idle, guide, round, rest, done; clock is seconds into the phase, round_len this round's length.
var phase := "idle"
var round := 0
var clock := 0.0
var round_len := 0.0
var song_t := 0.0
var warned := false
var guide_step := 0
var guide_wait := 0.0
var guide_tries := 0
var guide_again := false

# This round's punches, each with "state": pending, landed or missed, "hand" and "pos" for the stance.
var punches: Array[Dictionary] = []
var swings: Array[Dictionary] = []
var happened: Array[Dictionary] = []
# The last three frames of each fist [pos, dt], the head's last position, and when each fist may land again.
var trail := {"l": [], "r": []}
var head_prev := Vector3.ZERO
var rearm := {}
# Seconds since the workout started, and [when, speed] of the punches landed lately.
var elapsed := 0.0
var recent: Array = []

var score := 0
var streak := 0
var best_streak := 0
var good := 0
var weak := 0
var missed := 0
var hurts := 0
var slips := 0
var thrown := {}
var last := ""
# This round's counts and faults, for the summary at the rest.
var this_round := {}


func start(p_plan: Array, at: Vector3, p_rounds: int, p_round_s: float, p_rest_s: float, guide := false) -> void:
	plan = p_plan
	stance = at
	rounds = p_rounds
	round_s = p_round_s
	rest_s = p_rest_s
	for k in ["score", "streak", "best_streak", "good", "weak", "missed", "hurts", "slips"]:
		set(k, 0)
	thrown = {}
	last = ""
	happened.clear()
	recent.clear()
	elapsed = 0.0
	head_prev = at
	round = 0
	if guide:
		begin_guide()
	else:
		begin_round()


func begin_round() -> void:
	round += 1
	phase = "round"
	clock = 0.0
	warned = false
	var song: Dictionary = plan[(round - 1) % plan.size()]
	beat_s = 60.0 / song.bpm
	round_len = minf(round_s, song.length)
	load_events(song.events)
	this_round = fresh_round(song.slug)
	happened.append({"kind": "bell", "round": round, "slug": song.slug, "length": round_len})


static func fresh_round(slug: String) -> Dictionary:
	return {"good": 0, "weak": 0, "missed": 0, "hurts": 0, "slips": 0, "faults": {}, "slug": slug}


func load_events(events: Array) -> void:
	punches.assign(events.filter(func(e: Dictionary) -> bool: return e.kind == "punch").map(punch_for))
	swings.assign(events.filter(func(e: Dictionary) -> bool: return e.kind == "swing" and defence != "off").map(
			func(e: Dictionary) -> Dictionary: return e.merged({"state": "pending"})))
	song_t = 0.0
	for s in trail:
		trail[s] = []
	rearm.clear()


func punch_for(e: Dictionary) -> Dictionary:
	return e.merged({"state": "pending", "hand": PadSim.hand_for(e.punch, southpaw),
			"pos": stance + PadSim.target_for(arr_vec(e.at), southpaw)})


func next_song() -> Dictionary:
	return plan[round % plan.size()] if not plan.is_empty() else {}


func stop() -> void:
	phase = "idle"
	clock = 0.0


func step(t: float, dt: float, head: Vector3, fists: Dictionary) -> void:
	if phase == "idle" or phase == "done":
		return
	clock += dt
	elapsed += dt
	match phase:
		"rest":
			if clock >= rest_s:
				begin_round()
		"guide":
			song_t = clock
			step_guide(dt)
			step_punches(clock, dt, fists)
			step_swings(clock, head)
		"round":
			if clock >= round_len:
				end_round()
				return
			if not warned and clock >= round_len - WARNING_S:
				warned = true
				happened.append({"kind": "warning"})
			song_t = t
			step_punches(t, dt, fists)
			step_swings(t, head)
	head_prev = head


func end_round() -> void:
	phase = "rest" if round < rounds else "done"
	clock = 0.0
	punches.clear()
	swings.clear()
	happened.append({"kind": phase, "round": round, "summary": this_round})


# --- the warm-up ---

func begin_guide() -> void:
	phase = "guide"
	clock = 0.0
	beat_s = GUIDE_BEAT_S
	this_round = fresh_round("warm-up")
	load_events([])
	guide_step = -1
	next_guide()


func next_guide() -> void:
	guide_step += 1
	guide_tries = 0
	guide_again = false
	if guide_step < GUIDE.size() and GUIDE[guide_step].has("swing") and defence == "off":
		guide_step = GUIDE.size()
	issue_guide()


func issue_guide() -> void:
	guide_wait = 0.0
	punches.clear()
	swings.clear()
	if guide_step >= GUIDE.size():
		round = 0
		begin_round()
		return
	var g: Dictionary = GUIDE[guide_step]
	if g.has("punch"):
		var at: Vector3 = PadSim.TARGETS[g.punch]
		punches.append(punch_for({"t": clock + GUIDE_LEAD_S, "kind": "punch", "punch": g.punch, "at": [at.x, at.y, at.z], "combo": guide_step}))
	else:
		swings.append({"t": clock + GUIDE_LEAD_S + 2.0 * beat_s, "kind": "swing", "swing": g.swing, "tele": 2.0, "state": "pending"})
	happened.append({"kind": "guide", "step": guide_step, "text": guide_text()})


func guide_text() -> String:
	if guide_step < 0 or guide_step >= GUIDE.size():
		return ""
	var g: Dictionary = GUIDE[guide_step]
	if g.has("punch"):
		var p: Dictionary = punches[0]
		return "%s: hit the yellow mitt with your %s fist" % [PadSim.say(g.punch, p.hand), PadSim.SIDE_WORDS[p.hand]]
	if guide_tries > 0:
		return "lean further: move your head a hand's width" if g.swing == "straight" else "duck lower: bend your knees"
	if g.swing == "straight":
		return "a straight at your face: slip, lean your head a hand's width to the side"
	return "a hook: duck, drop your head %d cm under it" % roundi(PadSim.CLEAR_M[defence] * 100.0)


# A warm-up punch waits until it lands (any way), a swing comes again until it is dodged or tried GUIDE_TRIES times.
func step_guide(dt: float) -> void:
	if guide_wait > 0.0:
		guide_wait -= dt
		if guide_wait > 0.0:
			return
		if guide_again:
			issue_guide()
		else:
			next_guide()
		return
	for p in punches:
		if p.state == "landed":
			guide_wait = GUIDE_NEXT_S
	for s in swings:
		if s.state == "slipped":
			guide_again = false
			guide_wait = GUIDE_NEXT_S
		elif s.state == "hit":
			guide_tries += 1
			guide_again = guide_tries < GUIDE_TRIES
			guide_wait = GUIDE_NEXT_S
			if not guide_again:
				var how := "slipping" if s.swing == "straight" else "ducking"
				happened.append({"kind": "guide", "step": guide_step, "text": "moving on: practise %s in the rounds" % how})


# --- punches ---

# A fist lands on a mitt that is taking punches when it comes into it from outside, heading at it fast enough; it
# takes its own hand's punch before the other's, and the nearest in time. Speed and direction are from its last
# two frames. In the warm-up a punch waits as long as it takes and its timing is not judged.
func step_punches(t: float, dt: float, fists: Dictionary) -> void:
	for p in punches:
		if p.state == "pending" and late(p, t):
			p.state = "missed"
			missed += 1
			this_round.missed += 1
			streak = 0
			last = "missed the %s" % PadSim.say(p.punch, p.hand)
			happened.append({"kind": "miss", "punch": p.punch, "hand": p.hand, "pos": p.pos})
	for s: String in fists:
		var at: Vector3 = fists[s]
		var tr: Array = trail[s]
		tr.append([at, dt])
		if tr.size() > 3:
			tr.pop_front()
		if tr.size() < 3 or t < rearm.get(s, -INF):
			continue
		var prev: Vector3 = tr[1][0]
		var v: Vector3 = (at - tr[0][0]) / (tr[1][1] + tr[2][1])
		var best := {}
		for p in punches:
			if p.state != "pending" or t < p.t - PadSim.EARLY_S:
				continue
			if prev.distance_to(p.pos) < PadSim.CONTACT_M or Geometry3D.get_closest_point_to_segment(p.pos, prev, at).distance_to(p.pos) >= PadSim.CONTACT_M:
				continue
			if v.length() < PadSim.LAND_SPEED or rad_to_deg(v.angle_to(p.pos - prev)) > PadSim.APPROACH_DEG:
				continue
			var rank := absf(t - p.t) + (10.0 if p.hand != s else 0.0)
			if best.is_empty() or rank < best.rank:
				best = {"p": p, "rank": rank}
		if not best.is_empty():
			rearm[s] = t + PadSim.REARM_S
			land(best.p, s, v, t - best.p.t if phase == "round" else 0.0)


func land(p: Dictionary, hand: String, v: Vector3, offset: float) -> void:
	var j := PadSim.judge(p.punch, p.hand, hand, v, offset, good_speed)
	p.state = "landed"
	streak = streak + 1 if j.good else 0
	best_streak = maxi(best_streak, streak)
	var mult := BeatJudge.combo_mult(streak)
	score += j.points * mult
	var name := PadSim.say(p.punch, p.hand)
	if j.good:
		good += 1
		this_round.good += 1
	else:
		weak += 1
		this_round.weak += 1
		for f: String in j.faults:
			var key := f.get_slice(":", 0).get_slice(" ", 0) if f.begins_with("slow") or f.begins_with("early") or f.begins_with("late") else f
			this_round.faults[key] = int(this_round.faults.get(key, 0)) + 1
	thrown[p.punch] = int(thrown.get(p.punch, 0)) + 1
	recent.append([elapsed, j.speed])
	last = ("good %s  %.1f m/s" % [name, j.speed]) if j.good else ("weak %s: %s" % [name, ", ".join(j.faults)])
	happened.append(j.merged({"kind": "land", "punch": p.punch, "hand": hand, "want": p.hand, "name": name, "pos": p.pos, "mult": mult}))


# Punches landed per minute and their mean speed over the last RATE_WINDOW_S, for the effort estimate.
func pace() -> Vector2:
	recent = recent.filter(func(r: Array) -> bool: return r[0] > elapsed - RATE_WINDOW_S)
	if recent.is_empty():
		return Vector2.ZERO
	var speed := 0.0
	for r in recent:
		speed += r[1]
	return Vector2(recent.size() * 60.0 / RATE_WINDOW_S, speed / recent.size())


# --- swings ---

# Swings show from their wind-up; the glove can hit only while it is swinging (PadSim.glove).
func step_swings(t: float, head: Vector3) -> void:
	for s in swings:
		if s.state == "pending" and t >= s.t - s.tele * beat_s:
			s.state = "windup"
			happened.append({"kind": "windup", "swing": s.swing, "t": s.t})
		if s.state != "windup":
			continue
		var g0: Variant = PadSim.glove(s.swing, s.get("seen", t) - s.t)
		var g1: Variant = PadSim.glove(s.swing, t - s.t)
		s.seen = t
		if g0 != null and g1 != null and PadSim.glove_hits(g0, g1, head_prev - stance, head - stance, PadSim.CLEAR_M[defence]):
			s.state = "hit"
			hurts += 1
			this_round.hurts += 1
			score = maxi(0, score - HURT_POINTS)
			last = "hit by the %s" % swing_name(s.swing)
			happened.append({"kind": "hurt", "swing": s.swing, "pos": head})
		elif t > s.t + PadSim.SWING_S:
			s.state = "slipped"
			slips += 1
			this_round.slips += 1
			score += SLIP_POINTS
			last = "slipped the %s" % swing_name(s.swing)
			happened.append({"kind": "slip", "swing": s.swing})


func swing_now() -> Dictionary:
	for s in swings:
		if s.state == "windup":
			return s
	return {}


# Past the moment punch p could still land: never in the warm-up, which waits for the player.
func late(p: Dictionary, t: float) -> bool:
	return phase != "guide" and t > p.t + PadSim.LATE_S


# Whether punch p still wants hitting at t: its mitt is held up for it and its call shown.
func waiting(p: Dictionary, t: float) -> bool:
	return p.state == "pending" and not late(p, t)


# The combo being called or thrown at song time t: its punches, or [] between combos.
func call_at(t: float) -> Array:
	var lead := PadSim.CALL_BEATS * beat_s
	for p in punches:
		if late(p, t):
			continue
		var combo := punches.filter(func(q: Dictionary) -> bool: return q.combo == p.combo)
		return combo if t >= combo[0].t - lead else []
	return []


# The round's verdict for the rest: share good, the most common fault, defence.
static func summary_text(s: Dictionary) -> String:
	var landed: int = s.good + s.weak
	var total: int = landed + s.missed
	var lines := ["%d%% good  (%d of %d)" % [roundi(100.0 * s.good / maxi(total, 1)), s.good, total]]
	if not s.faults.is_empty():
		var top: String = s.faults.keys().reduce(func(a: String, b: String) -> String: return a if s.faults[a] >= s.faults[b] else b)
		lines.append("most often: %s (%d)" % [top, s.faults[top]])
	lines.append("slipped %d, hit %d" % [s.slips, s.hurts])
	return "\n".join(lines)


func status() -> Dictionary:
	var length := round_len if phase == "round" else rest_s
	return {"phase": phase, "round": "%d/%d" % [round, rounds], "left": snappedf(maxf(length - clock, 0.0), 1.0),
			"score": score, "good": good, "weak": weak, "missed": missed, "hurts": hurts, "slips": slips,
			"combo": "x%d (%d)" % [BeatJudge.combo_mult(streak), streak], "last": last, "guide": guide_step if phase == "guide" else -1}


static func swing_name(swing: String) -> String:
	return {"hook_l": "hook from the left", "hook_r": "hook from the right"}.get(swing, swing)


static func arr_vec(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])
