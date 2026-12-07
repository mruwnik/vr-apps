class_name PaddleSession
extends RefCounted

# One outing: the boat on a course, the meter, and the mode's goal. Free: `laps` of the lake, or down the river to its
# finish.
# Intervals: hard and easy blocks with target split and rate, from the first stroke. Race: one lap of the lake or the
# river to its finish, against a ghost of your best run (user://paddle_ghost_<course>_<boat>.json). The clock starts
# at the first stroke; the outing ends at the river's finish, a race's lap or the last interval, with a summary.
# The hands arrive in the play space's own frame (stage); `seat` takes that frame into the boat's.

const EYE := Vector3(0.0, 0.8, 0.05)
const GHOST_EVERY_S := 0.1
const MODES := ["free", "intervals", "race the ghost"]

var boat := PaddleBoat.new()
var course := PaddleCourse.new()
var meter := PaddleMeter.new()
var mode := "free"
var laps := 3
var seat := Transform3D.IDENTITY
var eye := EYE
# Intervals: [{kind, seconds, split, rate, [on_target]}]; block is the current one, -1 before the first stroke, size()
# when done.
var plan: Array = []
var block := -1
var block_left := 0.0
var block_from_m := 0.0
# meter.water_m when the clock started.
var from_m := 0.0
var clock := 0.0
var running := false
# The run finished (race): strokes after it don't start another.
var over := false
var ghost: Array = []
var best := INF
var run: Array = []
var since_sample := 0.0
var result := ""


func _init() -> void:
	sit(Transform3D(Basis.IDENTITY, Vector3(0.0, 1.2, 0.0)))


# The head's current pose (stage) becomes the paddler's seated eye: the floor follows, so seated or standing both work.
func sit(head: Transform3D) -> void:
	var fwd := -head.basis.z
	var turn := Basis(Vector3.UP, -atan2(-fwd.x, -fwd.z))
	seat = Transform3D(turn, eye - turn * head.origin)


func start(course_kind: String, session_mode: String, boat_kind := "kayak", current := 0.8, intervals := {}, free_laps := 3) -> void:
	mode = session_mode
	laps = free_laps
	course = PaddleCourse.new(course_kind, current)
	var travel := boat.travel
	var paddle_m: float = boat.paddle_m if boat.kind == boat_kind else PaddleBoat.PRESETS[boat_kind].paddle_m
	boat = PaddleBoat.new(boat_kind)
	boat.travel = travel
	boat.paddle_m = paddle_m
	var at := course.start_pose()
	boat.pos = at.pos
	boat.yaw = at.yaw
	meter.reset()
	plan = intervals_plan(intervals) if mode == "intervals" else []
	block = -1
	clock = 0.0
	running = false
	over = false
	run.clear()
	result = ""
	load_ghost()


static func intervals_plan(o: Dictionary) -> Array:
	var out := []
	for i in o.get("count", 8):
		out.append({"kind": "hard", "seconds": o.get("hard_s", 60.0), "split": o.get("hard_split", 150.0), "rate": o.get("hard_rate", 70.0)})
		out.append({"kind": "easy", "seconds": o.get("easy_s", 60.0), "split": o.get("easy_split", 210.0), "rate": o.get("easy_rate", 50.0)})
	return out


func hands_in_boat(left: Transform3D, right: Transform3D) -> Array:
	return [seat * left.origin, seat * right.origin]


# The paddle follows the hands while the boat waits (before the start, after the end).
func hold(left: Transform3D, right: Transform3D) -> void:
	var h := hands_in_boat(left, right)
	boat.step(0.0, h[0], h[1])


# One physics tick with the tracked poses (stage frame); returns what happened: "bump", "buoy", "lap", or "finish"
# when the outing ended (result has the summary).
func tick(dt: float, left: Transform3D, right: Transform3D) -> String:
	var h := hands_in_boat(left, right)
	boat.stream = course.flow(boat.pos)
	boat.omega += course.churn(boat.pos, clock) * dt
	boat.step(dt, h[0], h[1])
	var bumped := course.collide(boat)
	var strokes := meter.strokes
	meter.update(dt, boat)
	if not running and not over and meter.strokes > strokes:
		running = true
		block = 0
		block_left = plan[0].seconds if not plan.is_empty() else 0.0
		block_from_m = meter.water_m
		from_m = meter.water_m
	var event := course.advance(boat)
	if running:
		clock += dt
		record(dt)
		if step_plan(dt):
			event = "finish"
	if event == "lap" and (mode == "race the ghost" or (mode == "free" and course.laps >= laps)):
		event = "finish"
	if event == "finish":
		if not running:
			return ""
		finish()
	return "bump" if bumped and event == "" else event


# True when the last interval ended.
func step_plan(dt: float) -> bool:
	if plan.is_empty() or block >= plan.size():
		return false
	block_left -= dt
	if block_left > 0.0:
		return false
	var b: Dictionary = plan[block]
	b.on_target = b.seconds / maxf(meter.water_m - block_from_m, 0.1) * 500.0 <= b.split
	block_from_m = meter.water_m
	block += 1
	if block < plan.size():
		block_left += plan[block].seconds
	return block >= plan.size()


func target() -> Dictionary:
	return plan[block] if block >= 0 and block < plan.size() else {}


func record(dt: float) -> void:
	since_sample += dt
	if since_sample < GHOST_EVERY_S:
		return
	since_sample = 0.0
	run.append([snappedf(clock, 0.01), snappedf(boat.pos.x, 0.01), snappedf(boat.pos.z, 0.01), snappedf(boat.yaw, 0.001)])


# Ends the outing: saves a race's ghost if it was the best, and sums it up in `result`.
func finish() -> void:
	running = false
	over = true
	var lines := [("INTERVALS DONE  %s" if mode == "intervals" else "FINISH  %s") % PaddleMeter.clock(clock), summary()]
	if mode == "race the ghost":
		lines.append(race_verdict())
	result = "\n".join(lines)


func summary() -> String:
	var paddled := meter.water_m - from_m
	var avg := clock / paddled * 500.0 if paddled > 1.0 else INF
	var lines := ["%.2f km   %d strokes" % [meter.distance_m / 1000.0, meter.strokes], "avg %s /500m through the water" % PaddleMeter.clock(avg)]
	if not plan.is_empty():
		var on := func(kind: String) -> String:
			var of := plan.filter(func(b: Dictionary) -> bool: return b.kind == kind)
			return "%s %d/%d" % [kind, of.filter(func(b: Dictionary) -> bool: return b.get("on_target", false)).size(), of.size()]
		lines.append("on target: %s   %s" % [on.call("hard"), on.call("easy")])
	return "\n".join(lines)


func race_verdict() -> String:
	var was := best
	if clock >= best:
		return "%.1f s behind your ghost" % (clock - best)
	best = clock
	ghost = run.duplicate()
	var f := FileAccess.open(ghost_path(), FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({"seconds": clock, "samples": ghost}))
	return "first run: saved as your ghost" if was == INF else "new best by %.1f s: saved as your ghost" % (was - clock)


func ghost_path() -> String:
	return "user://paddle_ghost_%s_%s.json" % [course.kind, boat.kind]


func load_ghost() -> void:
	ghost = []
	best = INF
	if mode != "race the ghost" or not FileAccess.file_exists(ghost_path()):
		return
	var saved: Variant = JSON.parse_string(FileAccess.get_file_as_string(ghost_path()))
	if saved is Dictionary and saved.get("samples") is Array:
		ghost = saved.samples
		best = saved.get("seconds", INF)


# The ghost boat's {pos, yaw} at the run's clock, or {} without one.
func ghost_pose() -> Dictionary:
	if ghost.is_empty():
		return {}
	var i := 0
	while i < ghost.size() - 2 and ghost[i + 1][0] <= clock:
		i += 1
	var a: Array = ghost[i]
	var b: Array = ghost[mini(i + 1, ghost.size() - 1)]
	var f := clampf((clock - a[0]) / (b[0] - a[0]), 0.0, 1.0) if b[0] > a[0] else 0.0
	return {"pos": Vector3(lerpf(a[1], b[1], f), 0.0, lerpf(a[2], b[2], f)), "yaw": lerp_angle(a[3], b[3], f)}


# Roughly how many seconds ahead (+) of the ghost: the gap along the bow at your speed.
func ghost_gap() -> float:
	if ghost.is_empty() or not running:
		return NAN
	return (boat.pos - ghost_pose().pos).dot(boat.forward()) / maxf(boat.forward_speed(), 0.5)
