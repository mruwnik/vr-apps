class_name GhostWorld
extends RefCounted

const START_HEALTH := 10
# A new game eases in over this long (telegraph, wisp speed and spacing), so a beginner learns before the rush.
const RAMP_S := 45.0
# A point of health comes back after this long without a hit: rounds last long enough to be a workout.
const REGEN_S := 10.0
const DRIFT_MS := 1.5
const SPAWN_M := 15.0
const SPAWN_ARC_DEG := 50.0
const STOP_M := 1.2
const IDLE_S := 0.8
const IDLE_JITTER_S := 0.8
const SWING_S := 0.25
const REEL_S := 1.5
const FIRE_S := [2.0, 3.0]
const WAVE_GAP_S := 3.0
const PASS_COOLDOWN_S := 0.3
const MISSILE_LIFE_S := 10.0
const BEHIND_M := 0.4
const FIRE_FROM_Y := 1.3
const TORSO_DROP := Vector3(0.0, 0.5, 0.0)
const CORE_POINTS := 100
const WHACK_POINTS := 50
const DODGE_POINTS := 5
const COMBO_POINTS := 10
# A timed round goes on when health runs out: it fills again for these points.
const KNOCKDOWN_POINTS := 300

var player := Vector3(0.0, 1.5, 0.0)
var rng := RandomNumberGenerator.new()
var auto := true
var max_health := START_HEALTH
var missile_base := 8.0
var telegraph_base := 0.6
# Seconds a game lasts; 0 is endless, until health runs out.
var round_s := 0.0

var ghosts: Array = []
var missiles: Array = []
var health := START_HEALTH
var score := 0
var combo := 0
var wave := 1
var wave_in := 0.0
var events: Array = []
var tally := {}
var next_id := 0
var elapsed := 0.0
var unhurt := 0.0


func _init() -> void:
	new_game()


func new_game() -> void:
	ghosts = []
	missiles = []
	health = max_health
	score = 0
	combo = 0
	wave = 1
	tally = {}
	elapsed = 0.0
	unhurt = 0.0
	if auto:
		spawn_wave()


func set_max_health(n: int) -> void:
	max_health = n
	health = n


func note(e: Dictionary) -> void:
	events.append(e)
	tally[e.kind] = tally.get(e.kind, 0) + 1


func over() -> bool:
	if round_s > 0.0:
		return elapsed >= round_s
	return max_health > 0 and health <= 0


func torso() -> Array[Vector3]:
	return [player - Vector3(0.0, 0.2, 0.0), player - Vector3(0.0, 0.8, 0.0)]


func add_ghost(pos: Vector3, phase := "drift") -> Dictionary:
	var g := {"id": next_id, "pos": pos, "phase": phase, "t": 0.0, "wait": IDLE_S, "fire_in": fire_gap(rng.randf()),
			"kind": "head", "strikes": 0, "strike": [Vector3.ZERO, Vector3.ZERO], "pass_cd": 0.0, "gone": false}
	next_id += 1
	ghosts.append(g)
	return g


func spawn_wave() -> void:
	wave_in = WAVE_GAP_S
	var n := GhostSim.ghost_count(wave)
	for i in n:
		var a := deg_to_rad(lerpf(-SPAWN_ARC_DEG, SPAWN_ARC_DEG, (i + 0.5) / n))
		add_ghost(Vector3(player.x + sin(a) * SPAWN_M, 0.0, player.z - cos(a) * SPAWN_M))
	note({"kind": "wave", "wave": wave})


func step(dt: float, club := {}) -> void:
	if over():
		return
	elapsed += dt
	if over():
		clear()
		return
	unhurt += dt
	if unhurt >= REGEN_S and health < max_health:
		health += 1
		unhurt = 0.0
	if auto and ghosts.is_empty():
		wave_in -= dt
		if wave_in <= 0.0:
			wave += 1
			spawn_wave()
	for g: Dictionary in ghosts:
		step_ghost(g, dt, club)
	step_missiles(dt, club)
	if not club.is_empty():
		club_vs_ghosts(club)
	ghosts = ghosts.filter(func(g: Dictionary) -> bool: return not g.gone)


func enter(g: Dictionary, phase: String) -> void:
	g.phase = phase
	g.t = 0.0
	g.wait = IDLE_S + rng.randf() * IDLE_JITTER_S
	note({"kind": phase, "id": g.id})


func step_ghost(g: Dictionary, dt: float, club: Dictionary) -> void:
	g.t += dt
	g.pass_cd -= dt
	match g.phase:
		"drift": drift(g, dt)
		"idle":
			if g.t >= g.wait:
				g.kind = "head" if rng.randf() < 0.5 else "torso"
				g.strikes += 1
				enter(g, "telegraph")
		"telegraph":
			g.strike = GhostSim.strike_path(strike_target(g), g.kind, g.pos)
			if g.t >= telegraph():
				enter(g, "swing")
		"swing": swing(g, club)
		"reel":
			if g.t >= REEL_S:
				enter(g, "idle")


func strike_target(g: Dictionary) -> Vector3:
	return player if g.kind == "head" else player - TORSO_DROP


func drift(g: Dictionary, dt: float) -> void:
	var to := Vector3(player.x - g.pos.x, 0.0, player.z - g.pos.z)
	if to.length() <= STOP_M:
		enter(g, "idle")
		return
	g.pos += to.normalized() * minf(DRIFT_MS * dt, to.length() - STOP_M)
	g.fire_in -= dt
	if g.fire_in > 0.0:
		return
	g.fire_in = fire_gap(rng.randf())
	fire(g)


func fire(g: Dictionary) -> void:
	var from: Vector3 = g.pos + Vector3(0.0, FIRE_FROM_Y, 0.0)
	var target := player if rng.randf() < 0.5 else player - TORSO_DROP
	add_missile(from, (target - from).normalized() * wisp_speed())
	note({"kind": "fire", "id": g.id})


func add_missile(pos: Vector3, vel: Vector3) -> Dictionary:
	var m := {"id": next_id, "pos": pos, "vel": vel, "age": 0.0, "reflected": false, "gone": false}
	next_id += 1
	missiles.append(m)
	return m


func swing(g: Dictionary, club: Dictionary) -> void:
	if not club.is_empty() and GhostSim.parries(club, g.strike[0], g.strike[1]):
		enter(g, "reel")
		note({"kind": "parry", "id": g.id})
		return
	if g.t < SWING_S:
		return
	hurt()
	enter(g, "idle")


# 1 at the start of a game, 0 from RAMP_S on; a player losing health gets some of it back, so a beginner keeps going
# while one who isn't hit faces the full game.
func easing() -> float:
	var hurt_share := 1.0 - float(health) / max_health if max_health > 0 else 0.0
	return maxf(clampf(1.0 - elapsed / RAMP_S, 0.0, 1.0), hurt_share)


func telegraph() -> float:
	return GhostSim.telegraph_s(telegraph_base, wave) * (1.0 + easing())


func wisp_speed() -> float:
	return GhostSim.missile_speed(missile_base, wave) * (1.0 - 0.4 * easing())


# Seconds to a drifting ghost's next wisp, u in [0, 1] picking within FIRE_S.
func fire_gap(u: float) -> float:
	return lerpf(FIRE_S[0], FIRE_S[1], u) * (1.0 + easing())


func hurt() -> void:
	unhurt = 0.0
	combo = 0
	if max_health > 0:
		health -= 1
	note({"kind": "hurt"})
	if round_s > 0.0 and max_health > 0 and health <= 0:
		health = max_health
		score = maxi(0, score - KNOCKDOWN_POINTS)
		note({"kind": "knockdown"})
	if over():
		clear()


# Out of the way of the game-over prompt (new arrays: a step's loops finish on the old ones).
func clear() -> void:
	ghosts = []
	missiles = []


func banish(g: Dictionary, points: int) -> void:
	g.gone = true
	score += points + COMBO_POINTS * combo
	combo += 1
	note({"kind": "banish", "pos": g.pos})


func step_missiles(dt: float, club: Dictionary) -> void:
	for m: Dictionary in missiles:
		var prev: Vector3 = m.pos
		m.pos += m.vel * dt
		m.age += dt
		if m.age > MISSILE_LIFE_S:
			m.gone = true
		elif m.reflected:
			reflected_hits(m, prev)
		elif not club.is_empty() and whack(m, prev, club):
			continue
		elif hits_player(prev, m.pos):
			m.gone = true
			hurt()
		elif (m.pos - player).dot(m.vel.normalized()) > BEHIND_M:
			m.gone = true
			score += DODGE_POINTS
			note({"kind": "dodge"})
	missiles = missiles.filter(func(m: Dictionary) -> bool: return not m.gone)


func hits_player(from: Vector3, to: Vector3) -> bool:
	if not Sweep.sphere_sphere(from, to, GhostSim.MISSILE_R, player, player, GhostSim.HEAD_R).is_empty():
		return true
	var t := torso()
	return not Sweep.segment_sphere(t[0], t[1], t[0], t[1], from, to, GhostSim.TORSO_R + GhostSim.MISSILE_R).is_empty()


func whack(m: Dictionary, prev: Vector3, club: Dictionary) -> bool:
	if club.vel.length() <= GhostSim.WHACK_SPEED:
		return false
	var a := GhostSim.head_ends(club.from)
	var b := GhostSim.head_ends(club.to)
	var hit := Sweep.segment_sphere(a[0], a[1], b[0], b[1], prev, m.pos, GhostSim.CLUB_R + GhostSim.MISSILE_R)
	if hit.is_empty() or (m.vel - club.vel).dot(hit.normal) >= 0.0:
		return false
	m.pos = hit.centre
	m.vel = GhostSim.reflect(m.vel, club.vel, hit.normal)
	m.reflected = true
	note({"kind": "whack", "pos": m.pos})
	return true


func body(g: Dictionary) -> Array[Vector3]:
	return [g.pos + Vector3(0.0, GhostSim.BODY_LO, 0.0), g.pos + Vector3(0.0, GhostSim.BODY_HI, 0.0)]


func reflected_hits(m: Dictionary, prev: Vector3) -> void:
	for g: Dictionary in ghosts:
		var b := body(g)
		if g.gone or Sweep.segment_sphere(b[0], b[1], b[0], b[1], prev, m.pos, GhostSim.BODY_R + GhostSim.MISSILE_R).is_empty():
			continue
		m.gone = true
		banish(g, WHACK_POINTS)
		return


func club_vs_ghosts(club: Dictionary) -> void:
	var a := GhostSim.head_ends(club.from)
	var b := GhostSim.head_ends(club.to)
	for g: Dictionary in ghosts:
		var core: Vector3 = g.pos + Vector3(0.0, GhostSim.CORE_Y, 0.0)
		var exposed: bool = g.phase == "reel"
		if exposed and club.vel.length() > GhostSim.CORE_SPEED and not Sweep.segment_sphere(a[0], a[1], b[0], b[1], core, core, GhostSim.CORE_R + GhostSim.CLUB_R).is_empty():
			banish(g, CORE_POINTS)
			continue
		var hull := body(g)
		if g.pass_cd <= 0.0 and not Sweep.segment_sphere(a[0], a[1], b[0], b[1], hull[0], hull[1], GhostSim.BODY_R + GhostSim.CLUB_R).is_empty():
			g.pass_cd = PASS_COOLDOWN_S
			note({"kind": "pass"})


static func arr(v: Vector3) -> Array:
	return [snappedf(v.x, 0.001), snappedf(v.y, 0.001), snappedf(v.z, 0.001)]


func state() -> Dictionary:
	return {
		"score": score, "combo": combo, "wave": wave, "health": health, "max_health": max_health, "practice": max_health == 0, "tally": tally, "over": over(),
		"ghosts": ghosts.map(func(g: Dictionary) -> Dictionary: return {"id": g.id, "pos": arr(g.pos), "phase": g.phase, "t": snappedf(g.t, 0.001), "strike": [arr(g.strike[0]), arr(g.strike[1])], "exposed": g.phase == "reel", "kind": g.kind}),
		"missiles": missiles.map(func(m: Dictionary) -> Dictionary: return {"id": m.id, "pos": arr(m.pos), "vel": arr(m.vel), "reflected": m.reflected}),
	}
