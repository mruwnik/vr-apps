class_name LullCues

# The headless player (/puppet?on=1): takes the pistol off the table with the right hand, aims at the nearest
# enemy's chest and fires, and leans away from any enemy shot that comes within DODGE_M of the head.
const DODGE_M := 3.0
const LEAN_M := 0.35
const FIRE_EVERY_S := 0.8
const ARM_OUT_M := 0.5


static func run(p: Puppet, app: Node) -> void:
	var w: LullWorld = app.world
	if w.over != "":
		return
	dodge(p, w)
	var m: Dictionary = p.memo
	if w.hands.right.item.is_empty():
		var guns := w.items.filter(func(i: Dictionary) -> bool: return i.state == "rest" and i.def.has("gun"))
		if guns.is_empty():
			return
		var gun: Dictionary = guns[0]
		if m.get("fetch", -1) != gun.id:
			p.move_hand("right", gun.xf * w.hold_of(gun).affine_inverse(), p.time + 0.9)
			m.fetch = gun.id
		elif p.settled("right", 0.03) and p.time > m.get("pressed", -1.0) + 0.5:
			p.press("right", "trigger_click", p.time, 0.15)
			m.pressed = p.time
		return
	var foes := w.alive().filter(func(e: Dictionary) -> bool: return p.noticed("foe%d" % e.id))
	if foes.is_empty():
		return
	var head: Vector3 = w.head.origin
	foes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.pos.distance_to(head) < b.pos.distance_to(head))
	var b: LullBody = foes[0].body
	var aim: Vector3 = b.at("chest") if b.index.has("chest") else b.at(b.def.eyes)
	var shoulder := head + Vector3(0.2, -0.25, 0)
	var dir := (aim - shoulder).normalized()
	var bore := Transform3D(Basis.looking_at(dir, Vector3.UP) * p.aim_jitter(), shoulder + dir * ARM_OUT_M)
	p.move_hand("right", bore * w.hold_of(w.hands.right.item).affine_inverse(), p.time + 0.4)
	if p.settled("right", 0.03) and p.time > m.get("pressed", -1.0) + FIRE_EVERY_S:
		p.press("right", "trigger_click", p.time, 0.1)
		m.pressed = p.time


static func dodge(p: Puppet, w: LullWorld) -> void:
	var head: Vector3 = w.head.origin
	for s in w.projectiles:
		if not s.owner is int or s.pos.distance_to(head) > DODGE_M or s.vel.dot(head - s.pos) <= 0.0 or not p.noticed(s):
			continue
		var side: Vector3 = s.vel.cross(Vector3.UP).normalized()
		var away := side if side.dot(head - s.pos) > 0.0 else -side
		p.move_head(away * LEAN_M, p.time + 0.35)
		return
