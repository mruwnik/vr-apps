class_name SiegeWorld
extends RefCounted

const WALL_SEGMENTS := 5
const WALL_Z := -1.5
const SEGMENT_W := 1.0
const WALL_H := 1.2
const WALL_T := 0.3
const WALL_RANGE := 2.0
const CATAPULT_SIZE := Vector3(2.0, 1.2, 1.5)
const CATAPULT_HP := 3
const LAUNCH_OFFSET := Vector3(0.0, 2.2, 0.0)
const RESPAWN_S := 5.0
const RANGE_SPREAD := 0.3
const BEARING_TRIES := 12
const BARREL_R := 0.3
const BARREL_H := 0.9
const BARREL_FUSE_S := 0.3
const BARREL_SIDE_M := 3.0
const BARREL_GAP_M := 2.5
const CLUSTER := 3
const MAX_CLUSTERS := 4
const BLAST_R := 3.0
const AIM_AHEAD_M := 0.7
const AIM_HEIGHT := 1.4
const AIM_LOW := 0.3
const HEIGHT_SHARE := 0.5
const SKILL := [0.6, 1.5]
const WILD_M := [1.5, 3.5]
const MIN_FLIGHT_S := 0.8
const PERIOD_JITTER := 0.3
const LOCKOUT_S := 0.1
const FUSE_EPS := 1e-4
const TOUCH_SAMPLES := 4
# Before the game starts a catapult lobs a harmless practice bomb this often; batting one back starts the game.
const PRACTICE_S := 6.0
# A swing that came this close without touching is a near miss, told once the bomb has been clear of the bat this long.
const NEAR_MISS_M := 0.5
const NEAR_MISS_WAIT_S := 0.2
# A grounded bomb hit upward faster than this takes off; slower it rolls, braked by the grass.
const LIFT_MS := 1.0
const ROLL_DECEL := 4.0
const REST_MS := 0.3
# The ground (SiegeScenery draws the same function): the wall-walk the player stands on at y 0, the field at field_y
# with hills, and a ditch along the wall deep enough to make it WALL_MIN_M tall, water standing MOAT_FILL_M deep in it.
const WALK_HALF_M := 14.0
const WALK_FRONT := -1.65
const WALK_BACK := 3.0
const FLAT_HALF_X := 24.0
const FLAT_FAR_Z := -85.0
const WALL_MIN_M := 5.0
const DITCH_OUT_M := 9.0
const MOAT_M := DITCH_OUT_M + 12.0
const MOAT_FILL_M := 1.5
# A step in the ground higher than this within one frame is a face (the rampart), not a slope to land on.
const FACE_M := 0.3
# Stone that stops bombs besides the wall segments, as SiegeScenery draws it: the battlements on along the walk (crenels
# counted solid, like the segments'), the low wall at the walk's back, and a round tower at each end: a drum, a corbel
# carrying the merlons (outer face TOWER_R) up to MERLON_TOP_Y, an open gap, and a conical roof from the eaves.
const BATTLEMENT_X := [2.5, 13.5]
const REAR_T := 0.3
const REAR_H := 0.55
const TOWER_X := WALK_HALF_M + 0.6 * 2.6
const TOWER_Z := (WALK_FRONT + WALK_BACK) / 2.0
const DRUM_R := 2.6
const TOWER_R := 2.85
const MERLON_TOP_Y := 4.0
const EAVE_Y := 4.6
const ROOF_R := 2.95
const ROOF_TOP_Y := 9.2

var field_y := 0.0
var distance := 30.0
var period := 4.0
var scatter := 0.9
var flight := 2.0
var flight_spread := 0.6
var wild := 0.15
var fuse_extra := 1.5
var catapults_start := 1
var catapults_max := 5
var ramp_s := 40.0
var spread_deg := 45.0
var auto := true
var player := Vector3(0.0, 1.5, 0.0)
var rng := RandomNumberGenerator.new()

var bombs: Array = []
var barrels: Array = []
var catapults: Array = []
var wall: Array = []
var score := 0
var hits := 0
var kills := 0
var time := 0.0
var started := false
var practice_in := 0.0
var events: Array = []
var next_id := 0


func _init() -> void:
	new_game()


func new_game() -> void:
	bombs = []
	barrels = []
	catapults = []
	wall = []
	for i in WALL_SEGMENTS:
		wall.append(true)
	score = 0
	hits = 0
	kills = 0
	time = 0.0
	started = false
	practice_in = 0.0
	for i in catapults_start:
		add_catapult()


func start() -> void:
	if started:
		return
	started = true
	for c: Dictionary in catapults:
		c.lob_in = rng.randf_range(0.3, 1.0) * period
	events.append({"kind": "start"})


static func make_catapult(id: int, bearing: float, range_f: float) -> Dictionary:
	return {"id": id, "bearing": bearing, "range": range_f, "pos": Vector3.ZERO, "hp": CATAPULT_HP, "respawn_in": 0.0,
			"clusters": 1, "lob_in": 0.0, "skill": 1.0}


func alive() -> Array:
	return catapults.filter(func(c: Dictionary) -> bool: return c.hp > 0)


func catapult(id: int) -> Dictionary:
	for c: Dictionary in catapults:
		if c.id == id:
			return c
	return {}


# The bearing among a few random ones that keeps furthest from the other catapults, so they spread around.
func free_bearing(except: Dictionary) -> float:
	var half := deg_to_rad(spread_deg)
	var best := 0.0
	var best_gap := -1.0
	for i in BEARING_TRIES:
		var b := rng.randf_range(-half, half)
		var gap := INF
		for c: Dictionary in catapults:
			if c != except:
				gap = minf(gap, absf(c.bearing - b))
		if gap > best_gap:
			best = b
			best_gap = gap
	return best


func add_catapult() -> void:
	var c := make_catapult(catapults.size(), 0.0, 1.0)
	catapults.append(c)
	deploy(c)
	events.append({"kind": "catapult_new", "cat": c.id})


# New bearing, range, aim skill and barrels: used when a catapult joins and when it comes back.
func deploy(c: Dictionary) -> void:
	c.bearing = free_bearing(c)
	c.range = rng.randf_range(1.0 - RANGE_SPREAD, 1.0 + RANGE_SPREAD)
	c.skill = rng.randf_range(SKILL[0], SKILL[1])
	c.hp = CATAPULT_HP
	c.lob_in = rng.randf_range(0.3, 1.0) * period
	barrels = barrels.filter(func(b: Dictionary) -> bool: return b.cat != c.id)
	for k in c.clusters:
		var side := 1.0 if k % 2 == 0 else -1.0
		for i in CLUSTER:
			barrels.append({"cat": c.id, "local": Vector2(side * (BARREL_SIDE_M + BARREL_GAP_M * i), BARREL_SIDE_M * (k >> 1)),
					"pos": Vector3.ZERO, "alive": true, "boom_in": 0.0})
	place(c)


# Catapults face the player from their bearing; barrel clusters sit beside them, later rows nearer the player.
func place(c: Dictionary) -> void:
	var facing := Basis(Vector3.UP, -c.bearing)
	c.pos = facing * Vector3(0.0, 0.0, -distance * c.range)
	c.pos.y = ground(c.pos)
	for b: Dictionary in barrels:
		if b.cat == c.id:
			b.pos = c.pos + facing * Vector3(b.local.x, 0.0, b.local.y)
			b.pos.y = ground(b.pos) + BARREL_H / 2.0


func set_distance(d: float) -> void:
	distance = d
	for c: Dictionary in catapults:
		place(c)


static func hills(x: float, z: float) -> float:
	var flat := maxf(smoothstep(FLAT_HALF_X, FLAT_HALF_X + 40.0, absf(x)), smoothstep(-FLAT_FAR_Z, -FLAT_FAR_Z + 50.0, -z))
	var behind := smoothstep(5.0, 25.0, z)
	var rolling := 3.0 * sin(x * 0.043 + 1.3) * sin(z * 0.037 + 0.4) + 1.6 * sin(x * 0.11 + z * 0.07) + 4.0
	var fade := 1.0 - smoothstep(70.0, 110.0, Vector2(x, z).length())
	return maxf(flat, behind * 0.5) * rolling * fade


static func ditch_m(p_field_y: float) -> float:
	return maxf(0.0, WALL_MIN_M + p_field_y)


# How far the ground lies below the field: the ditch runs along the wall, its far bank rising to the field over
# 10 m; past the towers its near bank rises the same way.
static func dip(x: float, z: float, ditch: float) -> float:
	var edge := WALK_FRONT - DITCH_OUT_M
	var far := smoothstep(edge - 10.0, edge, z)
	var castle := 1.0 - smoothstep(WALK_HALF_M + 5.5, WALK_HALF_M + 11.0, absf(x)) if z <= WALK_BACK else 0.0
	var near := 1.0 - smoothstep(WALK_FRONT, WALK_FRONT + 10.0, z)
	return ditch * minf(far, maxf(castle, near))


static func terrain_y(x: float, z: float, p_field_y: float) -> float:
	return p_field_y + hills(x, z) - dip(x, z, ditch_m(p_field_y))


static func moat_y(p_field_y: float) -> float:
	return p_field_y - ditch_m(p_field_y) + MOAT_FILL_M


static func on_walk(x: float, z: float) -> bool:
	return absf(x) <= WALK_HALF_M and z >= WALK_FRONT and z <= WALK_BACK


static func ground_y(x: float, z: float, p_field_y: float) -> float:
	if on_walk(x, z):
		return 0.0
	var g := terrain_y(x, z, p_field_y)
	if ditch_m(p_field_y) > 0.0 and z < WALK_FRONT and z >= WALK_FRONT - MOAT_M:
		g = maxf(g, moat_y(p_field_y))
	return g


func ground(p: Vector3) -> float:
	return ground_y(p.x, p.z, field_y)


func wall_alive() -> int:
	return wall.count(true)


func over() -> bool:
	return wall_alive() == 0


static func segment_x(i: int) -> float:
	return (i - (WALL_SEGMENTS - 1) / 2.0) * SEGMENT_W


func add_bomb(pos: Vector3, vel: Vector3, fuse: float) -> Dictionary:
	var b := {"id": next_id, "pos": pos, "vel": vel, "age": 0.0, "fuse": fuse, "armed": false, "landed": false, "hit_at": -1.0,
			"closest": INF, "closest_age": 0.0, "told": false}
	next_id += 1
	bombs.append(b)
	return b


# A lob from a random standing catapult, for the page's button.
func lob() -> Dictionary:
	var standing := alive()
	return {} if standing.is_empty() else lob_from(standing[rng.randi() % standing.size()])


# Aim scatters around a spot just in front of the player, by the catapult's skill; now and then a lob goes wide.
func lob_from(c: Dictionary) -> Dictionary:
	var spot: Vector2 = SiegeSim.disc_point(rng, scatter * c.skill)
	var aim := Vector3(player.x + spot.x, AIM_HEIGHT, player.z - AIM_AHEAD_M + spot.y)
	aim.y = maxf(AIM_LOW, AIM_HEIGHT + rng.randf_range(-1.0, 1.0) * HEIGHT_SHARE * scatter * c.skill)
	if rng.randf() < wild:
		var off := Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(WILD_M[0], WILD_M[1])
		aim += Vector3(off.x, 0.0, off.y)
	var t := maxf(MIN_FLIGHT_S, flight + rng.randf_range(-flight_spread, flight_spread))
	var from: Vector3 = c.pos + LAUNCH_OFFSET
	events.append({"kind": "lob", "cat": c.id})
	var b := add_bomb(from, SiegeSim.solve_lob(from, aim, t), t + fuse_extra)
	b.merge({"cat": c.id, "aim": aim, "flight": t})
	return b


func step(dt: float, bat := {}) -> void:
	if over():
		return
	if not started:
		practice(dt)
	else:
		time += dt
		ramp(dt)
	var remaining: Array = []
	for b: Dictionary in bombs:
		if step_bomb(b, dt, bat):
			remaining.append(b)
	bombs = remaining


func practice(dt: float) -> void:
	practice_in -= dt
	var standing := alive()
	if auto and practice_in <= 0.0 and bombs.is_empty() and not standing.is_empty():
		practice_in = PRACTICE_S
		lob_from(standing[0])


func ramp(dt: float) -> void:
	while catapults.size() < mini(catapults_max, catapults_start + floori(time / ramp_s)):
		add_catapult()
	tick_timers(dt)


func tick_timers(dt: float) -> void:
	for c: Dictionary in catapults:
		if c.hp <= 0:
			c.respawn_in -= dt
			if c.respawn_in <= 0.0:
				c.clusters = mini(c.clusters + 1, MAX_CLUSTERS)
				deploy(c)
				events.append({"kind": "respawn", "cat": c.id})
			continue
		c.lob_in -= dt
		if auto and c.lob_in <= 0.0:
			c.lob_in = period * rng.randf_range(1.0 - PERIOD_JITTER, 1.0 + PERIOD_JITTER)
			lob_from(c)
	for barrel: Dictionary in barrels:
		if barrel.boom_in <= 0.0:
			continue
		barrel.boom_in -= dt
		if barrel.boom_in <= 0.0:
			explode(barrel.pos)


# True while the bomb stays in play.
func step_bomb(b: Dictionary, dt: float, bat: Dictionary) -> bool:
	var prev: Vector3 = b.pos
	b.age += dt
	if b.landed:
		b.pos += b.vel * dt
		b.vel = b.vel.move_toward(Vector3.ZERO, ROLL_DECEL * dt)
		b.landed = ground(b.pos) + SiegeSim.BOMB_R > b.pos.y - FACE_M
		if b.landed:
			b.pos.y = ground(b.pos) + SiegeSim.BOMB_R
	else:
		var s := ArcheryPhysics.step({"pos": b.pos, "vel": b.vel, "t": 0.0}, dt, SiegeSim.bomb_spec(), Vector3.ZERO)
		b.pos = s.pos
		b.vel = s.vel
	if not bat.is_empty() and b.age - b.hit_at >= LOCKOUT_S:
		var contact := SiegeSim.sweep(bat, prev, b.pos)
		if contact.has("normal"):
			bat_hit(b, contact, SiegeSim.point_velocity(bat, contact.u))
		elif contact.gap < b.closest:
			b.closest = contact.gap
			b.closest_age = b.age
			b.closest_off = contact.bomb - contact.point
			b.closest_at = contact.bomb
	tell_near_miss(b)
	var stone := stone_hit(prev, b.pos)
	if not b.armed and not stone.is_empty():
		var rest: Vector3 = b.pos - stone.clear
		b.vel -= minf(b.vel.dot(stone.normal), 0.0) * stone.normal
		b.pos = stone.clear + rest - minf(rest.dot(stone.normal), 0.0) * stone.normal
	var blows := false
	var floor_y := ground(b.pos) + SiegeSim.BOMB_R
	if not b.landed and b.pos.y <= floor_y:
		if floor_y - ground(prev) - SiegeSim.BOMB_R > FACE_M and prev.y < floor_y:
			blows = b.armed
			b.pos = prev
			b.vel = Vector3(0.0, minf(b.vel.y, 0.0), 0.0)
		elif b.vel.y <= 0.0:
			blows = b.armed
			b.pos.y = floor_y
			b.landed = true
			b.vel = Vector3.ZERO
	if b.armed:
		var touch := first_touch(prev, b.pos)
		if not touch.is_empty():
			b.pos = touch.pos
		blows = blows or not touch.is_empty() or (b.landed and b.vel.length() < REST_MS)
	else:
		blows = b.age >= b.fuse
		if blows:
			events.append({"kind": "miss", "id": b.id, "gap": b.closest})
	return not boom_if(blows, b.pos)


func tell_near_miss(b: Dictionary) -> void:
	if b.told or b.armed or b.closest >= NEAR_MISS_M or b.age - b.closest_age < NEAR_MISS_WAIT_S:
		return
	b.told = true
	events.append({"kind": "near_miss", "id": b.id, "pos": b.closest_at, "gap": b.closest,
			"words": near_miss_words(b.closest_off, b.closest, player)})


# Where the bat passed the bomb, seen from `eye`: over/under when the miss was mostly vertical, else left/right of
# it or short of/inside it.
static func near_miss_words(off: Vector3, gap: float, eye: Vector3) -> String:
	var ahead := Vector3(off.x, 0.0, off.z)
	var away := Vector3(-eye.x, 0.0, -eye.z - 1.0).normalized()
	var right := away.cross(Vector3.UP)
	var where := "under" if off.y > 0.0 else "over"
	if absf(off.y) < ahead.length():
		var across := ahead.dot(right)
		var along := ahead.dot(away)
		where = ("left" if across > 0.0 else "right") if absf(across) > absf(along) else ("short" if along > 0.0 else "inside")
	return "%d cm %s" % [roundi(gap * 100.0), where]


func boom_if(cond: bool, pos: Vector3) -> bool:
	if cond:
		explode(pos)
	return cond


func bat_hit(b: Dictionary, contact: Dictionary, v_bat: Vector3) -> void:
	if (b.vel - v_bat).dot(contact.normal) >= 0.0:
		return
	b.pos = contact.bomb
	b.vel = SiegeSim.reflect(b.vel, v_bat, contact.normal)
	if b.landed:
		b.vel.y = maxf(b.vel.y, 0.0)
		b.landed = b.vel.y <= LIFT_MS
		if b.landed:
			b.vel.y = 0.0
	b.armed = true
	b.hit_at = b.age
	start()
	score += 1
	hits += 1
	events.append({"kind": "hit", "id": b.id, "pos": b.pos, "u": contact.u, "bat_ms": v_bat.length(), "out": b.vel})


# Headless stand-in for a swing: a bat moving at `v_bat` meets the bomb nearest the player head on.
func hit_nearest(v_bat: Vector3) -> Dictionary:
	if bombs.is_empty() or v_bat.is_zero_approx():
		return {"hit": false}
	var b: Dictionary = bombs.reduce(func(a: Dictionary, c: Dictionary) -> Dictionary: return a if a.pos.distance_to(player) <= c.pos.distance_to(player) else c)
	var hits_before := hits
	bat_hit(b, {"bomb": b.pos, "normal": v_bat.normalized(), "u": 0.5}, v_bat)
	return {"hit": hits > hits_before, "id": b.id, "vel": arr(b.vel)}


# {} or {"pos"}: the first of a few points along the frame's path that touches something.
func first_touch(a: Vector3, b: Vector3) -> Dictionary:
	for i in range(1, TOUCH_SAMPLES + 1):
		var p := a.lerp(b, float(i) / TOUCH_SAMPLES)
		if touching(p):
			return {"pos": p}
	return {}


func stone_boxes() -> Array:
	var out := []
	for i in WALL_SEGMENTS:
		var lo := Vector3(segment_x(i) - SEGMENT_W / 2.0, 0.0, WALL_Z - WALL_T / 2.0)
		if wall[i]:
			out.append([lo, lo + Vector3(SEGMENT_W, WALL_H, WALL_T)])
	for side in [-1.0, 1.0]:
		var xs: Array = BATTLEMENT_X.map(func(x: float) -> float: return side * x)
		out.append([Vector3(xs.min(), 0.0, WALL_Z - WALL_T / 2.0), Vector3(xs.max(), WALL_H, WALL_Z + WALL_T / 2.0)])
	out.append([Vector3(-WALK_HALF_M, 0.0, WALK_BACK - REAR_T), Vector3(WALK_HALF_M, REAR_H, WALK_BACK)])
	return out


# Unhit bombs slide on stone: {} or the last clear point along the frame's path and the normal at the touch.
func stone_hit(a: Vector3, b: Vector3) -> Dictionary:
	var n := maxi(1, ceili(a.distance_to(b) / (0.5 * SiegeSim.BOMB_R)))
	var clear := a
	for i in range(1, n + 1):
		var p := a.lerp(b, float(i) / n)
		var normal := stone_normal(p)
		if normal != Vector3.ZERO:
			return {"clear": clear, "normal": normal}
		clear = p
	return {}


# Outward normal of the stone a bomb centred at `p` touches, zero when clear.
func stone_normal(p: Vector3) -> Vector3:
	for box: Array in stone_boxes():
		var out: Vector3 = p - p.clamp(box[0], box[1])
		if out.length() < SiegeSim.BOMB_R:
			return out.normalized() if out.length() > 1e-6 else Vector3.UP
	for side in [-1.0, 1.0]:
		var n := tower_normal(p - Vector3(side * TOWER_X, 0.0, TOWER_Z))
		if n != Vector3.ZERO:
			return n
	return Vector3.ZERO


# A tower's body in its meridian plane (distance off the axis, height), from its battered foot in the ditch up the drum
# and corbel to the merlons' tops; the axis closes it.
static func tower_body(p_field_y: float) -> PackedVector2Array:
	var foot := p_field_y - ditch_m(p_field_y)
	return PackedVector2Array([Vector2(0.0, foot - 1.0), Vector2(DRUM_R + 0.6, foot - 1.0), Vector2(DRUM_R + 0.25, foot + 1.8),
			Vector2(DRUM_R, foot + 2.5), Vector2(DRUM_R, 2.8), Vector2(TOWER_R, 2.9), Vector2(TOWER_R, MERLON_TOP_Y),
			Vector2(0.0, MERLON_TOP_Y)])


# `p` relative to the tower's axis at the walk's level; the roof is a cone over its eaves.
func tower_normal(p: Vector3) -> Vector3:
	var d := Vector2(p.x, p.z).length()
	var out := Vector3(p.x, 0.0, p.z) / maxf(d, 1e-6)
	var q := Vector2(d, p.y)
	var body := tower_body(field_y)
	var near := Vector2.INF
	for i in range(1, body.size() - 1):
		var c := Geometry2D.get_closest_point_to_segment(q, body[i], body[i + 1])
		if q.distance_to(c) < q.distance_to(near):
			near = c
	if Geometry2D.is_point_in_polygon(q, body):
		return out
	if q.distance_to(near) < SiegeSim.BOMB_R:
		var n := (q - near).normalized()
		return out * n.x + Vector3.UP * n.y
	if p.y < EAVE_Y:
		return Vector3.DOWN if d < ROOF_R and EAVE_Y - p.y < SiegeSim.BOMB_R else Vector3.ZERO
	var slope := Vector2(ROOF_TOP_Y - EAVE_Y, ROOF_R).normalized()
	var above := (d - ROOF_R) * slope.x + (p.y - EAVE_Y) * slope.y
	return out * slope.x + Vector3.UP * slope.y if above < SiegeSim.BOMB_R and p.y < ROOF_TOP_Y + SiegeSim.BOMB_R else Vector3.ZERO


func catapult_box(c: Dictionary) -> Array[Vector3]:
	var half := Vector3(CATAPULT_SIZE.x / 2.0, 0.0, CATAPULT_SIZE.z / 2.0)
	return [c.pos - half, c.pos + half + Vector3(0.0, CATAPULT_SIZE.y, 0.0)]


func touching(p: Vector3) -> bool:
	for c: Dictionary in alive():
		var box := catapult_box(c)
		if SiegeSim.box_distance(p, box[0], box[1]) < SiegeSim.BOMB_R:
			return true
	for barrel: Dictionary in barrels:
		var flat := Vector2(p.x - barrel.pos.x, p.z - barrel.pos.z).length()
		if barrel.alive and flat < BARREL_R + SiegeSim.BOMB_R and absf(p.y - barrel.pos.y) < BARREL_H / 2.0 + SiegeSim.BOMB_R:
			return true
	return stone_normal(p) != Vector3.ZERO


# Before the game starts blasts are only for show.
func explode(pos: Vector3) -> void:
	events.append({"kind": "explode", "pos": pos})
	if not started:
		return
	for barrel: Dictionary in barrels:
		if barrel.alive and barrel.pos.distance_to(pos) <= BLAST_R + FUSE_EPS:
			barrel.alive = false
			barrel.boom_in = BARREL_FUSE_S
			score += 10
	for c: Dictionary in alive():
		damage_catapult(c, pos)
	crumble_wall(pos)


func damage_catapult(c: Dictionary, pos: Vector3) -> void:
	var box := catapult_box(c)
	if SiegeSim.box_distance(pos, box[0], box[1]) > BLAST_R + FUSE_EPS:
		return
	c.hp -= 1
	if c.hp > 0:
		return
	score += 50
	kills += 1
	c.respawn_in = RESPAWN_S
	events.append({"kind": "catapult_dead", "cat": c.id})


# One segment per blast near the player, the one nearest the blast, whatever the blast radius reaches. Down in the
# ditch the rampart takes it.
func crumble_wall(pos: Vector3) -> void:
	if Vector2(pos.x - player.x, pos.z - player.z).length() >= WALL_RANGE or pos.y < -WALL_RANGE:
		return
	var best := -1
	for i in WALL_SEGMENTS:
		if wall[i] and (best < 0 or absf(segment_x(i) - pos.x) < absf(segment_x(best) - pos.x)):
			best = i
	if best < 0:
		return
	wall[best] = false
	events.append({"kind": "wall", "index": best})


static func arr(v: Vector3) -> Array:
	return [snappedf(v.x, 0.001), snappedf(v.y, 0.001), snappedf(v.z, 0.001)]


func state() -> Dictionary:
	return {
		"field_y": field_y, "started": started, "score": score, "hits": hits, "kills": kills, "over": over(), "time": snappedf(time, 0.1),
		"wall": wall, "wall_alive": wall_alive(),
		"catapults": catapults.map(func(c: Dictionary) -> Dictionary: return {
			"id": c.id, "pos": arr(c.pos), "hp": c.hp, "respawn_in": maxf(c.respawn_in, 0.0) if c.hp <= 0 else 0.0}),
		"barrels": barrels.map(func(b: Dictionary) -> Dictionary: return {"pos": arr(b.pos), "alive": b.alive}),
		"bombs": bombs.map(func(b: Dictionary) -> Dictionary: return {
			"id": b.id, "pos": arr(b.pos), "vel": arr(b.vel), "armed": b.armed, "landed": b.landed,
			"fuse_left": snappedf(b.fuse - b.age, 0.01) if not b.armed else null}),
	}
