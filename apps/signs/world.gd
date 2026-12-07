class_name SignsWorld
extends RefCounted

# Enemies, projectiles and spells, no nodes. The player stands at `head`; enemies come down the pass along -Z.
const KINDS := {
	"bat": {"speed": 3.0, "hp": 1, "radius": 0.35, "y": 1.7, "throw_s": 2.5, "hover_m": 7.0, "melee": false, "walks": false},
	"golem": {"speed": 1.0, "hp": 3, "radius": 0.7, "y": 1.0, "throw_s": 4.0, "hover_m": 0.0, "melee": true, "walks": true},
	"wraith": {"speed": 2.0, "hp": 1, "radius": 0.5, "y": 1.3, "throw_s": 3.0, "hover_m": 0.0, "melee": true, "walks": false},
	"target": {"speed": 0.0, "hp": 1, "radius": 0.4, "y": 1.4, "throw_s": INF, "hover_m": 0.0, "melee": false, "walks": true},
}
const ENEMIES := ["bat", "golem", "wraith"]
const MAX_SPEED := 3.0
const MELEE_M := 1.0
const THROW_RANGE_M := 22.0
const SHOT_LIFE_S := 8.0
const HEAD_R := 0.25
const FROST_M := 3.0
const FROST_HALF_ANGLE := deg_to_rad(35.0)
const FROZEN_S := 3.0
const FIRE_M := 6.0
const FIRE_S := 4.0
const FLAME_HALF_WIDTH := 0.6
const QUAKE_RING_M := 4.0
const QUAKE_TRIGGER_M := 3.0
const SHOVE_M := 5.0
const SHOVE_SPEED := 12.0
const DISC_R := 0.75
const DISC_AHEAD_M := 0.5
const DISC_S := 2.0
const BODY_R := 1.3
const BODY_S := 4.0
const PAIR_S := 0.5
const SPAWN_M := 25.0
const SPAWN_SPREAD_M := 3.0
const SPAWN_GAP_S := 2.5
const WAVE_GAP_S := 3.0
const BOLT_M := 30.0
const FIREBOLT_SPEED := 20.0
const FIREBOLT_M := 30.0
const FIREBOLT_BLAST_M := 1.5
const FIREBOLT_DAMAGE := 2
const READY_S := 5.0
const RESPAWN_S := 2.0
# Practice posts from arm's length to past every range, so the preview's range limit shows on the last one.
const TARGETS := [Vector3(-1.5, 1.3, -5), Vector3(2.0, 1.6, -9), Vector3(-3.0, 1.0, -14), Vector3(3.0, 1.8, -20),
		Vector3(-1.0, 1.4, -27), Vector3(1.0, 1.5, -36)]
# How each spell is aimed and what it reaches; the aim preview draws from this. "from": hand (the wand), floor (under
# the wand) or feet; "aim": point (the wand's -Z ray), flat (that ray along the floor) or none. "ready": waits on the
# hand for a trigger click after the sign.
const SPELLS := {
	"bolt": {"from": "hand", "aim": "point", "delivery": "ray", "range": BOLT_M, "radius": 0.0, "ready": true,
			"hits": ENEMIES + ["target"]},
	"firebolt": {"from": "hand", "aim": "point", "delivery": "projectile", "range": FIREBOLT_M, "radius": FIREBOLT_BLAST_M,
			"speed": FIREBOLT_SPEED, "damage": FIREBOLT_DAMAGE, "ready": true, "hits": ENEMIES + ["target"]},
	"fire": {"from": "floor", "aim": "flat", "delivery": "line", "range": FIRE_M, "radius": FLAME_HALF_WIDTH, "lasts": FIRE_S,
			"ready": true, "hits": ["golem", "target"]},
	"frost": {"from": "hand", "aim": "point", "delivery": "cone", "range": FROST_M, "half_angle": FROST_HALF_ANGLE,
			"lasts": FROZEN_S, "ready": true, "hits": ENEMIES + ["target"]},
	"quake": {"from": "feet", "aim": "none", "delivery": "ring", "range": QUAKE_RING_M, "radius": QUAKE_RING_M,
			"trigger": QUAKE_TRIGGER_M, "ready": false, "hits": ["golem", "wraith"]},
	"shield": {"from": "hand", "aim": "point", "delivery": "disc", "range": DISC_AHEAD_M, "radius": DISC_R, "lasts": DISC_S,
			"ready": false, "hits": ["projectiles"]},
}
const KILL_POINTS := 10
const COMBO_STEP := 5

var rng := RandomNumberGenerator.new()
var auto_waves := true
var time := 0.0
var health_max := 10
var health := 10
var projectile_speed := 6.0
var over := false
var score := 0
var combo := 0
var kills := 0
var spawned := 0
var wave := 0
var enemies: Array[Dictionary] = []
var shots: Array[Dictionary] = []
var flames: Array[Dictionary] = []
var shields: Array[Dictionary] = []
var missiles: Array[Dictionary] = []
var primed := {}
var respawns: Array[Dictionary] = []
var events: Array[Dictionary] = []
var next_id := 1
var queue: Array[String] = []
var next_spawn := 0.0
var next_wave := 1.0
var last_shield := {}


func new_game(practising := false) -> void:
	auto_waves = not practising
	missiles.clear()
	primed.clear()
	respawns.clear()
	time = 0.0
	health = health_max
	over = false
	score = 0
	combo = 0
	kills = 0
	spawned = 0
	wave = 0
	enemies.clear()
	shots.clear()
	flames.clear()
	shields.clear()
	queue.clear()
	last_shield = {}
	next_wave = 1.0
	if practising:
		for at: Vector3 in TARGETS:
			spawn("target", at)


func practice() -> void:
	new_game(true)


# --- geometry ---

static func ray_sphere(o: Vector3, d: Vector3, c: Vector3, r: float) -> float:
	var oc := o - c
	var b := oc.dot(d)
	var disc := b * b - (oc.dot(oc) - r * r)
	if disc < 0.0:
		return -1.0
	var t := -b - sqrt(disc)
	return t if t >= 0.0 else (-b + sqrt(disc) if -b + sqrt(disc) >= 0.0 else -1.0)


static func segment_distance(a: Vector3, b: Vector3, p: Vector3) -> float:
	var ab := b - a
	var len2 := ab.length_squared()
	var t := clampf((p - a).dot(ab) / len2, 0.0, 1.0) if len2 > 0.0 else 0.0
	return p.distance_to(a + ab * t)


static func flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)


# --- spawning ---

func spawn(kind: String, pos: Vector3, speed_scale := 1.0) -> Dictionary:
	var k: Dictionary = KINDS[kind]
	var e := {"id": new_id(), "kind": kind, "pos": pos, "hp": k.hp, "speed": minf(k.speed * speed_scale, MAX_SPEED),
			"frozen_until": 0.0, "shove": 0.0, "throw_at": time + k.throw_s * rng.randf_range(0.5, 1.0)}
	spawned += 1
	enemies.append(e)
	return e


func shoot_at(from: Vector3, head: Vector3) -> void:
	shots.append({"id": new_id(), "pos": from, "vel": (head - from).normalized() * projectile_speed, "born": time})
	events.append({"kind": "throw", "pos": from})


func new_id() -> int:
	next_id += 1
	return next_id


func note_stroke(accepted: bool) -> void:
	combo = combo + 1 if accepted else 0


func kill(e: Dictionary) -> void:
	e.hp = 0
	enemies.erase(e)
	kills += 1
	score += KILL_POINTS * (1 + combo / COMBO_STEP)
	events.append({"kind": "kill", "enemy": e.kind, "pos": e.pos, "id": e.id})
	if e.kind == "target":
		respawns.append({"pos": e.pos, "at": time + RESPAWN_S})


func hurt(at: Vector3) -> void:
	health -= 1
	events.append({"kind": "hurt", "pos": at})
	if health <= 0:
		over = true


# True when it killed.
func damage(e: Dictionary, amount := 1) -> bool:
	e.hp -= amount
	if e.hp <= 0:
		kill(e)
	return e.hp <= 0


# --- spells ---

# The first thing along a ray within `reach`: {"t", "id" (0 = none), "ground"}; t = reach when nothing.
func ray_first(origin: Vector3, dir: Vector3, reach: float) -> Dictionary:
	var out := {"t": reach, "id": 0, "ground": false}
	if dir.y < 0.0 and origin.y > 0.0 and -origin.y / dir.y < reach:
		out = {"t": -origin.y / dir.y, "id": 0, "ground": true}
	for e in enemies:
		var t := ray_sphere(origin, dir, e.pos, KINDS[e.kind].radius)
		if t >= 0.0 and t < out.t:
			out = {"t": t, "id": e.id, "ground": false}
	return out


func enemy(id: int) -> Dictionary:
	for e in enemies:
		if e.id == id:
			return e
	return {}


func in_cone(e: Dictionary, origin: Vector3, dir: Vector3) -> bool:
	var r: float = KINDS[e.kind].radius
	var v: Vector3 = e.pos - origin
	var along := v.dot(dir)
	var side := (v - dir * along).length()
	return along >= -r and along <= FROST_M + r and side <= maxf(along, 0.0) * tan(FROST_HALF_ANGLE) + r


func flame_line(origin: Vector3, dir: Vector3) -> Array:
	var a := flat(origin)
	return [a, a + flat(dir).normalized() * FIRE_M]


func on_line(e: Dictionary, a: Vector3, b: Vector3) -> bool:
	return KINDS[e.kind].walks and segment_distance(a, b, flat(e.pos)) <= FLAME_HALF_WIDTH + KINDS[e.kind].radius * 0.5


func ids(list: Array) -> Array:
	return list.map(func(e: Dictionary) -> int: return e.id)


# What casting `sign` from this pose would do now: the line or area to preview and what it would catch.
func aim(sign: String, origin: Vector3, dir: Vector3, head: Vector3) -> Dictionary:
	var spell: Dictionary = SPELLS[sign]
	var out := {"sign": sign, "shape": spell.delivery, "origin": origin, "dir": dir, "range": spell.range,
			"radius": spell.get("radius", 0.0), "end": origin + dir * spell.range, "impact": false, "hit": 0,
			"ground": false, "hits": [], "valid": true}
	match spell.delivery:
		"ray", "projectile":
			var first := ray_first(origin, dir, spell.range)
			out.merge({"end": origin + dir * first.t, "impact": first.id != 0 or first.ground, "hit": first.id, "ground": first.ground}, true)
			if first.id != 0:
				out.hits = [first.id]
			if spell.delivery == "projectile" and out.impact:
				out.hits = ids(enemies.filter(func(e: Dictionary) -> bool: return e.pos.distance_to(out.end) - KINDS[e.kind].radius <= FIREBOLT_BLAST_M))
		"line":
			out.valid = flat(dir).length() >= 0.1
			if out.valid:
				var ab := flame_line(origin, dir)
				out.merge({"a": ab[0], "b": ab[1], "end": ab[1]}, true)
				out.hits = ids(enemies.filter(func(e: Dictionary) -> bool: return on_line(e, ab[0], ab[1])))
		"cone":
			out.half_angle = FROST_HALF_ANGLE
			out.hits = ids(enemies.filter(func(e: Dictionary) -> bool: return in_cone(e, origin, dir)))
		"ring":
			out.origin = flat(head)
			out.end = flat(head)
			out.valid = enemies.any(func(e: Dictionary) -> bool: return flat(e.pos - head).length() <= QUAKE_TRIGGER_M)
			out.hits = ids(enemies.filter(func(e: Dictionary) -> bool: return KINDS[e.kind].melee and flat(e.pos - head).length() <= QUAKE_RING_M))
		"disc":
			out.end = origin + dir * DISC_AHEAD_M
	return out


func cast(sign: String, hand: String, origin: Vector3, dir: Vector3, head: Vector3) -> Dictionary:
	if not SPELLS.has(sign):
		return {"effect": "none"}
	var id := new_id()
	events.append({"kind": "cast", "spell": sign, "id": id, "hand": hand, "origin": origin, "dir": dir})
	match sign:
		"bolt": return cast_bolt(id, origin, dir)
		"firebolt": return cast_firebolt(id, origin, dir)
		"fire": return cast_fire(id, origin, dir)
		"frost": return cast_frost(id, origin, dir)
		"quake": return cast_quake(id, head)
	return cast_shield(id, hand, origin, dir, head)


# Aimed spells wait on the hand after the sign until the next trigger click.
func prime(hand: String, sign: String, at := Vector3.ZERO) -> void:
	primed[hand] = {"sign": sign, "since": time, "until": time + READY_S, "pos": at}
	events.append({"kind": "ready", "spell": sign, "hand": hand, "pos": at, "lasts": READY_S})


func release_primed(hand: String, origin: Vector3, dir: Vector3, head: Vector3) -> Dictionary:
	if not primed.has(hand):
		return {"effect": "none"}
	var sign: String = primed[hand].sign
	primed.erase(hand)
	return cast(sign, hand, origin, dir, head)


func fizzle(sign: String, id: int, pos: Vector3, reason: String) -> void:
	events.append({"kind": "fizzle", "spell": sign, "id": id, "pos": pos, "reason": reason})


func impact(sign: String, id: int, pos: Vector3, normal: Vector3, hits: Array, kills: Array, extra := {}) -> void:
	var e := {"kind": "impact", "spell": sign, "id": id, "pos": pos, "normal": normal, "radius": SPELLS[sign].get("radius", 0.0),
			"hits": hits, "kills": kills}
	e.merge(extra)
	events.append(e)


func cast_bolt(id: int, origin: Vector3, dir: Vector3) -> Dictionary:
	var first := ray_first(origin, dir, BOLT_M)
	var to: Vector3 = origin + dir * first.t
	var e: Dictionary = enemy(first.id)
	if e.is_empty():
		if first.ground:
			impact("bolt", id, to, Vector3.UP, [], [], {"from": origin, "to": to})
		else:
			fizzle("bolt", id, to, "miss")
			events[-1].merge({"from": origin, "to": to})
		return {"effect": "bolt", "hit": ""}
	var killed := damage(e, e.hp if e.frozen_until > time else 1)
	impact("bolt", id, to, -dir, [e.id], [e.id] if killed else [], {"from": origin, "to": to})
	return {"effect": "bolt", "hit": e.kind}


func cast_firebolt(id: int, origin: Vector3, dir: Vector3) -> Dictionary:
	missiles.append({"id": id, "spell": "firebolt", "pos": origin, "vel": dir * FIREBOLT_SPEED, "born": time, "travelled": 0.0})
	events.append({"kind": "travel", "spell": "firebolt", "id": id, "from": origin, "dir": dir, "speed": FIREBOLT_SPEED,
			"range": FIREBOLT_M, "eta": ray_first(origin, dir, FIREBOLT_M).t / FIREBOLT_SPEED})
	return {"effect": "firebolt"}


func fly_missile(m: Dictionary, dt: float) -> void:
	var speed: float = m.vel.length()
	var dir: Vector3 = m.vel / speed
	var first := ray_first(m.pos, dir, minf(speed * dt, FIREBOLT_M - m.travelled))
	m.pos += dir * first.t
	m.travelled += first.t
	if first.id != 0 or first.ground:
		explode(m, Vector3.UP if first.ground else -dir)
	elif m.travelled >= FIREBOLT_M - 1e-4:
		missiles.erase(m)
		fizzle(m.spell, m.id, m.pos, "range")


func explode(m: Dictionary, normal: Vector3) -> void:
	missiles.erase(m)
	var caught := enemies.filter(func(e: Dictionary) -> bool: return e.pos.distance_to(m.pos) - KINDS[e.kind].radius <= FIREBOLT_BLAST_M)
	var kills := []
	for e: Dictionary in caught:
		if damage(e, e.hp if e.frozen_until > time else FIREBOLT_DAMAGE):
			kills.append(e.id)
	impact(m.spell, m.id, m.pos, normal, ids(caught), kills)


func cast_fire(id: int, origin: Vector3, dir: Vector3) -> Dictionary:
	if flat(dir).length() < 0.1:
		fizzle("fire", id, origin, "no direction")
		return {"effect": "fizzle"}
	var ab := flame_line(origin, dir)
	flames.append({"id": id, "a": ab[0], "b": ab[1], "until": time + FIRE_S})
	impact("fire", id, (ab[0] + ab[1]) / 2.0, Vector3.UP, ids(enemies.filter(func(e: Dictionary) -> bool: return on_line(e, ab[0], ab[1]))), [],
			{"a": ab[0], "b": ab[1], "lasts": FIRE_S})
	return {"effect": "fire"}


func cast_frost(id: int, origin: Vector3, dir: Vector3) -> Dictionary:
	var caught := enemies.filter(func(e: Dictionary) -> bool: return in_cone(e, origin, dir))
	for e: Dictionary in caught:
		e.frozen_until = time + FROZEN_S
	impact("frost", id, origin + dir * FROST_M, dir, ids(caught), [], {"origin": origin, "dir": dir, "half_angle": FROST_HALF_ANGLE})
	return {"effect": "frost", "frozen": caught.size()}


func cast_quake(id: int, head: Vector3) -> Dictionary:
	if not enemies.any(func(e: Dictionary) -> bool: return flat(e.pos - head).length() <= QUAKE_TRIGGER_M):
		fizzle("quake", id, flat(head), "nothing near")
		return {"effect": "fizzle"}
	var shoved := enemies.filter(func(e: Dictionary) -> bool: return KINDS[e.kind].melee and flat(e.pos - head).length() <= QUAKE_RING_M)
	for e: Dictionary in shoved:
		e.shove = SHOVE_M
	impact("quake", id, flat(head), Vector3.UP, ids(shoved), [])
	return {"effect": "quake"}


func cast_shield(id: int, hand: String, origin: Vector3, dir: Vector3, head: Vector3) -> Dictionary:
	var paired: bool = not last_shield.is_empty() and last_shield.hand != hand and time - last_shield.time <= PAIR_S
	if paired:
		shields.clear()
		shields.append({"id": id, "full": true, "until": time + BODY_S, "pos": head, "normal": Vector3.UP})
		last_shield = {}
		impact("shield", id, head, Vector3.UP, [], [], {"full": true, "radius": BODY_R, "lasts": BODY_S})
		return {"effect": "shield", "full": true}
	var normal := dir.normalized()
	var centre := origin + normal * DISC_AHEAD_M
	shields.append({"id": id, "full": false, "until": time + DISC_S, "pos": centre, "normal": normal})
	last_shield = {"hand": hand, "time": time}
	impact("shield", id, centre, normal, [], [], {"full": false, "lasts": DISC_S})
	return {"effect": "shield", "full": false}


# --- simulation ---

func step(dt: float, head: Vector3) -> void:
	if over:
		return
	time += dt
	if auto_waves:
		run_waves()
	flames = flames.filter(func(f: Dictionary) -> bool: return f.until > time)
	shields = shields.filter(func(s: Dictionary) -> bool: return s.until > time)
	for s in shields:
		if s.full:
			s.pos = head
	for e in enemies.duplicate():
		move(e, dt, head)
		burn(e)
	for s in shots.duplicate():
		fly(s, dt, head)
	for m in missiles.duplicate():
		fly_missile(m, dt)
	for hand: String in primed.keys():
		if primed[hand].until <= time:
			fizzle(primed[hand].sign, 0, primed[hand].pos, "timeout")
			primed.erase(hand)
	for r in respawns.duplicate():
		if r.at <= time:
			respawns.erase(r)
			spawn("target", r.pos)
	if over:
		for list: Array in [enemies, shots, missiles, flames]:
			list.clear()
		primed.clear()


func move(e: Dictionary, dt: float, head: Vector3) -> void:
	var k: Dictionary = KINDS[e.kind]
	var to_head := flat(head - e.pos)
	var dist := to_head.length()
	if e.shove > 0.0:
		var d := minf(e.shove, SHOVE_SPEED * dt)
		e.shove -= d
		e.pos -= to_head.normalized() * d
		return
	if e.frozen_until > time:
		return
	if k.melee and dist <= MELEE_M:
		hurt(e.pos)
		enemies.erase(e)
		return
	if dist > maxf(k.hover_m, MELEE_M * 0.5):
		e.pos += to_head.normalized() * e.speed * dt
	if dist <= THROW_RANGE_M and time >= e.throw_at:
		e.throw_at = time + k.throw_s
		shoot_at(e.pos, head)


func burn(e: Dictionary) -> void:
	if not KINDS[e.kind].walks:
		return
	for f in flames:
		if on_line(e, f.a, f.b):
			kill(e)
			return


func fly(s: Dictionary, dt: float, head: Vector3) -> void:
	var p0: Vector3 = s.pos
	var p1: Vector3 = p0 + s.vel * dt
	s.pos = p1
	if time - s.born > SHOT_LIFE_S:
		shots.erase(s)
		return
	for sh in shields:
		if blocks(sh, p0, p1):
			shots.erase(s)
			events.append({"kind": "block", "pos": p1})
			return
	if segment_distance(p0, p1, head) <= HEAD_R:
		shots.erase(s)
		hurt(p1)


func blocks(sh: Dictionary, p0: Vector3, p1: Vector3) -> bool:
	if sh.full:
		return segment_distance(p0, p1, sh.pos) <= BODY_R
	var d0: float = (p0 - sh.pos).dot(sh.normal)
	var d1: float = (p1 - sh.pos).dot(sh.normal)
	if d0 * d1 > 0.0 or d0 == d1:
		return false
	var hit: Vector3 = p0.lerp(p1, d0 / (d0 - d1))
	return hit.distance_to(sh.pos) <= DISC_R


func run_waves() -> void:
	if not queue.is_empty():
		if time >= next_spawn:
			next_spawn = time + SPAWN_GAP_S
			spawn_far(queue.pop_front())
		return
	if not enemies.is_empty():
		return
	if next_wave == INF:
		next_wave = time + WAVE_GAP_S
	if time < next_wave:
		return
	wave += 1
	var pool: Array[String] = ["bat", "golem"]
	if wave >= 2:
		pool.append("wraith")
	for i in 2 + wave:
		queue.append(pool[rng.randi() % pool.size()])
	next_spawn = time
	next_wave = INF


func spawn_far(kind: String) -> void:
	var y: float = KINDS[kind].y
	spawn(kind, Vector3(rng.randf_range(-SPAWN_SPREAD_M, SPAWN_SPREAD_M), y, -(SPAWN_M + rng.randf() * 2.0)), 1.0 + 0.05 * (wave - 1))


static func rounded(v: Vector3) -> Array:
	return [snappedf(v.x, 0.01), snappedf(v.y, 0.01), snappedf(v.z, 0.01)]


func state() -> Dictionary:
	return {"time": time, "health": health, "over": over, "score": score, "combo": combo, "kills": kills, "wave": wave,
			"enemies": enemies.map(func(e: Dictionary) -> Dictionary: return {"id": e.id, "kind": e.kind, "pos": rounded(e.pos), "hp": e.hp, "frozen": e.frozen_until > time}),
			"shots": shots.size(), "missiles": missiles.size(), "primed": primed.keys(), "flames": flames.size(), "shields": shields.size()}
