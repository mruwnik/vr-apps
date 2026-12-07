class_name WeaveWorld
extends RefCounted
# Game state, no nodes. `stance` is the head where the song started, in the room; the player stays there and leans,
# while the rail carries the level past (`travel`, scenery only). Enemies ride along beside the player, so the map's
# positions and timings hold at any rail speed. Events for the view go to `happened`.

const FORMAT := "weave/1"
const ENEMIES := ["sentry", "brute", "wisp"]
const OBSTACLES := ["bar", "wall"]
const SHIELD := 5
const REGEN_S := 4.0
# An enemy waits this many beats past its last bullet (or its landing) before it leaves.
const LINGER_BEATS := 2
# Obstacles come down the rail for this many beats, at least this fast when the rail is slow or off.
const OBSTACLE_BEATS := 8.0
const OBSTACLE_MIN_SPEED := 4.0
const GONE_M := 3.0
# A bullet cannot be shot until it is this old, so a shot at an enemy on the beat it fires kills the enemy, not
# the bullet just leaving it.
const BULLET_ARM_S := 0.3
# Bullets that pass nearer than DODGE_M count as dodged, nearer than CLOSE_M as close.
const DODGE_M := 0.6
const BULLET_PAST_M := 6.0
const CLOSE_M := 0.35
const BULLET_POINTS := 20
const DODGE_POINTS := 5
const CLOSE_POINTS := 10

var rail_m_per_beat := 1.0
var rail := 0.0
var travel := 0.0
var no_fail := true
var beats := PackedFloat64Array()
var beat_s := 0.5
var stance := Vector3(0, 1.6, 0)

var events: Array = []
var pending: Array = []
var things: Array[Dictionary] = []
var bullets: Array[Dictionary] = []
var happened: Array[Dictionary] = []
var shield := SHIELD
var last_hurt := -INF
var regen_at := INF
var downs := 0
var score := 0
var streak := 0
var best_streak := 0
# Kills by BeatJudge.timing, for the results board.
var timings := {"on": 0, "early": 0, "late": 0}
var kills := 0
var escaped := 0
var dodged := 0
var hurts := 0
var shots_fired := 0
var shots_hit := 0
var next_id := 0
var last_timing := ""
var head_prev := Vector3.ZERO
var now := 0.0


func new_game(map_events: Array, bpm: float, at: Vector3) -> void:
	beat_s = 60.0 / bpm
	rail = bpm / 60.0 * rail_m_per_beat
	stance = at
	events = map_events
	pending = map_events.map(func(e: Dictionary) -> Dictionary: return e.merged({"show": show_time(e)}))
	pending.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.show < b.show)
	things.clear()
	bullets.clear()
	happened.clear()
	shield = SHIELD
	last_hurt = -INF
	regen_at = INF
	for k in ["downs", "score", "streak", "best_streak", "kills", "escaped", "dodged", "hurts", "shots_fired", "shots_hit"]:
		set(k, 0)
	travel = 0.0
	last_timing = ""
	timings = {"on": 0, "early": 0, "late": 0}
	head_prev = at
	now = 0.0


func show_time(e: Dictionary) -> float:
	if e.kind in ENEMIES:
		return e.t - e.tele * beat_s
	return e.t - OBSTACLE_BEATS * beat_s


func over() -> bool:
	return shield <= 0 and not no_fail


func obstacle_speed() -> float:
	return maxf(rail, OBSTACLE_MIN_SPEED)


func step(t: float, dt: float, head: Vector3) -> void:
	if over():
		return
	now = t
	travel = rail * t
	while not pending.is_empty() and pending[0].show <= t:
		show(pending.pop_front())
	for th in things:
		if th.kind in ENEMIES:
			step_enemy(th, t)
		else:
			step_obstacle(th, t, head)
	things = things.filter(func(th: Dictionary) -> bool: return th.alive)
	step_bullets(t, dt, head)
	regenerate(t)
	head_prev = head


func show(e: Dictionary) -> void:
	var th := e.duplicate()
	th.merge({"id": next_id, "alive": true, "appear_t": e.show})
	next_id += 1
	if e.kind in ENEMIES:
		th.merge({"hp": WeaveSim.HP[e.kind], "fired": 0, "landed": false, "land": stance + WeaveSim.polar(e.az, e.el, e.dist),
				"leave_t": leave_t(e)})
		th.pos = stance + WeaveSim.enemy_pos(e, e.show, beat_s)
		happened.append({"kind": "spawn", "id": th.id, "enemy": th})
	else:
		th.pos = obstacle_pos(th, e.show)
	things.append(th)


func leave_t(e: Dictionary) -> float:
	var last: float = e.t
	for s in e.get("shots", []):
		last = maxf(last, s.t)
	return last + LINGER_BEATS * beat_s


func step_enemy(th: Dictionary, t: float) -> void:
	th.pos = stance + WeaveSim.enemy_pos(th, t, beat_s)
	th.landed = t >= th.t
	var shots: Array = th.get("shots", [])
	while th.fired < shots.size() and t >= shots[th.fired].t:
		fire(th, shots[th.fired])
		th.fired += 1
	if t >= th.leave_t:
		th.alive = false
		escaped += 1
		streak = 0
		happened.append({"kind": "escape", "id": th.id, "pos": th.pos})


func fire(th: Dictionary, shot: Dictionary) -> void:
	var from := stance + WeaveSim.bullet_from(th)
	var to := stance + WeaveSim.bullet_to(shot)
	var b := {"id": next_id, "from": from, "to": to, "fire_t": float(shot.t), "at": float(shot.at), "enemy": th.id, "done": false}
	next_id += 1
	b.pos = bullet_pos(b, now)
	bullets.append(b)
	happened.append({"kind": "fire", "id": th.id, "bullet": b.id, "pos": from, "to": to})


func bullet_pos(b: Dictionary, t: float) -> Vector3:
	return WeaveSim.bullet_pos(b.from, b.to, b.fire_t, b.at, t)


# A bullet is dodged once it is past the head along its own flight without touching it.
func step_bullets(t: float, _dt: float, head: Vector3) -> void:
	for b in bullets:
		var was: Vector3 = b.pos
		b.pos = bullet_pos(b, t)
		var dir: Vector3 = (b.to - b.from).normalized()
		if WeaveSim.bullet_hits(was, b.pos, head_prev, head):
			b.done = true
			hurt("bullet", b.pos)
		elif (b.pos - head).dot(dir) > 0.0 and (was - head_prev).dot(dir) <= 0.0:
			var miss := Geometry3D.get_closest_point_to_segment(head, was, b.pos).distance_to(head)
			if miss < DODGE_M:
				var close := miss < CLOSE_M
				dodged += 1
				score += CLOSE_POINTS if close else DODGE_POINTS
				happened.append({"kind": "dodge", "id": b.id, "pos": b.pos, "miss": miss, "close": close})
		if (b.pos - head).dot(dir) > BULLET_PAST_M:
			b.done = true
	bullets = bullets.filter(func(b: Dictionary) -> bool: return not b.done)


func obstacle_pos(th: Dictionary, t: float) -> Vector3:
	return Vector3(stance.x, 0.0, stance.z - (th.t - t) * obstacle_speed())


# An obstacle hits when it passes the head, judged by the head's offset from the stance.
func step_obstacle(th: Dictionary, t: float, head: Vector3) -> void:
	var was: Vector3 = th.pos
	th.pos = obstacle_pos(th, t)
	if was.z < head.z and th.pos.z >= head.z:
		var off := head - stance
		if WeaveSim.obstacle_hits(th, Vector2(off.x, off.y)):
			hurt(th.kind, Vector3(head.x, head.y + WeaveSim.HEAD_TOP, head.z))
		else:
			happened.append({"kind": "clear", "what": th.kind, "id": th.id})
	if th.pos.z - stance.z > GONE_M:
		th.alive = false


func hurt(what: String, at: Vector3) -> void:
	hurts += 1
	streak = 0
	last_hurt = now
	regen_at = now + REGEN_S
	if shield > 0:
		shield -= 1
	elif no_fail:
		downs += 1
	happened.append({"kind": "hurt", "what": what, "pos": at, "shield": shield})


func regenerate(t: float) -> void:
	if shield >= SHIELD or shield <= 0 and not no_fail:
		regen_at = INF
		return
	if t >= regen_at:
		shield += 1
		regen_at = t + REGEN_S
		happened.append({"kind": "regen", "shield": shield})


func nearest_beat(t: float) -> float:
	if beats.is_empty():
		return t
	var i := clampi(beats.bsearch(t), 0, beats.size() - 1)
	return beats[i] if i == 0 or absf(beats[i] - t) < absf(beats[i - 1] - t) else beats[i - 1]


# Hitscan at the pull: the ray takes the nearest thing along it that it hits, an enemy (with aim assist) or a bullet
# old enough to be out of its muzzle. Kills are judged against the nearest beat of the song.
func shoot(hand: String, origin: Vector3, dir: Vector3, t: float) -> Dictionary:
	shots_fired += 1
	var best := {}
	var best_d := INF
	for th in enemies():
		if WeaveSim.ray_miss(origin, dir, th.pos, WeaveSim.HIT_R[th.kind]) <= 0.0 and origin.distance_to(th.pos) < best_d:
			best_d = origin.distance_to(th.pos)
			best = th
	for b in bullets:
		if t - b.fire_t < BULLET_ARM_S:
			continue
		var closest := Geometry3D.get_closest_point_to_segment(b.pos, origin, origin + dir * WeaveSim.RAY_M)
		if closest.distance_to(b.pos) <= WeaveSim.BULLET_SHOT_R and origin.distance_to(b.pos) < best_d:
			best_d = origin.distance_to(b.pos)
			best = b
	var to: Vector3 = origin + dir * WeaveSim.RAY_M * 0.6 if best.is_empty() else best.pos
	var shot := {"kind": "shot", "hand": hand, "from": origin, "to": to, "hit": not best.is_empty(),
			"arrive": t + origin.distance_to(to) / WeaveSim.SHOT_SPEED}
	happened.append(shot)
	if best.is_empty():
		streak = 0
		return {"hit": false}
	shots_hit += 1
	var mult := BeatJudge.combo_mult(streak)
	if not best.has("kind"):
		best.done = true
		bullets = bullets.filter(func(b: Dictionary) -> bool: return not b.done)
		score += BULLET_POINTS * mult
		happened.append({"kind": "downed", "id": best.id, "hand": hand, "pos": best.pos, "points": BULLET_POINTS, "mult": mult, "at": shot.arrive})
		return {"hit": true, "bullet": true, "points": BULLET_POINTS, "mult": mult}
	var offset := t - nearest_beat(t)
	var timing := BeatJudge.timing(offset)
	last_timing = BeatJudge.label(offset)
	best.hp -= 1
	if best.hp > 0:
		happened.append({"kind": "crack", "id": best.id, "pos": best.pos, "at": shot.arrive, "offset": offset, "timing": timing})
		return {"hit": true, "kill": false, "offset": offset, "timing": timing}
	var points := BeatJudge.shot_points(offset)
	streak = BeatJudge.streak_after(streak, points)
	best_streak = maxi(best_streak, streak)
	timings[timing] += 1
	mult = BeatJudge.combo_mult(streak)
	score += points * mult
	kills += 1
	best.alive = false
	things = things.filter(func(th: Dictionary) -> bool: return th.alive)
	happened.append({"kind": "kill", "id": best.id, "hand": hand, "enemy": best.kind, "pos": best.pos, "points": points, "mult": mult,
			"at": shot.arrive, "offset": offset, "timing": timing})
	return {"hit": true, "kill": true, "offset": offset, "timing": timing, "points": points, "mult": mult}


# The song's numbers for the results board (Results.finish): an enemy that got away is a miss.
func tally() -> Dictionary:
	return {"score": score, "timings": timings.duplicate(), "misses": escaped, "max_combo": best_streak,
			"note": "dodged %d · hit %d times · shots on target %d%%" % [dodged, hurts, roundi(accuracy() * 100.0)]}


func accuracy() -> float:
	return float(shots_hit) / shots_fired if shots_fired > 0 else 0.0


func enemies() -> Array[Dictionary]:
	return things.filter(func(th: Dictionary) -> bool: return th.kind in ENEMIES and th.alive)


func obstacles() -> Array[Dictionary]:
	return things.filter(func(th: Dictionary) -> bool: return th.kind in OBSTACLES)


func state(t: float) -> Dictionary:
	return {
		"time": t, "shield": shield, "downs": downs, "score": score, "over": over(), "kills": kills, "escaped": escaped,
		"dodged": dodged, "hurts": hurts, "accuracy": snappedf(accuracy(), 0.001),
		"combo": {"streak": streak, "mult": BeatJudge.combo_mult(streak), "best": best_streak},
		"rail": rail, "travel": travel, "stance": arr(stance),
		"enemies": enemies().map(func(th: Dictionary) -> Dictionary:
				return {"id": th.id, "kind": th.kind, "t": th.t, "pos": arr(th.pos), "hp": th.hp, "landed": th.landed}),
		"obstacles": obstacles().map(func(th: Dictionary) -> Dictionary: return {"kind": th.kind, "t": th.t, "pos": arr(th.pos)}),
		"bullets": bullets.map(func(b: Dictionary) -> Dictionary: return {"id": b.id, "pos": arr(b.pos), "at": b.at}),
	}


static func arr(v: Vector3) -> Array:
	return [snappedf(v.x, 0.001), snappedf(v.y, 0.001), snappedf(v.z, 0.001)]
