class_name SwimSession
extends RefCounted

# One swim, from "pull both triggers" to its goal (a time or a distance, or open until you stop it), and the summary
# shown at the end. Distance is the path swum through the water, horizontally.

const GOALS := ["open", "10 min", "20 min", "30 min", "250 m", "500 m", "1000 m"]

var goal := "open"
var clock := 0.0
var distance := 0.0
var strokes := 0


func start(p_goal: String) -> void:
	goal = p_goal
	clock = 0.0
	distance = 0.0
	strokes = 0


func update(dt: float, speed: float) -> void:
	clock += dt
	distance += speed * dt


func target() -> float:
	return float(goal.get_slice(" ", 0)) if goal != "open" else INF


func done() -> bool:
	if goal.ends_with("min"):
		return clock >= target() * 60.0
	return distance >= target()


# How far through the goal, 0..1 (0 for an open swim).
func progress() -> float:
	if goal == "open":
		return 0.0
	return clampf(clock / (target() * 60.0) if goal.ends_with("min") else distance / target(), 0.0, 1.0)


func summary(score: int, times: Array, found: int) -> String:
	var lines := ["SWIM DONE  %s" % SwimPool.clock_text(clock), "%d m  %d strokes  score %d" % [roundi(distance), strokes, score]]
	if times.size() > 0:
		lines.append("%d lengths, best %s" % [times.size(), SwimPool.clock_text(times.min())])
	if found > 0:
		lines.append("found %d of %d" % [found, SwimReef.FINDS.size()])
	return "\n".join(lines)
