class_name LullWorld
extends RefCounted

# Game state and rules, no nodes: stepped with step(sim_dt, real_dt). Everything the level made (enemies, shots,
# thrown things, shards) moves on sim_dt, the clock that follows the player; the player's hands and held weapons
# move in real time, so their hits use real_dt and still land while the world is frozen.

# A held weapon's frame is the hand's aim pose (the ring, -Z where the wand points), as in the other apps: a gun's
# bore is the aim ray. Grabbing measures from the palm, behind and below the ring.
const PALM := Vector3(0, -0.03, 0.1)
const GRAB_R := 0.12
# A point only stabs when it moves within ~45 deg of where it points.
const POINT_ALIGN := 0.7
const RECHECK_S := 0.3
const HEAD_R := 0.11
const TORSO_R := 0.16
const TORSO_TOP := 0.25
const TORSO_BOTTOM := 0.8
# Release velocity: the fastest the thrown thing's centre of mass moved (central differences of the hand's poses)
# in this much real time before letting go. A throw is let go late, after the hand has begun to slow.
const THROW_WINDOW_S := 0.1
# Where a stuck point ends up past the contact.
const STICK_DEPTH := 0.06
const STAGGER_S := 0.4
# A shot's mass when nothing says otherwise.
const ROUND_KG := 0.05
const OBSTACLE_SHIELD_J := 1.0
const TURN_RATE := 4.0
const KICK_SHARE := 0.6
const KICK_PER_J := 0.15
# A hard hit (a thrown brick ~37 J, a club at 4 m/s 8 J, a bullet ~9 J): scale feedback by energy / ENERGY_FULL.
const ENERGY_FULL := 20.0
const SHARD_LIMIT := 500
const SHOT_LIFE_S := 8.0
const BOUNCE := 0.25
const CORNER_MARGIN := 0.15
const SWING_DEG := 150.0
const WINDUP := Vector3(0, 1.0, 0.35)
# Faster than any arm: a tracking jump, which must not sweep through everything between the two poses.
const MAX_HAND_SPEED := 25.0
# Obstacles block walking only where they overlap a body standing on its feet: a roof or a ledge underfoot does not.
const BODY_H := 1.8
const STEP_H := 0.05
# A spawn's starting state lasts its own state_s, else the AI's time for that state.
const STATE_S := {"aim": "aim_s", "swing": "swing_s", "cool": "cooldown_s"}
# Score: a kill is worth KILL_POINTS times its style, times 1 + its damage / ENERGY_FULL (capped at 3x); each shot or
# throw that touches no enemy costs MISS_POINTS, down to 0, so trying never shows as a debt. Nothing about a miss
# ends the level.
const KILL_POINTS := 100
const MISS_POINTS := 25
const STYLE := {"shot": 1.0, "melee": 1.5, "thrown": 2.0, "sever": 1.5}

var cat: Dictionary
var time := 0.0
var real_time := 0.0
# Enemies' aim (a gunner's aim, a brawler's windup) times are multiplied by this (the app raises it after repeated deaths in a scene).
var aim_ease := 1.0
# "" while playing, "dead" or "clear".
var over := ""
# The "dead" event once struck down.
var death := {}
var fire_cooldown_s := 0.12
# Release speed multiplier: VR throws lack the body's follow-through and the felt weight.
var throw_gain := 1.5
# A torso is ~1.2 deg either side at 9 m, a hand shakes a degree or two, and a round takes half a game second to
# cross the room: a shot this close to a body goes to where that body will be.
var aim_assist_deg := 2.5
# An empty magazine refills after this long, in real time.
var reload_s := 1.0
var score := 0
var kills := 0
var misses := 0
# A weapon with "hold": "pistol" sits where PistolPose puts it: the wand's handle is its grip.
var pistol_grip_deg := PistolPose.DEFAULT_DEG
# sim_dt / real_dt of the last step: converts game-time velocities to real ones against the hands.
var scale := 1.0
var obstacles: Array[Dictionary] = []
var items: Array[Dictionary] = []
var enemies: Array[Dictionary] = []
var projectiles: Array[Dictionary] = []
var shards: Array[Dictionary] = []
var waves: Array[Dictionary] = []
var wave_index := {}
var events: Array[Dictionary] = []
var head := Transform3D.IDENTITY
var hands := {}
var next_id := 0
var rng := RandomNumberGenerator.new()
var level := {}


func _init(catalog: Dictionary) -> void:
	cat = catalog


func load_level(l: Dictionary) -> void:
	level = l
	time = 0.0
	over = ""
	death = {}
	score = 0
	kills = 0
	misses = 0
	obstacles.clear()
	items.clear()
	enemies.clear()
	projectiles.clear()
	shards.clear()
	waves.clear()
	wave_index.clear()
	events.clear()
	rng.seed = 1
	for side in ["left", "right"]:
		hands[side] = {"pose": Transform3D.IDENTITY, "prev": Transform3D.IDENTITY, "seen": false, "item": {}, "samples": []}
	for o in l.obstacles:
		var def: Dictionary = cat.kinds[o.kind]
		obstacles.append({"kind": o.kind, "def": def, "xf": LullGeom.box_of(o), "half": LullGeom.half_of(o),
				"hp": def.get("hp", INF), "broken": false, "id": o.get("id", "")})
	for i in l.get("items", []):
		add_item(i.weapon, Transform3D(Basis(Vector3.UP, deg_to_rad(i.get("yaw", 0.0))), LullGeom.vec3(i.at)))
	for w in l.waves:
		wave_index[w.id] = waves.size()
		waves.append({"def": w, "armed": false, "at": INF, "spawned": false, "enemies": []})


func spawn_point() -> Transform3D:
	var p: Dictionary = level.player
	return Transform3D(Basis(Vector3.UP, deg_to_rad(p.get("yaw", 0.0))), Vector3(p.at[0], 0, p.at[1]))


# --- the player ---

func set_player(head_pose: Transform3D, left: Transform3D, right: Transform3D) -> void:
	head = head_pose
	for side: String in hands:
		var h: Dictionary = hands[side]
		h.prev = h.pose if h.seen else (left if side == "left" else right)
		h.pose = left if side == "left" else right
		h.seen = true


func jumped(side: String, real_dt: float) -> bool:
	var h: Dictionary = hands[side]
	return h.pose.origin.distance_to(h.prev.origin) > MAX_HAND_SPEED * real_dt


func palm(side: String) -> Vector3:
	return hands[side].pose * PALM


func grab(side: String) -> bool:
	var h: Dictionary = hands[side]
	if not h.item.is_empty() or over == "dead":
		return false
	var best := {}
	var best_d := GRAB_R
	for it in items:
		if it.state not in ["rest", "flying", "stuck", "enemy"]:
			continue
		for v in it.def.volumes:
			var d := capsule_point_gap(it.xf, v, palm(side))
			if d < best_d:
				best_d = d
				best = it
	if best.is_empty():
		return false
	if best.state == "enemy":
		disarm(best)
	best.state = "held"
	best.side = side
	best.erase("stuck")
	h.item = best
	best.xf = h.pose * hold_of(best)
	best.prev_xf = best.xf
	events.append({"kind": "grab", "side": side, "weapon": best.weapon})
	return true


# The weapon in the hand's frame: PistolPose for pistols, the weapon's `grip` point in the palm (a javelin), else the
# aim pose itself.
# Wrenched out of an enemy's hand: it staggers, and has nothing to attack with.
func disarm(it: Dictionary) -> void:
	for e in enemies:
		if e.item == it:
			e.item = {}
			e.state = "stagger"
			e.timer = STAGGER_S
			events.append({"kind": "disarm", "id": e.id, "weapon": it.weapon})
	it.owner = -1


func hold_of(it: Dictionary) -> Transform3D:
	if it.def.get("hold") == "pistol":
		return PistolPose.frame(pistol_grip_deg)
	return Transform3D(Basis.IDENTITY, PALM - LullGeom.vec3(it.def.grip)) if it.def.has("grip") else Transform3D.IDENTITY


# The weapon's centre of mass in its own frame: its volumes weighted by their size.
static func centre_of_mass(def: Dictionary) -> Vector3:
	var sum := Vector3.ZERO
	var total := 0.0
	for v in def.volumes:
		var a := LullGeom.vec3(v.a)
		var b := LullGeom.vec3(v.b)
		var w: float = v.r * v.r * (a.distance_to(b) + 4.0 / 3.0 * v.r)
		sum += (a + b) / 2.0 * w
		total += w
	return sum / total


# Lets go. The weapon leaves at its centre of mass's peak velocity over the last THROW_WINDOW_S (so the turn of the
# hand, ω × r, counts) times throw_gain; a weapon with `flight` turns its point into the flight path.
func release(side: String) -> void:
	var h: Dictionary = hands[side]
	if h.item.is_empty():
		return
	var it: Dictionary = h.item
	h.item = {}
	it.state = "flying"
	var peak := peak_motion(h.samples, hold_of(it) * centre_of_mass(it.def), THROW_WINDOW_S)
	it.vel = peak.vel * throw_gain
	it.spin = peak.spin
	it.thrown = true
	it.struck = false
	if it.def.has("flight") and it.vel.length() > 0.1:
		it.xf = Transform3D(Basis.looking_at(it.vel, it.xf.basis.y if absf(it.vel.normalized().dot(it.xf.basis.y)) < 0.95 else Vector3.UP), it.xf.origin)
		it.spin = Vector3.ZERO
	events.append({"kind": "throw", "side": side, "weapon": it.weapon, "speed": it.vel.length()})


# The fastest velocity of `point` (in the hand's frame) over [time, hand pose] samples in the last `window` s, by
# central differences, and the hand's spin there.
static func peak_motion(samples: Array, point: Vector3, window: float) -> Dictionary:
	var best := {"vel": Vector3.ZERO, "spin": Vector3.ZERO}
	if samples.size() < 2:
		return best
	var since: float = samples[-1][0] - window - 1e-6
	for i in range(1, samples.size()):
		if samples[i][0] < since:
			continue
		var j := mini(i + 1, samples.size() - 1)
		var dt: float = samples[j][0] - samples[i - 1][0]
		if dt <= 0.0:
			continue
		var p0: Transform3D = samples[i - 1][1]
		var p1: Transform3D = samples[j][1]
		var v: Vector3 = (p1 * point - p0 * point) / dt
		if v.length() <= best.vel.length():
			continue
		var turn := (p1.basis * p0.basis.inverse()).get_rotation_quaternion()
		best = {"vel": v, "spin": turn.get_axis() * turn.get_angle() / dt if turn.get_angle() > 1e-5 else Vector3.ZERO}
	return best


func fire(side: String) -> bool:
	var it: Dictionary = hands[side].item
	if it.is_empty() or not it.def.has("gun") or it.cooldown > 0.0 or over == "dead":
		return false
	var gun: Dictionary = it.def.gun
	it.rounds -= 1
	it.cooldown = fire_cooldown_s
	if it.rounds == 0:
		it.rounds = int(gun.rounds)
		it.cooldown = maxf(reload_s, fire_cooldown_s)
		events.append({"kind": "reload", "side": side})
	var from: Vector3 = it.xf * LullGeom.vec3(gun.muzzle)
	var p := add_projectile(from, assisted(from, -it.xf.basis.z, gun.speed) * gun.speed, gun.r, "player", gun.round_mass, gun.get("damage", 1.0))
	p.fired = true
	events.append({"kind": "shot", "by": "player", "side": side})
	return true


# The way to fire from `from` along `ray` at `speed`: toward where the enemy part that the ray passes closest to
# (within aim_assist_deg of its surface) will be when the shot arrives, else the ray.
func assisted(from: Vector3, ray: Vector3, speed: float) -> Vector3:
	var best := ray
	var best_off := deg_to_rad(aim_assist_deg)
	for e in alive():
		for i in e.body.parts.size():
			var p: Dictionary = e.body.parts[i]
			var a: Vector3 = e.body.pos[p.a]
			var b: Vector3 = e.body.pos[p.b]
			var lead := part_velocity(e, i, 0.5) * from.distance_to((a + b) * 0.5) / speed
			var on := Geometry3D.get_closest_points_between_segments(from, from + ray * 100.0, a + lead, b + lead)
			var to: Vector3 = on[1] - from
			if to.dot(ray) <= 0.0:
				continue
			var off := ray.angle_to(to) - atan(p.r / to.length())
			if off < best_off:
				best_off = off
				best = to.normalized()
	return best


func add_score(points: int, why: String) -> void:
	if over != "":
		return
	score = maxi(score + points, 0)
	events.append({"kind": "score", "points": points, "why": why, "score": score})


func miss(why: String) -> void:
	if over != "":
		return
	misses += 1
	add_score(-MISS_POINTS, why)


func kill_points(ev: Dictionary) -> int:
	var how := "thrown" if ev.get("thrown", false) else ("shot" if ev.class == "bullet" else "melee")
	var style: float = STYLE[how] * (STYLE.sever if ev.severed else 1.0)
	return roundi(KILL_POINTS * style * (1.0 + minf(ev.damage / ENERGY_FULL, 2.0)))


# A throw is over (it came to rest, stuck or bounced off a wall): a miss if it touched no enemy.
func end_throw(it: Dictionary) -> void:
	if it.thrown and not it.struck:
		miss("throw")
	it.thrown = false


func player_capsules() -> Array:
	var h := head.origin
	return [[h, h, HEAD_R], [h - Vector3(0, TORSO_TOP, 0), h - Vector3(0, TORSO_BOTTOM, 0), TORSO_R]]


# `from`: where the blow came from (the shot's line traced back, the swinger), for telling the player.
func player_dies(by: String, from: Vector3) -> void:
	if over != "":
		return
	over = "dead"
	death = {"kind": "dead", "by": by, "from": from}
	events.append(death)


# --- things ---

func add_item(weapon: String, xf: Transform3D) -> Dictionary:
	var def: Dictionary = cat.weapons[weapon]
	var it := {"id": next_id, "weapon": weapon, "def": def, "xf": xf, "prev_xf": xf, "vel": Vector3.ZERO, "spin": Vector3.ZERO,
			"state": "rest", "side": "", "rounds": int(def.get("gun", {}).get("rounds", 0)), "cooldown": 0.0,
			"hit_until": {}, "thrown": false, "struck": false, "owner": -1}
	next_id += 1
	items.append(it)
	return it


func add_projectile(at: Vector3, vel: Vector3, r: float, owner: Variant, mass := ROUND_KG, factor := 1.0) -> Dictionary:
	var p := {"pos": at, "vel": vel, "r": r, "owner": owner, "age": 0.0, "alive": true, "mass": mass, "damage": factor}
	projectiles.append(p)
	return p


static func volume_ends(xf: Transform3D, v: Dictionary) -> Array[Vector3]:
	return [xf * LullGeom.vec3(v.a), xf * LullGeom.vec3(v.b)]


static func capsule_point_gap(xf: Transform3D, v: Dictionary, p: Vector3) -> float:
	var e := volume_ends(xf, v)
	return p.distance_to(Geometry3D.get_closest_point_to_segment(p, e[0], e[1])) - v.r


# --- step ---

func step(sim_dt: float, real_dt: float) -> void:
	if over == "dead":
		return
	time += sim_dt
	real_time += real_dt
	scale = sim_dt / real_dt if real_dt > 0.0 else 1.0
	update_waves()
	for e in enemies:
		if e.dead:
			e.body.step(sim_dt, collide)
		elif sim_dt > 0.0:
			think(e, sim_dt)
	follow_hands(real_dt)
	if over == "dead":
		return
	held_hits(real_dt)
	for it in items:
		it.cooldown = maxf(it.cooldown - real_dt, 0.0)
		if it.state == "flying":
			fly(it, sim_dt)
		elif it.state == "stuck":
			follow_stuck(it)
	fly_projectiles(sim_dt, real_dt)
	settle_shards(sim_dt)
	if over == "" and waves.all(func(w: Dictionary) -> bool: return w.spawned) and enemies.all(func(e: Dictionary) -> bool: return e.dead):
		over = "clear"
		events.append({"kind": "clear"})


func follow_hands(real_dt: float) -> void:
	for side: String in hands:
		var h: Dictionary = hands[side]
		if real_dt > 0.0:
			h.samples.append([real_time, h.pose])
			while h.samples.size() > 2 and h.samples[0][0] < real_time - 2.0 * THROW_WINDOW_S:
				h.samples.pop_front()
			var turn: Quaternion = (h.pose.basis * h.prev.basis.inverse()).get_rotation_quaternion()
			h.spin = turn.get_axis() * turn.get_angle() / real_dt if turn.get_angle() > 1e-5 else Vector3.ZERO
		if h.item.is_empty():
			continue
		h.item.prev_xf = h.item.xf
		h.item.xf = h.pose * hold_of(h.item)


# --- waves ---

func update_waves() -> void:
	for w in waves:
		if not w.armed and met(w.def.trigger):
			w.armed = true
			w.at = time + w.def.get("delay", 0.0)
			events.append({"kind": "wave", "id": w.def.id})
		if w.armed and not w.spawned and time >= w.at:
			w.spawned = true
			for s in w.def.spawns:
				w.enemies.append(spawn_enemy(s))
			for i in w.def.get("items", []):
				add_item(i.weapon, Transform3D(Basis(Vector3.UP, deg_to_rad(i.get("yaw", 0.0))), LullGeom.vec3(i.at)))


func met(t: Dictionary) -> bool:
	match t.on:
		"start":
			return true
		"time":
			return time >= t.t
		"cleared":
			var w: Dictionary = waves[wave_index[t.wave]]
			return w.spawned and w.enemies.all(func(e: Dictionary) -> bool: return e.dead)
		"zone":
			var at := LullGeom.vec3(t.at)
			var half := LullGeom.vec3(t.size) / 2.0
			var d := (head.origin - at - Vector3(0, half.y, 0)).abs()
			return d.x <= half.x and d.y <= half.y and d.z <= half.z
		"broken":
			return obstacles.any(func(o: Dictionary) -> bool: return o.id == t.obstacle and o.broken)
		"any":
			return t.of.any(met)
	return false


# --- enemies ---

func spawn_enemy(s: Dictionary) -> Dictionary:
	var ai: Dictionary = cat.ai[s.ai].duplicate()
	for k in ai:
		if s.has(k) and k != "attack":
			ai[k] = s[k]
	ai.aim_s *= aim_ease
	var e := {"id": next_id, "spec": s, "body": LullBody.new(cat.bodies[s.body]), "ai": ai,
			"pos": Vector3(s.at[0], 0, s.at[1]) if s.at.size() == 2 else LullGeom.vec3(s.at), "yaw": deg_to_rad(s.get("yaw", 0.0)), "phase": 0.0, "walking": 0.0,
			"state": s.get("state", "walk"), "timer": s.get("state_s", ai.get(STATE_S.get(s.get("state"), ""), 0.0)) * (aim_ease if s.get("state") == "aim" else 1.0), "dead": false, "item": {}, "health": ai.health, "max_health": ai.health}
	next_id += 1
	if s.has("weapon"):
		e.item = add_item(s.weapon, Transform3D.IDENTITY)
		e.item.state = "enemy"
		e.item.owner = e.id
	enemies.append(e)
	pose_enemy(e, 0.0, null)
	events.append({"kind": "spawn", "id": e.id})
	return e


func alive() -> Array[Dictionary]:
	return enemies.filter(func(e: Dictionary) -> bool: return not e.dead)


func think(e: Dictionary, dt: float) -> void:
	var ai: Dictionary = e.ai
	var target := head.origin
	var flat: Vector3 = (target - e.pos) * Vector3(1, 0, 1)
	var d := flat.length()
	var eyes: Vector3 = e.body.at(e.body.def.eyes)
	var clear := line_clear(eyes, target, ["sight", "shots"] if ai.attack == "shoot" else ["sight"])
	var in_range: bool = d <= ai.keep + 0.05
	e.timer -= dt
	match e.state:
		"walk":
			# Disarmed: nothing to attack with, so it only walks.
			if in_range and clear and not e.item.is_empty():
				e.state = "aim"
				e.timer = ai.aim_s
				events.append({"kind": "aim", "id": e.id, "at": eyes})
		"aim":
			if not clear or d > ai.keep * 1.3 + 0.3:
				e.state = "walk"
			elif e.timer <= 0.0:
				attack(e)
		"swing":
			if e.timer <= 0.0:
				e.state = "cool"
				e.timer = ai.cooldown_s
		"cool":
			if e.timer <= 0.0:
				e.state = "aim" if clear and in_range else "walk"
				e.timer = ai.aim_s
				if e.state == "aim":
					events.append({"kind": "aim", "id": e.id, "at": eyes})
		"stagger":
			if e.timer <= 0.0:
				e.state = "walk"
	var want := atan2(-flat.x, -flat.z)
	e.yaw += clampf(wrapf(want - e.yaw, -PI, PI), -TURN_RATE * dt, TURN_RATE * dt)
	var moved := 0.0
	if e.state == "walk":
		moved = walk(e, target, dt)
	e.phase += moved / e.body.def.gait.stride * TAU
	e.walking = lerpf(e.walking, 1.0 if moved > 0.0 else 0.0, 1.0 - exp(-8.0 * dt))
	pose_enemy(e, dt, arm_target(e, target))
	if e.state == "swing":
		swing_hits(e)


func attack(e: Dictionary) -> void:
	if e.ai.attack == "swing":
		e.state = "swing"
		e.timer = e.ai.swing_s
		events.append({"kind": "swing", "id": e.id})
		return
	e.state = "cool"
	e.timer = e.ai.cooldown_s
	if e.item.is_empty() or not e.item.def.has("gun"):
		return
	var gun: Dictionary = e.item.def.gun
	var muzzle: Vector3 = e.item.xf * LullGeom.vec3(gun.muzzle)
	add_projectile(muzzle, (head.origin - muzzle).normalized() * gun.speed, gun.r, e.id, gun.round_mass, gun.get("damage", 1.0))
	events.append({"kind": "shot", "by": e.id, "at": muzzle})


# Where the arm points: down while walking, rising to the head while aiming; a swinger raises it and brings it down.
func arm_target(e: Dictionary, target: Vector3) -> Variant:
	var shoulder: Vector3 = e.body.at(e.body.def.arm.pivot)
	var forward := Basis(Vector3.UP, e.yaw) * Vector3.FORWARD
	var down := shoulder + Vector3.DOWN + forward * 0.15
	var progress := clampf(1.0 - e.timer / maxf(e.ai.aim_s, 1e-3), 0.0, 1.0)
	if e.ai.attack == "shoot":
		match e.state:
			"aim":
				return down.lerp(target, progress)
			"cool":
				return target
		return null
	var raised := shoulder + Basis(Vector3.UP, e.yaw) * WINDUP
	match e.state:
		"aim":
			return down.lerp(raised, progress)
		"swing":
			var u := clampf(1.0 - e.timer / e.ai.swing_s, 0.0, 1.0)
			var to := (target - shoulder).normalized()
			var side := to.cross(Vector3.UP).normalized()
			var up := side.cross(to).normalized()
			var a := deg_to_rad(lerpf(-20.0, SWING_DEG - 20.0, u))
			return shoulder + up.rotated(side, -a)
	return null


func pose_enemy(e: Dictionary, dt: float, aim: Variant) -> void:
	var b: LullBody = e.body
	b.pose(Transform3D(Basis(Vector3.UP, e.yaw), e.pos), e.phase, e.walking, aim, dt)
	if e.item.is_empty():
		return
	var chain: Array = [b.def.arm.pivot] + b.def.arm.points
	var hand := b.at(chain[-1])
	var dir := (hand - b.at(chain[-2])).normalized()
	var up_hint := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.95 else Basis(Vector3.UP, e.yaw) * Vector3.FORWARD
	e.item.prev_xf = e.item.xf
	e.item.xf = Transform3D(Basis.looking_at(dir, up_hint), hand)
	if dt <= 0.0:
		e.item.prev_xf = e.item.xf


# Steps toward the player, around the first thing in the way; returns metres moved.
func walk(e: Dictionary, target: Vector3, dt: float) -> float:
	var r: float = e.body.def.radius
	var goal := Vector3(target.x, e.pos.y, target.z)
	var to_goal: Vector3 = goal - e.pos
	var room: float = to_goal.length() - e.ai.keep
	if room <= 0.0:
		return 0.0
	var waypoint := detour(e.pos, goal, r)
	var dir: Vector3 = (waypoint - e.pos).normalized()
	var stride := minf(e.ai.walk * dt, room if waypoint == goal else (waypoint - e.pos).length() + 0.01)
	var before: Vector3 = e.pos
	e.pos += dir * stride
	e.pos = keep_out(e, r)
	return before.distance_to(e.pos)


func blocking(from: Vector3, to: Vector3, r: float, flag: String, feet := 0.0) -> Dictionary:
	var first := {}
	var first_t := 2.0
	for o in obstacles:
		if o.broken or flag not in o.def.blocks or not at_body_height(o, feet):
			continue
		var y: float = o.xf.origin.y
		var t := LullGeom.segment_box(Vector3(from.x, y, from.z), Vector3(to.x, y, to.z), o.xf, o.half, r)
		if t >= 0.0 and t < first_t:
			first_t = t
			first = o
	return first


func detour(from: Vector3, goal: Vector3, r: float) -> Vector3:
	var o := blocking(from, goal, r, "move", from.y)
	if o.is_empty():
		return goal
	var reach: Vector3 = o.half + Vector3.ONE * (r + CORNER_MARGIN)
	var best := goal
	var best_cost := INF
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var c: Vector3 = o.xf * Vector3(sx * reach.x, 0, sz * reach.z)
			c.y = from.y
			if c.distance_to(from) < 0.05:
				continue
			# A corner seen from here and from the goal is a way round; one seen from here only is a step toward one.
			var cost := from.distance_to(c) + c.distance_to(goal) + (100.0 if crosses(from, c, o, r * 0.9) else 0.0) + (10.0 if crosses(c, goal, o, r * 0.9) else 0.0)
			if cost < best_cost:
				best_cost = cost
				best = c
	return best


func crosses(a: Vector3, b: Vector3, o: Dictionary, r: float) -> bool:
	var y: float = o.xf.origin.y
	var t := LullGeom.segment_box(Vector3(a.x, y, a.z), Vector3(b.x, y, b.z), o.xf, o.half, r)
	return t >= 0.0 and t < 1.0


func at_body_height(o: Dictionary, feet: float) -> bool:
	var y: float = o.xf.origin.y
	return y + o.half.y > feet + STEP_H and y - o.half.y < feet + BODY_H


func keep_out(e: Dictionary, r: float) -> Vector3:
	var p: Vector3 = e.pos
	for o in obstacles:
		if o.broken or "move" not in o.def.blocks or not at_body_height(o, e.pos.y):
			continue
		var y: float = o.xf.origin.y
		p = LullGeom.push_out_of_box(Vector3(p.x, y, p.z), r, o.xf, o.half)
		p.y = e.pos.y
	for other in enemies:
		if other == e or other.dead:
			continue
		var gap: Vector3 = (p - other.pos) * Vector3(1, 0, 1)
		var need: float = r + other.body.def.radius
		if gap.length() < need and gap.length() > 1e-4:
			p += gap.normalized() * (need - gap.length()) * 0.5
	return p


func line_clear(a: Vector3, b: Vector3, flags: Array) -> bool:
	for o in obstacles:
		if o.broken or not flags.any(func(f: String) -> bool: return f in o.def.blocks):
			continue
		var t := LullGeom.segment_box(a, b, o.xf, o.half)
		if t >= 0.0 and t < 1.0:
			return false
	return true


# A swinging enemy's weapon against the player's held weapons (a parry) and body (death).
func swing_hits(e: Dictionary) -> void:
	if e.item.is_empty():
		return
	for v in e.item.def.volumes:
		var w0 := volume_ends(e.item.prev_xf, v)
		var w1 := volume_ends(e.item.xf, v)
		for side: String in hands:
			var held: Dictionary = hands[side].item
			if held.is_empty():
				continue
			for hv in held.def.volumes:
				var h := volume_ends(held.xf, hv)
				if not LullGeom.sweep_capsule(w0[0], w0[1], w1[0], w1[1], v.r, h[0], h[1], hv.r).is_empty():
					e.state = "cool"
					e.timer = e.ai.cooldown_s
					events.append({"kind": "parry", "id": e.id, "side": side})
					return
		for c in player_capsules():
			if not LullGeom.sweep_capsule(w0[0], w0[1], w1[0], w1[1], v.r, c[0], c[1], c[2]).is_empty():
				player_dies("swing", e.pos)
				return


func kill_enemy(e: Dictionary, part: int, kick: Vector3) -> void:
	if e.dead:
		return
	e.dead = true
	e.state = "dead"
	e.body.kill(part, kick)
	if not e.item.is_empty():
		var hand: int = e.body.index[e.body.def.arm.points[-1]]
		e.item.state = "flying"
		e.item.vel = e.body.vel[hand]
		e.item.thrown = false
		e.item = {}
	events.append({"kind": "kill", "id": e.id, "part": e.body.parts[part].name})


func collide(p: Vector3, r: float) -> Vector3:
	var q := LullBody.floor_only(p, r)
	for o in obstacles:
		if not o.broken and "move" in o.def.blocks:
			q = LullGeom.push_out_of_box(q, r, o.xf, o.half)
	return q


# --- hits ---

# Contact speed of a weapon volume between two poses, at share u from a to b.
static func point_velocity(prev: Transform3D, now: Transform3D, v: Dictionary, u: float, dt: float) -> Vector3:
	var p0 := volume_ends(prev, v)
	var p1 := volume_ends(now, v)
	return (p1[0].lerp(p1[1], u) - p0[0].lerp(p0[1], u)) / maxf(dt, 1e-6)


# Health a hit takes: nothing below the AI's shield for its class, else energy times the weapon's factor and the
# part's multiplier.
func damage_of(e: Dictionary, part: int, cls: String, energy: float, factor: float) -> float:
	if energy < e.ai.shield[cls]:
		return 0.0
	return energy * factor * e.body.def.parts[part].get("damage", 1.0)


# One contact of weapon class `cls` with `part`: `v` is the weapon's velocity relative to the part, `mass` what
# carries the energy. The "hit" event is the record of it; a hurt that does not kill staggers.
func hit(e: Dictionary, part: int, cls: String, v: Vector3, mass: float, factor: float, contact: Dictionary, who: Dictionary) -> Dictionary:
	var energy := 0.5 * mass * v.length_squared()
	var dmg := damage_of(e, part, cls, energy, factor)
	var ev := {"kind": "hit", "id": e.id, "part": e.body.parts[part].name, "part_index": part, "class": cls, "vel": v, "energy": energy, "damage": dmg,
			"blocked": dmg <= 0.0, "killed": false, "severed": false, "at": contact.at, "normal": contact.normal}
	ev.merge(who)
	events.append(ev)
	if dmg <= 0.0:
		return ev
	e.health -= dmg
	var sever: bool = cls == "edge" and e.body.parts[part].sever and not e.body.parts[part].cut
	if e.health > 0.0 and not sever:
		e.state = "stagger"
		e.timer = STAGGER_S
		return ev
	ev.killed = true
	kill_enemy(e, part, v.normalized() * minf(energy * KICK_PER_J, 8.0) + v * KICK_SHARE * 0.2)
	if sever:
		e.body.sever(part)
		ev.severed = true
		var cut: Dictionary = e.body.parts[part]
		events.append({"kind": "sever", "id": e.id, "part": cut.name, "part_index": part, "at": e.body.pos[cut.a],
				"normal": (e.body.pos[cut.b] - e.body.pos[cut.a]).normalized()})
	if who.get("by") == "player":
		kills += 1
		add_score(kill_points(ev), "kill")
	return ev


# Where a capsule touching a part meets its surface, and the outward normal there.
static func contact_of(on_weapon: Vector3, on_axis: Vector3, r: float, fallback: Vector3) -> Dictionary:
	var n := (on_weapon - on_axis).normalized() if on_weapon.distance_to(on_axis) > 1e-6 else fallback
	return {"at": on_axis + n * r, "normal": n}


# Velocity of a part's point at share u, in real time (alive bodies move on the game clock).
func part_velocity(e: Dictionary, part: int, u: float) -> Vector3:
	var p: Dictionary = e.body.parts[part]
	return e.body.vel[p.a].lerp(e.body.vel[p.b], u)


func held_hits(real_dt: float) -> void:
	if real_dt <= 0.0:
		return
	for side: String in hands:
		var it: Dictionary = hands[side].item
		if it.is_empty() or jumped(side, real_dt):
			continue
		for v in it.def.volumes:
			var a0 := volume_ends(it.prev_xf, v)
			var a1 := volume_ends(it.xf, v)
			var axis := (a1[1] - a1[0]).normalized()
			for e in alive():
				if it.hit_until.get(e.id, -1.0) > real_time:
					continue
				var first := first_part(e, a0, a1, v.r)
				if first.is_empty():
					continue
				var u := share_along(first.on0, a0[0].lerp(a1[0], first.t), a0[1].lerp(a1[1], first.t))
				var p: Dictionary = e.body.parts[first.part]
				var vel := point_velocity(it.prev_xf, it.xf, v, u, real_dt) - part_velocity(e, first.part, share_along(first.on1, e.body.pos[p.a], e.body.pos[p.b])) * scale
				it.hit_until[e.id] = real_time + RECHECK_S
				# A point counts only in a thrust; a point brushed sideways is no hit.
				if v.hit == "point" and vel.normalized().dot(axis) < POINT_ALIGN:
					continue
				hit(e, first.part, v.hit, vel, it.def.mass, v.get("damage", 1.0), contact_of(first.on0, first.on1, p.r, -vel.normalized()),
						{"side": side, "by": "player", "weapon": it.weapon})
			for k in obstacles.size():
				var o: Dictionary = obstacles[k]
				if o.broken or o.hp == INF or it.hit_until.get("o%d" % k, -1.0) > real_time:
					continue
				var t := LullGeom.segment_box(a1[0], a1[1], o.xf, o.half, v.r)
				if t < 0.0 or 0.5 * it.def.mass * point_velocity(it.prev_xf, it.xf, v, 1.0, real_dt).length_squared() < o.def.get("shield", OBSTACLE_SHIELD_J):
					continue
				it.hit_until["o%d" % k] = real_time + RECHECK_S
				damage(o, a1[0].lerp(a1[1], t), axis)


# The part a capsule moving from ends a0 to a1 touches first: the sweep's contact plus "part", or {}.
func first_part(e: Dictionary, a0: Array[Vector3], a1: Array[Vector3], r: float) -> Dictionary:
	var best := {}
	for i in e.body.parts.size():
		var p: Dictionary = e.body.parts[i]
		var s := LullGeom.sweep_capsule(a0[0], a0[1], a1[0], a1[1], r, e.body.pos[p.a], e.body.pos[p.b], p.r)
		if not s.is_empty() and (best.is_empty() or s.t < best.t):
			best = s
			best.part = i
	return best


static func share_along(p: Vector3, a: Vector3, b: Vector3) -> float:
	return clampf((p - a).dot(b - a) / maxf((b - a).length_squared(), 1e-9), 0.0, 1.0)


func damage(o: Dictionary, at: Vector3, dir: Vector3) -> void:
	o.hp -= 1
	events.append({"kind": "crack", "at": at})
	if o.hp > 0:
		return
	o.broken = true
	events.append({"kind": "shatter", "obstacle": obstacles.find(o), "at": at})
	var size: Vector3 = o.half * 2.0
	var n := clampi(int(size.x * size.y * size.z * 80.0) + 12, 12, 60)
	var piece := pow(size.x * size.y * size.z / n, 1.0 / 3.0)
	for k in n:
		if shards.size() >= SHARD_LIMIT:
			shards.pop_front()
		var local: Vector3 = Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * o.half
		var p: Vector3 = o.xf * local
		var out := (p - at).normalized() * rng.randf_range(0.5, 2.0) + dir * rng.randf_range(0.5, 2.5)
		shards.append({"pos": p, "vel": out, "spin": Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * 8.0,
				"basis": o.xf.basis, "size": Vector3(rng.randf_range(0.5, 1.5), rng.randf_range(0.5, 1.5), rng.randf_range(0.2, 1.0)) * minf(piece, minf(size.x, minf(size.y, size.z)) * 1.5),
				"kind": o.kind})


# --- flight ---

func fly(it: Dictionary, dt: float) -> void:
	if dt <= 0.0:
		return
	it.vel += LullBody.GRAVITY * dt
	var prev: Transform3D = it.xf
	var turn := Basis(it.spin.normalized(), it.spin.length() * dt) if it.spin.length() > 1e-4 else Basis.IDENTITY
	var basis: Basis = turn * prev.basis
	if it.def.has("flight") and it.vel.length() > 0.1:
		# Weathervaning: the tail's drag turns the point into the airflow.
		var nose := -basis.z
		var arc := Quaternion(nose, it.vel.normalized())
		basis = Basis(Quaternion.IDENTITY.slerp(arc, 1.0 - exp(-it.def.flight.weathervane * dt))) * basis
	var next := Transform3D(basis.orthonormalized(), prev.origin + it.vel * dt)
	if it.thrown:
		for v in it.def.volumes:
			var a0 := volume_ends(prev, v)
			var a1 := volume_ends(next, v)
			var axis := (a1[1] - a1[0]).normalized()
			for e in alive():
				var first := first_part(e, a0, a1, v.r)
				if first.is_empty():
					continue
				var p: Dictionary = e.body.parts[first.part]
				var vel: Vector3 = it.vel - part_velocity(e, first.part, share_along(first.on1, e.body.pos[p.a], e.body.pos[p.b]))
				if v.hit == "point" and vel.normalized().dot(axis) < POINT_ALIGN:
					continue
				var contact := contact_of(first.on0, first.on1, p.r, -vel.normalized())
				it.struck = true
				var ev := hit(e, first.part, v.hit, vel, it.def.mass, v.get("damage", 1.0), contact,
						{"by": "player", "weapon": it.weapon, "thrown": true})
				if v.hit == "point" and not ev.blocked:
					stick(it, next, a1[1], contact.at + axis * STICK_DEPTH, {"enemy": e, "part": first.part})
					return
				it.vel *= -BOUNCE
				it.spin *= BOUNCE
				it.prev_xf = prev
				return
	var wall := first_obstacle(it, prev, next)
	if not wall.is_empty():
		var o: Dictionary = wall.obstacle
		var at: Vector3 = wall.at
		var energy: float = 0.5 * it.def.mass * it.vel.length_squared()
		var hard_enough: bool = it.thrown and energy >= o.def.get("shield", OBSTACLE_SHIELD_J)
		if hard_enough and o.hp != INF:
			damage(o, at, it.vel.normalized())
			if o.broken and o.def.get("pierce", false):
				it.prev_xf = prev
				it.xf = next
				return
		var v: Dictionary = wall.volume
		var axis := (volume_ends(next, v)[1] - volume_ends(next, v)[0]).normalized()
		if hard_enough and v.hit == "point" and wall.end == 1 and it.vel.normalized().dot(axis) >= POINT_ALIGN:
			stick(it, next, volume_ends(next, v)[1], at + axis * STICK_DEPTH, {})
			return
		var top: float = o.xf.origin.y + o.half.y
		if it.vel.y < 0.0 and at.y >= top - 0.05:
			rest_at(it, Vector3(next.origin.x, top, next.origin.z))
			return
		it.vel *= -BOUNCE
		it.spin *= BOUNCE
		end_throw(it)
		it.prev_xf = prev
		return
	it.prev_xf = prev
	it.xf = next
	var low := INF
	for v in it.def.volumes:
		for p in volume_ends(next, v):
			low = minf(low, p.y - v.r)
	if low <= 0.0:
		rest_at(it, Vector3(next.origin.x, 0.0, next.origin.z))


# The first shot-blocking obstacle any volume end meets moving from prev to next: {obstacle, at, volume, end}.
func first_obstacle(it: Dictionary, prev: Transform3D, next: Transform3D) -> Dictionary:
	var best := {}
	var best_t := 2.0
	for o in obstacles:
		if o.broken or "shots" not in o.def.blocks:
			continue
		for v in it.def.volumes:
			var e0 := volume_ends(prev, v)
			var e1 := volume_ends(next, v)
			for end in 2:
				var t := LullGeom.segment_box(e0[end], e1[end], o.xf, o.half, v.r)
				if t >= 0.0 and t < best_t:
					best_t = t
					best = {"obstacle": o, "at": e0[end].lerp(e1[end], t), "volume": v, "end": end}
	return best


# Drives the point (`tip`, where the weapon at `xf` has it) to `to` and leaves the weapon there, fixed to an enemy's
# part if `on` names one ({"enemy", "part"}), else to the world.
func stick(it: Dictionary, xf: Transform3D, tip: Vector3, to: Vector3, on: Dictionary) -> void:
	it.state = "stuck"
	end_throw(it)
	it.vel = Vector3.ZERO
	it.spin = Vector3.ZERO
	it.xf = Transform3D(xf.basis, xf.origin + to - tip)
	it.prev_xf = it.xf
	if not on.is_empty():
		var b: LullBody = on.enemy.body
		var p: Dictionary = b.parts[on.part]
		on.a = b.pos[p.a]
		on.axis = (b.pos[p.b] - b.pos[p.a]).normalized()
		on.xf = it.xf
	it.stuck = on
	events.append({"kind": "stick", "weapon": it.weapon, "at": to, "id": on.enemy.id if on.has("enemy") else -1})


# A weapon stuck in a body turns and moves with its part (shortest turn of the part's axis since it went in).
func follow_stuck(it: Dictionary) -> void:
	var on: Dictionary = it.get("stuck", {})
	if on.is_empty():
		return
	var b: LullBody = on.enemy.body
	var p: Dictionary = b.parts[on.part]
	var axis := (b.pos[p.b] - b.pos[p.a]).normalized()
	var turn := Basis(Quaternion(on.axis, axis)) if on.axis.dot(axis) > -0.999 else Basis.IDENTITY
	it.prev_xf = it.xf
	it.xf = Transform3D(turn * on.xf.basis, b.pos[p.a] + turn * (on.xf.origin - on.a))


func reach(it: Dictionary) -> float:
	return it.def.volumes.reduce(func(m: float, v: Dictionary) -> float: return maxf(m, v.r), 0.0)


# Lies the weapon flat on a surface at height `at.y`, keeping its heading.
func rest_at(it: Dictionary, at: Vector3) -> void:
	var fwd: Vector3 = -it.xf.basis.z * Vector3(1, 0, 1)
	var yaw := atan2(-fwd.x, -fwd.z) if fwd.length() > 1e-3 else 0.0
	var lift := 0.0
	for v in it.def.volumes:
		lift = maxf(lift, maxf(-v.a[1], -v.b[1]) + v.r)
	it.state = "rest"
	end_throw(it)
	it.vel = Vector3.ZERO
	it.spin = Vector3.ZERO
	it.xf = Transform3D(Basis(Vector3.UP, yaw), at + Vector3(0, lift, 0))
	it.prev_xf = it.xf
	events.append({"kind": "land", "weapon": it.weapon})


func fly_projectiles(dt: float, real_dt: float) -> void:
	for p in projectiles:
		if p.alive:
			fly_projectile(p, dt, real_dt)
	projectiles = projectiles.filter(func(p: Dictionary) -> bool: return p.alive)


func fly_projectile(p: Dictionary, dt: float, real_dt: float) -> void:
	var p0: Vector3 = p.pos
	var p1: Vector3 = p0 + p.vel * dt
	for side: String in hands:
		var it: Dictionary = hands[side].item
		if it.is_empty() or jumped(side, real_dt):
			continue
		for v in it.def.volumes:
			var a0 := volume_ends(it.prev_xf, v)
			var a1 := volume_ends(it.xf, v)
			var s := LullGeom.sweep_capsule(a0[0], a0[1], a1[0], a1[1], v.r, p0, p1, p.r)
			if s.is_empty():
				continue
			var normal: Vector3 = (s.on1 - s.on0).normalized() if s.on1 != s.on0 else -p.vel.normalized()
			var hand_v := point_velocity(it.prev_xf, it.xf, v, share_along(s.on0, a1[0], a1[1]), real_dt) if real_dt > 0.0 else Vector3.ZERO
			var rel: Vector3 = p.vel - hand_v
			p.vel = hand_v + rel - 2.0 * minf(rel.dot(normal), 0.0) * normal
			p.pos = s.on0 + normal * (v.r + p.r + 0.01)
			p.owner = "player"
			events.append({"kind": "deflect", "side": side, "at": p.pos})
			return
	if dt <= 0.0:
		return
	p.age += dt
	var best_t := 2.0
	var found := {}
	for o in obstacles:
		if o.broken or "shots" not in o.def.blocks:
			continue
		var t := LullGeom.segment_box(p0, p1, o.xf, o.half, p.r)
		if t >= 0.0 and t < best_t:
			best_t = t
			found = {"obstacle": o}
	for e in alive():
		if p.owner is int and p.owner == e.id:
			continue
		for i in e.body.parts.size():
			var part: Dictionary = e.body.parts[i]
			var g := LullGeom.capsule_gap(p0, p1, p.r, e.body.pos[part.a], e.body.pos[part.b], part.r)
			var t := share_along(g.on0, p0, p1)
			if g.gap <= 0.0 and t < best_t:
				best_t = t
				found = {"enemy": e, "part": i, "gap": g}
	if p.owner is not String or p.owner != "player":
		for c in player_capsules():
			var g := LullGeom.capsule_gap(p0, p1, p.r, c[0], c[1], c[2])
			var t := share_along(g.on0, p0, p1)
			if g.gap <= 0.0 and t < best_t:
				best_t = t
				found = {"player": true}
	var at := p0.lerp(p1, clampf(best_t, 0.0, 1.0))
	if found.has("obstacle"):
		var o: Dictionary = found.obstacle
		if o.hp != INF:
			damage(o, at, p.vel.normalized())
		if o.broken and o.def.get("pierce", false):
			p.pos = p1
			return
		p.alive = false
		events.append({"kind": "spark", "at": at})
		if p.get("fired", false):
			miss("shot")
		return
	if found.has("enemy"):
		var e: Dictionary = found.enemy
		var part: Dictionary = e.body.parts[found.part]
		var vel: Vector3 = p.vel - part_velocity(e, found.part, share_along(found.gap.on1, e.body.pos[part.a], e.body.pos[part.b]))
		hit(e, found.part, "bullet", vel, p.mass, p.damage, contact_of(found.gap.on0, found.gap.on1, part.r, -vel.normalized()),
				{"by": "player" if p.owner is String and p.owner == "player" else p.owner})
		p.alive = false
		return
	if found.has("player"):
		p.alive = false
		player_dies("shot", p.pos - p.vel.normalized() * 3.0)
		return
	p.pos = p1
	if p1.y < 0.0 or p.age > SHOT_LIFE_S:
		p.alive = false
		if p.get("fired", false):
			miss("shot")


func settle_shards(dt: float) -> void:
	if dt <= 0.0:
		return
	for s in shards:
		s.vel += LullBody.GRAVITY * dt
		s.pos += s.vel * dt
		if s.spin.length() > 1e-3:
			s.basis = Basis(s.spin.normalized(), s.spin.length() * dt) * s.basis
		var floor_y: float = s.size.z * 0.5
		if s.pos.y < floor_y:
			s.pos.y = floor_y
			s.vel = Vector3(s.vel.x * 0.5, -s.vel.y * 0.25, s.vel.z * 0.5)
			s.spin *= 0.6
