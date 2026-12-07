class_name BeatshotWorld
extends RefCounted

# Game state, no nodes. Positions are in the room, relative to `centre` (the stance at play start): the player stays
# put and the level comes toward them at the rail's speed, so `travel` is how far the rail has carried them.

const START_HEALTH := 10
const TARGETS := ["drone", "gunner", "heavy"]
const OBSTACLES := ["bar", "wall"]
# Beats a target stays after landing before it escapes; a gunner stays until it has fired all its shots, then one more.
const LINGER_BEATS := 2
const OBSTACLE_BEATS := 8.0
# Obstacles still need to come at you when the rail is off.
const STILL_OBSTACLE_SPEED := 4.0
const GONE_M := 3.0
const BOLT_LIFE_S := 15.0
const FIRE_UP_M := 0.3

var rail_m_per_beat := 0.0
var rail := 0.0
var travel := 0.0
var bolt_speed := 6.0
var practice := false
var hands_matter := false
var beats := PackedFloat64Array()
var beat_s := 0.5
var centre := Vector3.ZERO

var pending: Array = []
var things: Array[Dictionary] = []
var bolts: Array[Dictionary] = []
var happened: Array[Dictionary] = []
var health := START_HEALTH
var score := 0
var streak := 0
var best_streak := 0
# Kills by BeatJudge.timing, for the results board.
var timings := {"on": 0, "early": 0, "late": 0}
var kills := 0
var escaped := 0
var dodged := 0
var next_id := 0
# The last hit's judgement, for the board: "on", "early 80 ms", "late 140 ms".
var last_timing := ""


func new_game(events: Array, bpm: float, at := Vector3.ZERO) -> void:
	beat_s = 60.0 / bpm
	rail = BeatshotSim.speed(bpm, rail_m_per_beat)
	travel = 0.0
	centre = Vector3(at.x, 0.0, at.z)
	pending = events.map(func(e: Dictionary) -> Dictionary: return e.merged({"show": show_time(e)}))
	pending.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.show < b.show)
	things.clear()
	bolts.clear()
	happened.clear()
	health = START_HEALTH
	score = 0
	streak = 0
	best_streak = 0
	timings = {"on": 0, "early": 0, "late": 0}
	kills = 0
	escaped = 0
	dodged = 0
	last_timing = ""


func show_time(e: Dictionary) -> float:
	if e.kind in TARGETS:
		return BeatshotSim.appear_time(e, beat_s)
	return e.t - OBSTACLE_BEATS * beat_s


func over() -> bool:
	return health <= 0


func step(t: float, dt: float, head: Vector3) -> void:
	if over():
		return
	travel = rail * t
	while not pending.is_empty() and pending[0].show <= t:
		show(pending.pop_front())
	for th in things:
		if th.kind in TARGETS:
			step_target(th, t, head)
		else:
			step_obstacle(th, t, head)
	things = things.filter(func(th: Dictionary) -> bool: return th.alive and not over())
	step_bolts(dt, head)
	if over():
		bolts.clear()


func show(e: Dictionary) -> void:
	var th := e.duplicate()
	th.merge({"id": next_id, "alive": true})
	next_id += 1
	if e.kind in TARGETS:
		th.merge({"hp": BeatshotSim.HP[e.kind], "shots_left": int(e.get("shots", 0)), "landed": false,
				"appear_t": e.show, "land": centre + BeatshotSim.polar(e.az, e.el, e.dist)})
		place_target(th, e.show)
		happened.append({"kind": "spawn", "id": th.id, "target": th})
	else:
		th.merge({"spent": false, "side": e.get("side", ""), "y": float(e.get("y", 0.0))})
		th.pos = obstacle_pos(th, e.show)
	things.append(th)


func leave_t(th: Dictionary) -> float:
	return th.t + (LINGER_BEATS + int(th.get("shots", 0))) * beat_s


# `land` is where the target is on its beat, `cover` (step moves) where it hid; both ride the rail like the level.
func place_target(th: Dictionary, t: float) -> void:
	th.pos = centre + BeatshotSim.target_pos(th, t, beat_s, rail)
	th.land = centre + BeatshotSim.polar(th.az, th.el, th.dist) + Vector3(0, 0, rail * (t - th.t))
	if th.move.begins_with("step"):
		th.cover = centre + BeatshotSim.cover_pos(th, t, rail)


func step_target(th: Dictionary, t: float, head: Vector3) -> void:
	place_target(th, t)
	th.landed = t >= th.t
	var fired: int = int(th.get("shots", 0)) - th.shots_left
	if th.shots_left > 0 and t >= th.t + (fired + 1) * beat_s:
		fire(th, head)
	if t >= leave_t(th):
		th.alive = false
		escaped += 1
		streak = 0
		happened.append({"kind": "escape", "id": th.id, "pos": th.pos})
		hurt("escape")


func obstacle_pos(th: Dictionary, t: float) -> Vector3:
	return centre + Vector3(0, 0, -(th.t - t) * (rail if rail > 0.0 else STILL_OBSTACLE_SPEED))


func step_obstacle(th: Dictionary, t: float, head: Vector3) -> void:
	th.pos = obstacle_pos(th, t)
	if t >= th.t and not th.spent:
		th.spent = true
		var local := head - centre
		match th.kind:
			"bar":
				if BeatshotSim.bar_hits(th.y, local.y):
					hurt("bar")
			"wall":
				if BeatshotSim.wall_hits(-1.0 if th.side == "l" else 1.0, local.x):
					hurt("wall")
	if th.pos.z - centre.z > GONE_M:
		th.alive = false


func hurt(what: String) -> void:
	happened.append({"kind": "hurt", "what": what})
	if not practice:
		health -= 1


func fire(th: Dictionary, head: Vector3) -> void:
	var origin: Vector3 = th.pos + Vector3(0, FIRE_UP_M, 0)
	var dir := (head - origin).normalized()
	bolts.append({"id": next_id, "pos": origin, "vel": dir * bolt_speed, "from": th.id, "age": 0.0, "done": false})
	next_id += 1
	th.shots_left -= 1
	happened.append({"kind": "fire", "id": th.id, "pos": origin})


# A bolt is dodged once it is past the head along its own flight.
func step_bolts(dt: float, head: Vector3) -> void:
	for b in bolts:
		var from: Vector3 = b.pos
		b.pos = from + b.vel * dt
		b.age += dt
		if BeatshotSim.bolt_hits(from, b.pos, head):
			b.done = true
			hurt("bolt")
		elif (b.pos - head).dot(b.vel) > 0.0 and (from - head).dot(b.vel) <= 0.0:
			b.done = true
			dodged += 1
			score += 1
			happened.append({"kind": "dodge", "pos": b.pos})
		elif b.age > BOLT_LIFE_S:
			b.done = true
	bolts = bolts.filter(func(b: Dictionary) -> bool: return not b.done)


# Hitscan: the bullet takes the target its ray points at best, aim assist included, at the pull; the bullet event
# runs to that target's centre and carries when it arrives there.
# A hit is judged against the beat its target is due on: where it lands, and for a heavy's later bullets the beats after.
func shoot(hand: String, origin: Vector3, dir: Vector3, t: float) -> Dictionary:
	var target: Dictionary = {}
	var best := INF
	for th in targets():
		var miss := BeatshotSim.ray_miss(origin, dir, th.kind, th.pos) / origin.distance_to(th.pos)
		if miss <= 0.0 and miss < best:
			best = miss
			target = th
	var to: Vector3 = origin + dir * BeatshotSim.MISS_M if target.is_empty() else target.pos
	var shot := {"kind": "shot", "hand": hand, "from": origin, "to": to, "hit": not target.is_empty(),
			"id": target.get("id", -1), "arrive": t + origin.distance_to(to) / BeatshotSim.BULLET_SPEED}
	happened.append(shot)
	if target.is_empty():
		return {"hit": false}
	if hands_matter and target.hand != hand:
		streak = 0
		happened.append({"kind": "wrong_hand", "id": target.id, "pos": target.pos})
		return {"hit": false, "wrong_hand": true}
	var offset: float = t - (target.t + (BeatshotSim.HP[target.kind] - target.hp) * beat_s)
	var timing := BeatJudge.timing(offset)
	last_timing = BeatJudge.label(offset)
	target.hp -= 1
	if target.hp > 0:
		happened.append({"kind": "hit", "id": target.id, "pos": target.pos, "hp": target.hp, "offset": offset, "timing": timing})
		return {"hit": true, "kill": false, "offset": offset, "timing": timing}
	var points := BeatJudge.shot_points(offset)
	streak = BeatJudge.streak_after(streak, points)
	best_streak = maxi(best_streak, streak)
	timings[timing] += 1
	var mult := BeatJudge.combo_mult(streak)
	score += points * mult
	kills += 1
	target.alive = false
	happened.append({"kind": "kill", "id": target.id, "pos": target.pos, "points": points, "mult": mult, "at": shot.arrive,
			"offset": offset, "timing": timing})
	return {"hit": true, "kill": true, "offset": offset, "timing": timing, "points": points, "mult": mult}


# The song's numbers for the results board (Results.finish): a target that got away is a miss.
func tally() -> Dictionary:
	return {"score": score, "timings": timings.duplicate(), "misses": escaped, "max_combo": best_streak}


func targets() -> Array[Dictionary]:
	return things.filter(func(th: Dictionary) -> bool: return th.kind in TARGETS and th.alive)


func state(t: float) -> Dictionary:
	return {
		"time": t, "beat": beats.bsearch(t, false) - 1, "health": health, "score": score, "over": over(),
		"combo": {"streak": streak, "mult": BeatJudge.combo_mult(streak)}, "kills": kills, "escaped": escaped,
		"dodged": dodged, "rail": rail, "travel": travel, "centre": arr(centre),
		"targets": targets().map(func(th: Dictionary) -> Dictionary:
				return {"id": th.id, "kind": th.kind, "hand": th.hand, "move": th.move, "t": th.t, "pos": arr(th.pos), "hp": th.hp, "landed": th.landed}),
		"obstacles": things.filter(func(th: Dictionary) -> bool: return th.kind in OBSTACLES).map(func(th: Dictionary) -> Dictionary:
				return {"kind": th.kind, "t": th.t, "pos": arr(th.pos)}),
		"bolts": bolts.map(func(b: Dictionary) -> Dictionary: return {"id": b.id, "pos": arr(b.pos), "vel": arr(b.vel)}),
	}


static func arr(v: Vector3) -> Array:
	return [snappedf(v.x, 0.001), snappedf(v.y, 0.001), snappedf(v.z, 0.001)]
