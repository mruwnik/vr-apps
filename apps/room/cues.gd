class_name RoomCues

# A first-time user doing what the room app shows: two floor touches, the corners of a 3 x 2.4 m space and the first
# corner again, face +X and pull, then change their mind and redo forward with the Forward button, then Done.
# The stage floor is at y 0 (puppet height).
const CORNERS := [Vector2(-1.2, -1.0), Vector2(1.8, -1.0), Vector2(1.8, 1.4), Vector2(-1.2, 1.4), Vector2(-1.15, -0.95)]
const RING_DOWN := Basis(Vector3.RIGHT, -PI / 2)


static func plan() -> Array:
	var steps := [{"do": "touch", "at": Vector2(0, -0.6), "s": 2.0}, {"do": "touch", "at": Vector2(0.3, -0.6), "s": 2.0}]
	for c in CORNERS:
		steps.append({"do": "walk", "to": c, "s": 1.6})
		steps.append({"do": "touch", "at": c, "s": 2.0})
	steps.append({"do": "turn", "yaw": -PI / 2, "s": 1.5})
	steps.append({"do": "click", "s": 1.0})
	steps.append({"do": "wait", "s": 1.0})
	steps.append({"do": "button", "b": "forward", "s": 1.6})
	steps.append({"do": "turn", "yaw": PI, "s": 1.5})
	steps.append({"do": "click", "s": 1.0})
	steps.append({"do": "wait", "s": 1.0})
	steps.append({"do": "button", "b": "done", "s": 2.0})
	return steps


static func run(p: Puppet, app: Node) -> void:
	var steps: Array = p.memo.get_or_add("plan", plan())
	var i: int = p.memo.get("i", -1)
	if i >= 0 and (i >= steps.size() or p.time < p.memo.end):
		return
	i += 1
	p.memo.i = i
	if i >= steps.size():
		return
	var s: Dictionary = steps[i]
	p.memo.end = p.time + s.s
	var rest := p.home + Basis(Quaternion(p.head.goal_rot)) * Vector3(0.2, -0.45, -0.3)
	match s.do:
		"walk":
			var to: Vector2 = s.to
			var from := Vector2(p.home.x, p.home.z)
			var dir := (to - from).normalized() if to.distance_to(from) > 0.01 else Vector2(0, -1)
			var stand := to - dir * 0.4
			p.home = Vector3(stand.x, 1.5, stand.y)
			p.move_head(Vector3.ZERO, p.time + 1.3)
			p.head.goal_rot = Quaternion(Vector3.UP, atan2(-dir.x, -dir.y))
			p.move_hand("right", Transform3D(Basis.IDENTITY, p.home + Vector3(dir.x, -1.2, dir.y) * 0.3 + Vector3(0, 0.75, 0)), p.time + 1.0)
		"touch":
			var at: Vector2 = s.at
			p.move_head(Vector3(0, -0.45, 0), p.time + 0.6)
			p.move_hand("right", Transform3D(RING_DOWN, Vector3(at.x, 0.05, at.y)), p.time + 0.8)
			p.press("right", "trigger_click", p.time + 1.0, 0.2)
		"turn":
			p.move_head(Vector3.ZERO, p.time + 0.5)
			p.head.goal_rot = Quaternion(Vector3.UP, s.yaw)
			# Wand held low and pointing at the floor ahead, not at the buttons.
			p.move_hand("right", Transform3D(Basis(Vector3.UP, s.yaw) * Basis(Vector3.RIGHT, -1.0), p.home + Basis(Vector3.UP, s.yaw) * Vector3(0.25, -0.6, -0.2)), p.time + 0.6)
		"wait":
			p.move_hand("right", Transform3D(Basis(Quaternion(p.head.goal_rot)), rest), p.time + 0.5)
		"click":
			p.press("right", "trigger_click", p.time + 0.3, 0.15)
		"button":
			var target: Vector3 = app.button_position(s.b)
			var from: Vector3 = p.hands.right.pos
			p.move_hand("right", Transform3D(Basis.looking_at(target - from, Vector3.UP), from), p.time + 0.3)
			p.press("right", "trigger_click", p.time + 0.8, 0.15)
