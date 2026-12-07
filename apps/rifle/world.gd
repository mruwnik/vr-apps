class_name RifleWorld
extends RefCounted
# The range's rules, no nodes: stages of targets, bullets in flight, hits, score. Stepped with step(dt); every path
# is a closed-form function of time, so results do not depend on the tick rate.
#
# A round is five stages, each a real discipline at the range: steel plates out to the berm (drop), a running target
# on a rail (lead at constant speed), going-away clays from the trap house, crossing clays from the high houses, and
# springing teal clays out of the reeds. The next round is a level up if at least half the targets fell.

const STAND := Vector3.ZERO
const BERM_Z := -150.0
const BERM_H := 8.0
# Pond and reeds off to the right, clear of the lines to the plates and the runner.
const POND_AT := Vector3(19.0, 0.0, -21.0)
const POND_R := 5.0
# The pond is an ellipse, POND_SQUASH as deep (z) as wide.
const POND_SQUASH := 0.7
const TRAP_AT := Vector3(0.0, 0.0, -15.0)
const HIGH_HOUSES := [Vector3(-28.0, 0.0, -34.0), Vector3(28.0, 0.0, -34.0)]
const HIGH_HOUSE_Y := 4.5
const REEDS := [Vector3(12.0, 0.0, -27.0), Vector3(27.0, 0.0, -24.0)]
const RAIL_X := 12.0
# Above eye height, so the start prompt in front of the stand does not cover it.
const START_AT := Vector3(0.0, 2.7, -12.0)

# A touch over a standard 108 mm clay, for the headset's resolution at 30 m.
const CLAY_R := 0.07
const BULLET_LIFE_S := 2.0
const NEAR_M := 4.0
# A near miss is told this long after the closest pass (the bullet is ~17 m on by then).
const REPORT_AFTER_S := 0.05
const BREAK_S := 3.0
# A finished round's result stays up this long before the START gong comes back.
const RESULT_S := 6.0
const PLATES_S := 25.0
const RUNNER_SIZE := Vector2(0.6, 0.33)
const BULL := Vector2(0.28, 0.08)
const BULL_R := 0.12
const RUNNER_Y := 0.75
const RUNNER_Z := -45.0
const STAGES := ["plates", "runner", "trap", "crossers", "teal"]
const LEVEL_UP := 0.5

var muzzle_ms := 340.0
var clay_margin := 0.05
var auto := true

var time := 0.0
var targets: Array[Dictionary] = []
var bullets: Array[Dictionary] = []
var events: Array[Dictionary] = []
# Every event since the world began (tests read this; the app drains `events` each tick).
var log: Array[Dictionary] = []
var rng := RandomNumberGenerator.new()
var next_id := 0

var level := 1
var score := 0
var best := 0
var hits := 0
var launched := 0
var shots := 0
var phase := "idle"
var stage := -1
var stage_t0 := 0.0
var stage_hits := 0
var stage_count := 0
var schedule: Array[Dictionary] = []
var played := false
var round_t0 := 0.0
var ended_at := -INF
var last := {}


func _init() -> void:
	rng.randomize()


func seed_with(s: int) -> void:
	rng.seed = s


# --- target makers ---

static func plate(at: Vector3, t0: float) -> Dictionary:
	var d := Vector2(at.x, at.z).length()
	return {"kind": "plate", "path": "static", "p0": at, "vel": Vector3.ZERO, "k": 0.0, "t0": t0,
			"r": 0.12 + 0.0025 * d, "points": 10 + roundi(d / 10.0)}


static func start_plate() -> Dictionary:
	return {"kind": "start", "path": "static", "p0": START_AT, "vel": Vector3.ZERO, "k": 0.0, "t0": 0.0, "r": 0.45, "points": 0}


# A running target crossing a rail from `from` at `speed` (sign is direction), centre at RUNNER_Y.
static func runner(from: Vector3, speed: float, t0: float) -> Dictionary:
	var to := Vector3(-from.x, from.y, from.z)
	return {"kind": "runner", "path": "rail", "p0": from + Vector3(0, RUNNER_Y, 0), "vel": Vector3(speed, 0, 0), "k": 0.0, "t0": t0,
			"until": t0 + absf(to.x - from.x) / absf(speed), "points": 10}


static func clay(from: Vector3, vel: Vector3, t0: float, sub: String) -> Dictionary:
	return {"kind": "clay", "sub": sub, "path": "clay", "p0": from, "vel": vel, "k": 0.3, "t0": t0, "points": 20 if sub == "teal" else 15}


func add_target(t: Dictionary) -> Dictionary:
	t.id = next_id
	next_id += 1
	t.alive = true
	targets.append(t)
	return t


func target_at(t: Dictionary, at: float) -> Vector3:
	var s: float = at - t.t0
	match t.path:
		"rail":
			return t.p0 + t.vel * s
		"clay":
			return RifleSim.clay_at(t.p0, t.vel, t.k, s)
	return t.p0


func target_vel(t: Dictionary, at: float) -> Vector3:
	return RifleSim.clay_vel(t.vel, t.k, at - t.t0) if t.path == "clay" else t.vel


# Plates and the runner are flat, facing the stand; clays are spheres.
func normal_of(t: Dictionary) -> Vector3:
	if t.path == "rail":
		return Vector3.BACK
	var flat := Vector3(STAND.x - t.p0.x, 0.0, STAND.z - t.p0.z)
	return flat.normalized()


func ground_y(p: Vector3) -> float:
	return 0.0 if p.z > BERM_Z else minf((BERM_Z - p.z) * 0.8, BERM_H)


func surface(p: Vector3) -> String:
	if p.z <= BERM_Z:
		return "berm"
	return "water" if Vector2(p.x - POND_AT.x, (p.z - POND_AT.z) / POND_SQUASH).length() < POND_R else "ground"


# --- the round ---

func start_round(at_level := level) -> void:
	level = at_level
	score = 0
	hits = 0
	launched = 0
	shots = 0
	played = true
	last = {}
	round_t0 = time
	clear_targets()
	begin_stage(0)


func new_game() -> void:
	ended_at = -INF
	level = 1
	score = 0
	hits = 0
	launched = 0
	shots = 0
	played = false
	phase = "idle"
	stage = -1
	last = {}
	clear_targets()


func round_over() -> bool:
	return played and phase == "idle"


func clear_targets() -> void:
	targets.clear()
	schedule.clear()


func begin_stage(i: int) -> void:
	stage = i
	phase = "stage"
	stage_t0 = time
	stage_hits = 0
	schedule = make_stage(STAGES[i], time)
	stage_count = schedule.size()
	emit({"kind": "stage", "name": STAGES[i], "index": i, "level": level, "count": stage_count})


func make_stage(name: String, t0: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var hard := 1.0 + 0.12 * (level - 1)
	match name:
		"plates":
			var xs := [-4.0, 3.0, -1.5, 5.0, 0.5]
			for i in 5:
				var d := minf([25.0, 40.0, 60.0, 80.0, 100.0][i] * (1.0 + 0.1 * (level - 1)), 140.0)
				out.append(plate(Vector3(xs[i] * d / 50.0, 0.8 + 0.006 * d, -d), t0 + 0.5))
		"runner":
			var z := RUNNER_Z
			var at := t0 + 0.5
			for i in 4 + level / 2:
				var dir := 1.0 if i % 2 == 0 else -1.0
				var speed := 3.0 * hard * rng.randf_range(0.9, 1.15)
				out.append(runner(Vector3(-dir * RAIL_X, 0.0, z), dir * speed, at))
				at = out[-1].until + 1.2
		"trap":
			var at := t0 + 1.0
			for i in 5:
				var pair := 2 if level >= 3 and i % 2 == 1 else 1
				for j in pair:
					var yaw := deg_to_rad(rng.randf_range(-25.0, 25.0) if pair == 1 else (j * 2 - 1) * rng.randf_range(10.0, 25.0))
					var pitch := deg_to_rad(rng.randf_range(9.0, 16.0))
					var v := Vector3(sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch)) * 22.0 * hard
					out.append(clay(TRAP_AT + Vector3(0, 0.7, 0), v, at, "trap"))
				at += 2.8 / sqrt(hard)
		"crossers":
			var at := t0 + 1.0
			for i in 6:
				var side := i % 2
				var from: Vector3 = HIGH_HOUSES[side] + Vector3(0, HIGH_HOUSE_Y, 0)
				var v := Vector3((1.0 - 2.0 * side) * rng.randf_range(16.0, 20.0) * hard, rng.randf_range(5.0, 8.0), rng.randf_range(-2.0, 3.0))
				out.append(clay(from, v, at, "crosser"))
				if level >= 4 and i % 3 == 2:
					var back: Vector3 = HIGH_HOUSES[1 - side] + Vector3(0, HIGH_HOUSE_Y, 0)
					out.append(clay(back, Vector3(-v.x, v.y, v.z), at + 0.4, "crosser"))
				at += 2.6 / sqrt(hard)
		"teal":
			var at := t0 + 1.0
			for i in 5:
				var pair := 2 if level >= 2 and i >= 3 else 1
				for j in pair:
					var from: Vector3 = REEDS[0].lerp(REEDS[1], rng.randf()) + Vector3(0, 0.4, 0)
					var v := Vector3(rng.randf_range(-2.5, 2.5), rng.randf_range(17.0, 21.0) * sqrt(hard), rng.randf_range(-1.5, 1.0))
					out.append(clay(from, v, at + 0.35 * j, "teal"))
				at += 3.0 / sqrt(hard)
	return out


func stage_done() -> bool:
	if not schedule.is_empty():
		return false
	if STAGES[stage] == "plates" and time - stage_t0 > PLATES_S:
		return true
	return targets.all(func(t: Dictionary) -> bool: return not t.alive)


func end_stage() -> void:
	schedule.clear()
	for t: Dictionary in targets:
		if t.alive:
			t.alive = false
			emit({"kind": "lost", "id": t.id, "target": t.kind, "pos": target_at(t, time)})
	targets.clear()
	emit({"kind": "stage_end", "name": STAGES[stage], "index": stage, "hits": stage_hits, "count": stage_count})
	if stage + 1 < STAGES.size():
		phase = "break"
		stage_t0 = time
		return
	phase = "idle"
	ended_at = time
	best = maxi(best, score)
	var ratio := float(hits) / maxf(launched, 1.0)
	emit({"kind": "round_end", "score": score, "hits": hits, "count": launched, "level": level, "up": ratio >= LEVEL_UP,
			"seconds": time - round_t0})
	if ratio >= LEVEL_UP:
		level += 1


# --- shooting ---

func shoot(origin: Vector3, dir: Vector3) -> void:
	shots += 1
	var b := {"id": next_id, "o": origin, "v": dir.normalized() * muzzle_ms, "t0": time, "near": {}, "reported": false, "aimed": aimed_at(origin, dir)}
	next_id += 1
	bullets.append(b)
	emit({"kind": "shot", "id": b.id, "pos": origin, "dir": dir.normalized()})


# The target a shot was meant for: the live one nearest the line of fire by angle. Near misses are told about it.
func aimed_at(origin: Vector3, dir: Vector3) -> int:
	var best := -1
	var least := INF
	for t: Dictionary in targets:
		if not t.alive or t.t0 > time:
			continue
		var angle := dir.angle_to(target_at(t, time) - origin)
		if angle < least:
			least = angle
			best = t.id
	return best


func bullet_at(b: Dictionary, at: float) -> Vector3:
	return RifleSim.bullet_at(b.o, b.v, at - b.t0)


func step(dt: float) -> void:
	var t1 := time + dt
	if auto:
		progress()
	for i in range(schedule.size() - 1, -1, -1):
		if schedule[i].t0 <= t1:
			var t := add_target(schedule[i])
			schedule.remove_at(i)
			launched += 1
			emit({"kind": "launch", "id": t.id, "target": t.kind, "sub": t.get("sub", ""), "pos": t.p0, "vel": t.vel})
	for b: Dictionary in bullets.duplicate():
		fly(b, time, t1)
	for t: Dictionary in targets:
		if not t.alive or t.t0 > t1:
			continue
		var gone: bool = (t.path == "rail" and t1 > t.until) or (t.path == "clay" and t1 > t.t0 + 0.2 and target_at(t, t1).y < ground_y(target_at(t, t1)))
		if gone:
			t.alive = false
			emit({"kind": "lost", "id": t.id, "target": t.kind, "pos": target_at(t, t1)})
	targets = targets.filter(func(t: Dictionary) -> bool: return t.alive)
	time = t1


func progress() -> void:
	match phase:
		"idle":
			if targets.is_empty() and time - ended_at >= RESULT_S:
				add_target(start_plate())
		"stage":
			if stage_done():
				end_stage()
		"break":
			if time - stage_t0 >= BREAK_S:
				begin_stage(stage + 1)


func fly(b: Dictionary, ta: float, tb: float) -> void:
	var p0 := bullet_at(b, ta)
	var p1 := bullet_at(b, tb)
	var first := {"s": INF}
	for t: Dictionary in targets:
		if not t.alive or t.t0 > ta:
			continue
		var c0 := target_at(t, ta)
		var c1 := target_at(t, tb)
		var hit := contact(t, p0, p1, c0, c1)
		if hit.s >= 0.0 and hit.s < first.s:
			first = hit.merged({"target": t})
		elif not b.reported and t.id == b.aimed and hit.d < b.near.get("d", NEAR_M):
			b.near = {"d": hit.d, "target": t, "off": hit.off, "at": hit.at, "time": lerpf(ta, tb, hit.sc)}
	if first.s < INF:
		hit_target(b, first, lerpf(ta, tb, first.s))
		return
	if not b.near.is_empty() and tb - b.near.time > REPORT_AFTER_S:
		report_near(b)
	var ground := ground_y(p1)
	if p1.y < ground:
		var s := crossing_ground(b, ta, tb)
		var at := bullet_at(b, lerpf(ta, tb, s))
		end_bullet(b)
		emit({"kind": "impact", "id": b.id, "pos": at, "on": surface(at), "dir": b.v.normalized()})
		return
	if tb - b.t0 > BULLET_LIFE_S:
		end_bullet(b)


func crossing_ground(b: Dictionary, ta: float, tb: float) -> float:
	var lo := 0.0
	var hi := 1.0
	for i in 20:
		var mid := (lo + hi) / 2.0
		var p := bullet_at(b, lerpf(ta, tb, mid))
		if p.y < ground_y(p):
			hi = mid
		else:
			lo = mid
	return hi


# Where within a tick (s in [0, 1], -1 for none) the bullet meets the target, and its closest pass for misses.
func contact(t: Dictionary, p0: Vector3, p1: Vector3, c0: Vector3, c1: Vector3) -> Dictionary:
	if t.path == "clay":
		var d0 := p0 - c0
		var dd := (p1 - p0) - (c1 - c0)
		var sc := RifleSim.closest(d0, dd)
		var off := d0 + dd * sc
		return {"s": RifleSim.sphere_entry(d0, dd, CLAY_R + clay_margin), "sc": sc, "d": off.length(), "off": off, "at": p0.lerp(p1, sc)}
	var n := normal_of(t)
	var f0 := (p0 - c0).dot(n)
	var f1 := (p1 - c1).dot(n)
	if f0 < 0.0 or f1 > 0.0:
		return {"s": -1.0, "d": INF}
	var s := f0 / maxf(f0 - f1, 1e-9)
	var at := p0.lerp(p1, s)
	var off := at - c0.lerp(c1, s)
	var inside: bool = off.length() <= t.r if t.path == "static" else inside_runner(t, off)
	return {"s": s if inside else -1.0, "sc": s, "d": off.length(), "off": off, "at": at}


func inside_runner(t: Dictionary, off: Vector3) -> bool:
	var e := Vector2(off.x / RUNNER_SIZE.x, off.y / RUNNER_SIZE.y)
	return e.length() <= 1.0


func bull_of(t: Dictionary) -> Vector3:
	return Vector3(signf(t.vel.x) * BULL.x, BULL.y, 0.0)


func hit_target(b: Dictionary, h: Dictionary, at_time: float) -> void:
	var t: Dictionary = h.target
	t.alive = false
	t.hit = true
	end_bullet(b)
	var points: int = t.points
	var bull: bool = t.kind == "runner" and h.off.distance_to(bull_of(t)) <= BULL_R
	if bull:
		points *= 2
	if t.kind == "start":
		emit({"kind": "hit", "id": t.id, "target": "start", "pos": h.at, "time": at_time, "points": 0, "dir": b.v.normalized()})
		start_round(level)
		return
	score += points
	hits += 1
	stage_hits += 1
	last = {"target": t.kind, "points": points}
	emit({"kind": "hit", "id": t.id, "target": t.kind, "sub": t.get("sub", ""), "pos": h.at, "time": at_time, "points": points,
			"bull": bull, "vel": target_vel(t, at_time), "dir": b.v.normalized(), "distance": STAND.distance_to(h.at)})


func end_bullet(b: Dictionary) -> void:
	bullets.erase(b)
	report_near(b)


# A bullet that has passed its closest target without hitting it reports how it passed, once.
func report_near(b: Dictionary) -> void:
	var n: Dictionary = b.near
	b.near = {}
	if n.is_empty() or n.target.get("hit", false):
		return
	b.reported = true
	var t: Dictionary = n.target
	var vel := target_vel(t, n.time)
	var moving := vel.length() > 0.1
	var lead: float = n.off.dot(vel.normalized()) if moving else 0.0
	var side: float = n.off.dot(b.v.cross(Vector3.UP).normalized())
	last = {"target": t.kind, "points": 0, "moving": moving, "lead": lead, "side": side, "rise": n.off.y, "d": n.d}
	emit({"kind": "near", "id": b.id, "target": t.kind, "pos": n.at, "target_pos": target_at(t, n.time), "off": n.off, "moving": moving,
			"lead": lead, "side": side, "rise": n.off.y, "d": n.d})


# How a miss passed, in words: along the target's path for movers, else up/down and left/right.
static func miss_words(e: Dictionary) -> String:
	var parts := []
	var across: float = e.lead if e.moving else e.side
	var words: Array = ["behind", "ahead"] if e.moving else ["left", "right"]
	if absf(across) >= 0.05:
		parts.append("%.1f m %s" % [absf(across), words[1] if across > 0 else words[0]])
	if absf(e.rise) >= 0.05:
		parts.append("%.1f m %s" % [absf(e.rise), "high" if e.rise > 0 else "low"])
	return ", ".join(parts) if parts else "%.2f m off" % e.d


func emit(e: Dictionary) -> void:
	e.t = time
	events.append(e)
	log.append(e)
