class_name Room
extends RefCounted

# The room: where the floor, the centre and forward are in the runtime's stage space, plus the play-area boundary and
# obstacles in room space (x, z; y up from the floor). Written by the room app (apps/room), read by every rig, which
# composes stage_from_room into the XR origin. Relative to the stage, so it works on any OpenXR runtime; redo it when the
# runtime's stage moves (a new lighthouse universe, a reset guardian).
# File: {"version": 1, "floor": stage y, "centre": [stage x, stage z], "yaw": radians (room -Z is Basis(UP, yaw) * -Z),
#        "boundary": [[x, z], ...], "obstacles": [{"outline": [[x, z], ...], "top": m}], "source": text}

# Shell of a Vive wand in its raw tracking frame (support points of SteamVR's vr_controller_vive_1_5 model, within
# 8 mm), which every controller's hand frame stands in for (controls.gd).
const WAND_HULL := [Vector3(0.018, 0.006, 0.040), Vector3(0.013, -0.007, 0.165), Vector3(0.000, -0.023, 0.167),
	Vector3(0.010, -0.019, 0.169), Vector3(0.003, -0.014, 0.173), Vector3(-0.014, -0.007, 0.161),
	Vector3(-0.007, -0.019, 0.171), Vector3(-0.013, -0.014, 0.167), Vector3(0.027, -0.008, -0.016),
	Vector3(0.031, -0.042, -0.036), Vector3(0.009, -0.074, -0.039), Vector3(0.057, -0.031, 0.005),
	Vector3(0.057, -0.050, -0.008), Vector3(0.058, -0.038, 0.003), Vector3(-0.002, -0.055, -0.046),
	Vector3(-0.018, -0.071, -0.038), Vector3(-0.020, -0.001, -0.011), Vector3(-0.015, -0.074, -0.037),
	Vector3(-0.058, -0.034, 0.004), Vector3(-0.058, -0.050, -0.006), Vector3(-0.056, -0.051, -0.009),
	Vector3(-0.034, -0.030, -0.030)]


static func path() -> String:
	var override := OS.get_environment("VR_ROOM")
	if override != "":
		return override
	var config := OS.get_environment("XDG_CONFIG_HOME")
	return (config if config != "" else OS.get_environment("HOME") + "/.config") + "/vr/room.json"


static func load_config(file: String) -> Dictionary:
	var json := JSON.new()
	if not FileAccess.file_exists(file) or json.parse(FileAccess.get_file_as_string(file)) != OK:
		return {}
	return json.data if json.data is Dictionary else {}


static func save(file: String, config: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(file).get_base_dir())
	FileAccess.open(file, FileAccess.WRITE).store_string(JSON.stringify(config, "  ", false))


static func stage_from_room(config: Dictionary) -> Transform3D:
	var c: Array = config.get("centre", [0.0, 0.0])
	return Transform3D(Basis(Vector3.UP, config.get("yaw", 0.0)), Vector3(c[0], config.get("floor", 0.0), c[1]))


static func points(raw: Array) -> Array:
	return raw.map(func(p: Array) -> Vector2: return Vector2(p[0], p[1]))


static func boundary(config: Dictionary) -> Array:
	return points(config.get("boundary", []))


static func obstacles(config: Dictionary) -> Array:
	return config.get("obstacles", []).map(func(o: Dictionary) -> Dictionary:
		return {"outline": points(o.outline), "top": o.top})


# A room from stage-space measurements: the floor's height, a forward direction, the boundary and obstacle outlines
# ({"outline", "top": stage y}). The centre is the boundary's centroid, or `centre` without one.
static func from_capture(floor_y: float, forward: Vector3, stage_boundary: Array, stage_obstacles: Array,
		centre := Vector2.ZERO) -> Dictionary:
	var mid := centroid(stage_boundary) if stage_boundary.size() >= 3 else centre
	var config := {"version": 1, "floor": floor_y, "centre": [mid.x, mid.y], "yaw": atan2(-forward.x, -forward.z)}
	var to_room := stage_from_room(config).affine_inverse()
	var flat := func(poly: Array) -> Array:
		return poly.map(func(p: Vector2) -> Array:
			var r := to_room * Vector3(p.x, floor_y, p.y)
			return [r.x, r.z])
	config.boundary = flat.call(stage_boundary) if stage_boundary.size() >= 3 else []
	config.obstacles = stage_obstacles.map(func(o: Dictionary) -> Dictionary:
		return {"outline": flat.call(o.outline), "top": o.top - floor_y})
	return config


static func lowest(hand: Transform3D) -> float:
	return WAND_HULL.map(func(p: Vector3) -> float: return (hand * p).y).min()


static func fit_floor(touches: Array) -> float:
	if touches.is_empty():
		return NAN
	var sorted := touches.duplicate()
	sorted.sort()
	return sorted[sorted.size() / 2]


static func area(poly: Array) -> float:
	var twice := 0.0
	for i in poly.size():
		var a: Vector2 = poly[i]
		twice += a.cross(poly[(i + 1) % poly.size()])
	return absf(twice) / 2.0


static func centroid(poly: Array) -> Vector2:
	var twice := 0.0
	var sum := Vector2.ZERO
	for i in poly.size():
		var a: Vector2 = poly[i]
		var b: Vector2 = poly[(i + 1) % poly.size()]
		twice += a.cross(b)
		sum += (a + b) * a.cross(b)
	if absf(twice) < 1e-9:
		return poly.reduce(func(s: Vector2, p: Vector2) -> Vector2: return s + p, Vector2.ZERO) / poly.size()
	return sum / (3.0 * twice)


# Douglas-Peucker on the closed loop, split at the point farthest from the first.
static func simplify(trace: Array, tolerance: float) -> Array:
	if trace.size() < 4:
		return trace.duplicate()
	var far := 0
	for i in trace.size():
		far = i if trace[i].distance_to(trace[0]) > trace[far].distance_to(trace[0]) else far
	var first := reduce_line(trace.slice(0, far + 1), tolerance)
	var second := reduce_line(trace.slice(far) + [trace[0]], tolerance)
	return first.slice(0, -1) + second.slice(0, -1)


static func reduce_line(line: Array, tolerance: float) -> Array:
	var worst := 0.0
	var at := 0
	for i in range(1, line.size() - 1):
		var d: float = line[i].distance_to(Geometry2D.get_closest_point_to_segment(line[i], line[0], line[-1]))
		if d > worst:
			worst = d
			at = i
	if worst <= tolerance:
		return [line[0], line[-1]]
	return reduce_line(line.slice(0, at + 1), tolerance).slice(0, -1) + reduce_line(line.slice(at), tolerance)


static func crosses(poly: Array) -> bool:
	var n := poly.size()
	for i in n:
		for j in range(i + 2, n):
			if i == 0 and j == n - 1:
				continue
			if Geometry2D.segment_intersects_segment(poly[i], poly[(i + 1) % n], poly[j], poly[(j + 1) % n]) != null:
				return true
	return false


# Distance from p to the nearest edge, positive inside.
static func edge_distance(poly: Array, p: Vector2) -> float:
	var nearest := INF
	for i in poly.size():
		nearest = minf(nearest, p.distance_to(Geometry2D.get_closest_point_to_segment(p, poly[i], poly[(i + 1) % poly.size()])))
	return nearest if Geometry2D.is_point_in_polygon(p, PackedVector2Array(poly)) else -nearest


# The XR origin's world transform that puts the room centre at `spawn`, room -Z along its -Z.
static func home(spawn: Transform3D, config: Dictionary) -> Transform3D:
	return spawn * stage_from_room(config).affine_inverse()


# The XR origin's world transform that puts the floor under `head` (stage space) at `at`, the head facing its -Z.
static func recenter(at: Transform3D, config: Dictionary, head: Transform3D) -> Transform3D:
	var room_from_stage := stage_from_room(config).affine_inverse()
	var h := room_from_stage * head
	var fwd := -h.basis.z
	var turn := Basis(Vector3.UP, -atan2(-fwd.x, -fwd.z))
	return at * Transform3D(turn, -(turn * Vector3(h.origin.x, 0, h.origin.z))) * room_from_stage


static func summary(config: Dictionary) -> String:
	if config.is_empty():
		return "no room set up: the runtime's own floor and centre"
	var b := boundary(config)
	return "room: %s, %d obstacles, floor %.2f m, yaw %.0f° (%s)" % [
		"%.1f m² boundary" % area(b) if b.size() >= 3 else "no boundary, run room setup", config.get("obstacles", []).size(),
		config.get("floor", 0.0), rad_to_deg(config.get("yaw", 0.0)), config.get("source", "")]
