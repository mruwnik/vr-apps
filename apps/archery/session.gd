class_name ArcherySession
extends RefCounted
# A session: ends of END_ARROWS arrows at one butt, `end_count` ends. The best total is kept per distance and length.

const END_ARROWS := 6

var distance := 70.0
var end_count := 6
var ends: Array = []
var current: Array = []
var started_ms := Time.get_ticks_msec()


func _init(p_distance: float, p_end_count: int) -> void:
	distance = p_distance
	end_count = p_end_count


func add(score: int) -> void:
	if done():
		return
	current.append(score)
	if current.size() == END_ARROWS:
		ends.append(current)
		current = []


func done() -> bool:
	return ends.size() >= end_count


func arrows() -> int:
	return ends.size() * END_ARROWS + current.size()


func total() -> int:
	return (ends + [current]).reduce(func(t: int, e: Array) -> int: return t + sum(e), 0)


static func sum(scores: Array) -> int:
	return scores.reduce(func(t: int, x: int) -> int: return t + x, 0)


func key() -> String:
	return "%d m x %d" % [distance, end_count]


func best(path: String) -> int:
	return Best.of(path, key())


# Saves the total if it is the best for this distance and length; true when it was.
func record(path: String) -> bool:
	return Best.offer(path, key(), total())


func result_lines(best_total: int, new_best: bool) -> String:
	return "%d m: %d   %s\nends %s\n%d arrows" % [distance, total(), "NEW BEST" if new_best else "best %d" % best_total,
			" ".join(ends.map(func(e: Array) -> String: return str(sum(e)))), arrows()]


func minutes() -> float:
	return (Time.get_ticks_msec() - started_ms) / 60000.0
