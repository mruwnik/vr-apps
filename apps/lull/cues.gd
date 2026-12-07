class_name LullCues

# The headless player (/puppet?on=1), right hand only. Takes the best thing in reach: a gun off the table, else a
# gun out of an enemy's hand, else the weapon that suits the nearest enemy (a melee weapon when it is close, a
# throwable when it is not). Shoots the nearest enemy's chest, swings a held weapon across a close one, throws at a
# far one, and leans away from any enemy shot that comes within DODGE_M of the head.
const DODGE_M := 10.0
const LEAN_M := 0.35
# Slow enough that time stays slow while leaning.
const LEAN_S := 1.4
# Game seconds of a gunner's aim left when the puppet stops moving.
const FIRING_S := 0.4
const FIRE_EVERY_S := 0.8
const ARM_OUT_M := 0.5
# Within this of the shoulder an item can be taken.
const TAKE_M := 1.25
# Swing at an enemy this close (horizontal metres from the head); throw at one further off.
const MELEE_M := 1.5
const SWING_HALF_M := 0.45
const SWING_S := 0.2
const THROW_S := 0.24
# Release this far into the throw: just past the hand's top speed.
const RELEASE_AT := 0.62
# Release speed the aim allows for (hand speed x throw_gain).
const THROW_SPEED := 8.5
const MELEE := ["blade", "club"]
const THROWN := ["spear", "brick"]


static func run(p: Puppet, app: Node) -> void:
	var w: LullWorld = app.world
	if w.over != "":
		p.memo.clear()
		return
	if dodge(p, w):
		return
	var held: Dictionary = w.hands.right.item
	var foe := nearest(p, w)
	if held.is_empty():
		fetch(p, w, foe)
		return
	if p.head.goal != p.home:
		p.move_head(Vector3.ZERO, p.time + 0.8)
	if foe.is_empty():
		return
	if held.def.has("gun"):
		shoot(p, w, foe)
	elif reach_of(w, foe) < MELEE_M:
		swing(p, w, foe)
	elif held.weapon in THROWN or foe.ai.attack == "shoot":
		throw(p, w, foe)


# The nearest enemy, preferring one that nothing unbreakable hides from a shot or throw.
static func nearest(p: Puppet, w: LullWorld) -> Dictionary:
	var foes := w.alive().filter(func(e: Dictionary) -> bool: return p.noticed("foe%d" % e.id))
	var cost := func(e: Dictionary) -> float: return reach_of(w, e) + (0.0 if open_line(w, shoulder(w), chest(e)) else 100.0)
	foes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return cost.call(a) < cost.call(b))
	return foes[0] if not foes.is_empty() else {}


static func open_line(w: LullWorld, a: Vector3, b: Vector3) -> bool:
	return not w.obstacles.any(func(o: Dictionary) -> bool:
		var t := LullGeom.segment_box(a, b, o.xf, o.half)
		return not o.broken and "shots" in o.def.blocks and o.hp == INF and t >= 0.0 and t < 1.0)


static func reach_of(w: LullWorld, e: Dictionary) -> float:
	return Vector2(e.pos.x - w.head.origin.x, e.pos.z - w.head.origin.z).length()


static func chest(e: Dictionary) -> Vector3:
	var b: LullBody = e.body
	return b.at("chest") if b.index.has("chest") else b.at(b.def.eyes)


static func shoulder(w: LullWorld) -> Vector3:
	return w.head.origin + Vector3(0.2, -0.25, 0)


static func fetch(p: Puppet, w: LullWorld, foe: Dictionary) -> void:
	var near := w.items.filter(func(i: Dictionary) -> bool:
		return i.state in ["rest", "stuck", "enemy"] and flat(i.xf.origin - p.home).length() < TAKE_M)
	if near.is_empty():
		return
	var close := not foe.is_empty() and reach_of(w, foe) < MELEE_M + 0.5
	var rank := func(i: Dictionary) -> int:
		if i.def.has("gun"):
			return 1 if close and i.state != "enemy" else 0
		if i.state == "enemy":
			return 3 if close else 9
		return (0 if close else 1) if (i.weapon in MELEE) == close else 2
	near.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return rank.call(a) < rank.call(b))
	var it: Dictionary = near[0]
	if rank.call(it) == 9:
		return
	# Lean toward it, the way a player steps; re-aimed every frame, as an enemy's weapon moves with its hand.
	p.move_head(flat(it.xf.origin - p.home).limit_length(p.lean_m), p.time + 0.6)
	p.move_hand("right", it.xf * w.hold_of(it).affine_inverse(), p.time + 0.5)
	if w.palm("right").distance_to(it.xf * w.hold_of(it).affine_inverse() * LullWorld.PALM) < 0.05 and p.time > p.memo.get("pressed", -1.0) + 0.3:
		p.press("right", "trigger_click", p.time, 0.1)
		p.memo.pressed = p.time


static func flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0, v.z)


static func shoot(p: Puppet, w: LullWorld, foe: Dictionary) -> void:
	var from := shoulder(w)
	var dir := (chest(foe) - from).normalized()
	var bore := Transform3D(Basis.looking_at(dir, Vector3.UP) * p.aim_jitter(), from + dir * ARM_OUT_M)
	p.move_hand("right", bore * w.hold_of(w.hands.right.item).affine_inverse(), p.time + 0.4)
	if p.settled("right", 0.03) and p.time > p.memo.get("pressed", -1.0) + FIRE_EVERY_S and open_line(w, from, chest(foe)):
		p.press("right", "trigger_click", p.time, 0.1)
		p.memo.pressed = p.time


# Wind up to one side, then sweep the weapon across the chest; a spear thrusts straight in.
static func swing(p: Puppet, w: LullWorld, foe: Dictionary) -> void:
	var m := p.memo
	if p.time < m.get("busy_until", 0.0):
		return
	var from := shoulder(w)
	var to: Vector3 = chest(foe) - from
	var flat := Vector3(to.x, 0, to.z).normalized()
	var side := flat.cross(Vector3.UP)
	var look := Basis.looking_at(to.normalized(), Vector3.UP)
	var held: Dictionary = w.hands.right.item
	var mid: Vector3 = from + flat * clampf(Vector2(to.x, to.z).length() - 0.6, 0.2, 0.6) + Vector3(0, to.y, 0) * 0.5
	var start := mid + side * SWING_HALF_M
	var end := mid - side * SWING_HALF_M
	if held.weapon == "spear":
		start = from - flat * 0.25
		end = from + flat * 0.55
	if m.get("phase", "") != "windup":
		m.phase = "windup"
		p.move_hand("right", Transform3D(look, start) * w.hold_of(held).affine_inverse(), p.time + 0.25)
		return
	if not p.settled("right", 0.05):
		p.move_hand("right", Transform3D(look, start) * w.hold_of(held).affine_inverse(), p.time + 0.1)
		return
	p.move_hand("right", Transform3D(look, end) * w.hold_of(held).affine_inverse(), p.time + SWING_S)
	m.phase = ""
	m.busy_until = p.time + SWING_S + 0.1


# Wind back behind the shoulder, then throw along an arc that drops onto the chest; let go just past top speed.
static func throw(p: Puppet, w: LullWorld, foe: Dictionary) -> void:
	var m := p.memo
	if p.time < m.get("busy_until", 0.0):
		return
	var from := shoulder(w)
	var target := chest(foe) + Vector3(0, 0.12, 0)
	var flight := Vector2(target.x - from.x, target.z - from.z).length() / THROW_SPEED
	var aim := (target + Vector3.UP * 0.5 * 9.8 * flight * flight - from).normalized()
	var look := Basis.looking_at(aim, Vector3.UP)
	var held: Dictionary = w.hands.right.item
	var back := from - aim * 0.3 + Vector3(0, 0.1, 0)
	if m.get("phase", "") != "cocked":
		m.phase = "cocked"
		p.move_hand("right", Transform3D(look, back) * w.hold_of(held).affine_inverse(), p.time + 0.35)
		return
	if not p.settled("right", 0.05):
		p.move_hand("right", Transform3D(look, back) * w.hold_of(held).affine_inverse(), p.time + 0.1)
		return
	p.move_hand("right", Transform3D(look, from + aim * 0.75) * w.hold_of(held).affine_inverse(), p.time + THROW_S)
	p.press("right", "grab_click", p.time + THROW_S * RELEASE_AT, 0.1)
	m.phase = ""
	m.busy_until = p.time + THROW_S + 0.3


# A gunner about to fire, or a shot on its way: hold still, so time all but stops; once the shot is noticed, lean
# slowly out of its line. True while holding still or dodging.
static func dodge(p: Puppet, w: LullWorld) -> bool:
	var head: Vector3 = w.head.origin
	var firing := w.alive().any(func(e: Dictionary) -> bool:
		return e.ai.attack == "shoot" and not e.item.is_empty() and e.state == "aim" and e.timer < FIRING_S)
	var incoming := w.projectiles.filter(func(s: Dictionary) -> bool:
		return s.owner is int and s.pos.distance_to(head) < DODGE_M and s.vel.dot(head - s.pos) > 0.0)
	firing = firing or not incoming.is_empty()
	for s in incoming:
		if not p.noticed("shot%d_%d" % [s.owner, roundi((w.time - s.age) * 1000.0)]):
			continue
		var side: Vector3 = s.vel.cross(Vector3.UP).normalized()
		var away := side if side.dot(head - s.pos) > 0.0 else -side
		if not p.memo.has("lean"):
			# Aimed where the head is now: if that is already this side, go to the other.
			var now := p.head.goal - p.home
			p.memo.lean = away * LEAN_M if (away * LEAN_M).distance_to(now) > 0.25 else -away * LEAN_M
			p.move_head(p.memo.lean, p.time + LEAN_S)
			p.memo.phase = ""
		for side_name in ["left", "right"]:
			p.hands[side_name].goal = p.hands[side_name].pos
		return true
	p.memo.erase("lean")
	if firing:
		p.head.goal = p.head.pos
		for side_name in ["left", "right"]:
			p.hands[side_name].goal = p.hands[side_name].pos
	return firing
