class_name WeaveDodger
extends RefCounted
# A head that dodges a level the way a quick player would: it learns of a bullet REACTION_S after it is fired and of
# an obstacle REACTION_S after it shows, and plans through the next few threats it knows of on a grid of head
# offsets from the stance, moving in straight lines at SPEED. The puppet's cues and the tests use it.

const CELL := 0.05
const REACH := 0.45
const DUCK := 0.55
const MARGIN := 0.04
const SPEED := 1.2
const REACTION_S := 0.3
# Plans through the threats it knows of that arrive within this long, by time not count: at 150 bpm four threats
# can come within a second, too short to reach a wall's far side.
const LOOKAHEAD_S := 2.0
# In place this long before a bullet's beat and held this long after: a slanted bullet is still beside the head just
# after it. Bars and walls pass the head in a frame, so they need only a frame either side.
const EARLY_S := 0.1
const HOLD_S := 0.12
const FRAME_S := 0.02
const SAME_S := 0.02
# Cost per metre from the stance, so the head comes back to standing between dodges.
const CENTRE_COST := 0.3

var threats: Array = []
var cells := PackedVector2Array()
var pos := Vector2.ZERO
var goal := Vector2.ZERO
var last_t := 0.0
var known := -1
var replan_at := INF


# reach and duck: how far the head may lean from the stance and duck below it.
func _init(events: Array, beat_s: float, reach := REACH, duck := DUCK) -> void:
	for e: Dictionary in events:
		for s: Dictionary in e.get("shots", []):
			threats.append({"at": float(s.at), "known": float(s.t) + REACTION_S, "kind": "bullet",
					"from": WeaveSim.bullet_from(e), "to": WeaveSim.bullet_to(s)})
		if e.kind in WeaveWorld.OBSTACLES:
			threats.append(e.merged({"at": float(e.t), "known": e.t - WeaveWorld.OBSTACLE_BEATS * beat_s + REACTION_S}))
	threats.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.at < b.at)
	for i in range(-floori(reach / CELL + 1e-6), floori(reach / CELL + 1e-6) + 1):
		for j in range(-floori(duck / CELL + 1e-6), 1):
			cells.append(Vector2(i * CELL, j * CELL))


static func hits(th: Dictionary, head: Vector2) -> bool:
	if th.kind == "bullet":
		return WeaveSim.line_dist(th.from, th.to, head) < WeaveSim.HEAD_R + WeaveSim.BULLET_R + MARGIN
	return WeaveSim.obstacle_hits(th, head, MARGIN)


# The head's offset from the stance at song time t; call with t increasing.
func head(t: float) -> Vector3:
	var seen := threats.filter(func(th: Dictionary) -> bool: return th.known <= t).size()
	if seen != known or t >= replan_at:
		known = seen
		goal = plan(t)
	pos = pos.move_toward(goal, SPEED * maxf(t - last_t, 0.0))
	last_t = t
	return Vector3(pos.x, pos.y, 0.0)


# Where to go next: the first step of the cheapest path through the threats within LOOKAHEAD_S it knows of.
func plan(t: float) -> Vector2:
	var groups: Array = []
	var beyond := INF
	for th in threats:
		if th.known > t or th.at + HOLD_S <= t:
			continue
		if not groups.is_empty() and th.at - groups.back()[0].at < SAME_S:
			groups.back().append(th)
		elif groups.is_empty() or th.at < t + LOOKAHEAD_S:
			groups.append([th])
		else:
			beyond = minf(beyond, th.at - LOOKAHEAD_S)
	if groups.is_empty():
		replan_at = INF
		return Vector2.ZERO
	replan_at = minf(groups[0][0].at + HOLD_S, beyond)
	var layer: Array = [{"p": pos, "cost": 0.0, "first": null}]
	var before := t
	for g: Array in groups:
		var bullet := g.any(func(th: Dictionary) -> bool: return th.kind == "bullet")
		var budget := SPEED * maxf(g[0].at - (EARLY_S if bullet else FRAME_S) - before, 0.0)
		before = g[0].at + (HOLD_S if bullet else FRAME_S)
		var next: Array = []
		for c in cells:
			if g.any(func(th: Dictionary) -> bool: return hits(th, c)):
				continue
			var best := {}
			for l: Dictionary in layer:
				var d: float = l.p.distance_to(c)
				var cost: float = l.cost + d + CENTRE_COST * c.length()
				if d <= budget + 1e-6 and (best.is_empty() or cost < best.cost):
					best = {"p": c, "cost": cost, "first": c if l.first == null else l.first}
			if not best.is_empty():
				next.append(best)
		if next.is_empty():
			break
		layer = next
	var best: Dictionary = layer.reduce(func(a: Dictionary, b: Dictionary) -> Dictionary: return a if a.cost <= b.cost else b)
	return best.first if best.first != null else pos
