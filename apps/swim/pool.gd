class_name SwimPool
extends Node3D

# A 25 m outdoor pool. The swimmer has a lane; reaching a wall (an outstretched arm away) ends the length: the time is
# kept, the room turns half round behind a vignette and the swimmer pushes off back down the lane. Interval sets: reps
# of some lengths, each rep starting on the send-off clock (rep n at n x send-off), resting at the wall in between.

const LENGTH := 25.0
const LANES := 5
const LANE_W := 2.5
const DEPTH := 2.0
const DECK := 0.3
const TOUCH_M := 0.7
const PUSH_MS := 1.0
const KEEP_OFF := 0.45
# name -> [reps, lengths a rep, send-off s]
const SETS := {"free swim": [0, 0, 0], "4 x 1 length on 1:00": [4, 1, 60], "4 x 2 lengths on 2:00": [4, 2, 120],
		"8 x 1 length on 0:45": [8, 1, 45], "3 x 4 lengths on 4:00": [3, 4, 240]}

var lengths := 0
var times: Array[float] = []
var clock := 0.0
# -1: swimming toward the far wall (z = -LENGTH), +1: back toward the start (z = 0).
var toward := -1.0
var lane_x := 0.0
var set_name := "free swim"
var set_clock := 0.0
var rep := 0
var rep_lengths := 0
var rep_times: Array[float] = []
var rep_start := 0.0
var resting := false
var go_at := 0.0


func start(sim: SwimSim) -> void:
	sim.room_yaw = 0.0
	sim.body.pos = Vector3(lane_x, 0.0, -TOUCH_M - 0.3)
	sim.body.vel = Vector3.ZERO
	sim.floor_y = -DEPTH + KEEP_OFF
	toward = -1.0
	lengths = 0
	times.clear()
	clock = 0.0
	set_clock = 0.0
	rep = 0
	rep_lengths = 0
	rep_times.clear()
	rep_start = 0.0
	resting = false


func spec() -> Array:
	return SETS.get(set_name, SETS["free swim"])


func in_set() -> bool:
	return spec()[0] > 0 and rep < spec()[0]


func update(sim: SwimSim, dt: float) -> void:
	clock += dt
	set_clock += dt
	if resting and set_clock >= go_at:
		resting = false
		rep_start = go_at
		clock = 0.0
	var b := sim.body
	var lo := lane_x - LANE_W / 2 + KEEP_OFF
	var hi := lane_x + LANE_W / 2 - KEEP_OFF
	if b.pos.x < lo or b.pos.x > hi:
		b.pos.x = clampf(b.pos.x, lo, hi)
		b.vel.x = 0.0
	b.pos.z = clampf(b.pos.z, -LENGTH + KEEP_OFF, -KEEP_OFF)
	var wall := -LENGTH if toward < 0.0 else 0.0
	if (b.pos.z - wall) * -toward > TOUCH_M:
		return
	toward = -toward
	sim.turn_around(PUSH_MS)
	if resting:
		return
	lengths += 1
	times.append(clock)
	clock = 0.0
	if not in_set():
		return
	rep_lengths += 1
	if rep_lengths < spec()[1]:
		return
	rep_times.append(set_clock - rep_start)
	rep += 1
	rep_lengths = 0
	go_at = maxf(rep * spec()[2], set_clock)
	resting = rep < spec()[0]


static func clock_text(s: float) -> String:
	return "%d:%04.1f" % [int(s) / 60, fmod(s, 60.0)]


func status() -> String:
	var lines := ["length %d  %s" % [lengths + 1, clock_text(clock)]]
	if times.size() > 0:
		lines.append("last %s  best %s" % [clock_text(times[-1]), clock_text(times.min())])
	var n: int = spec()[0]
	if n == 0:
		return "\n".join(lines)
	if rep >= n:
		lines.append("set done: %s" % ", ".join(rep_times.map(clock_text)))
	elif resting:
		lines.append("rep %d/%d in %s" % [rep + 1, n, clock_text(go_at - set_clock)])
	else:
		lines.append("rep %d/%d  length %d/%d" % [rep + 1, n, rep_lengths + 1, spec()[1]])
	return "\n".join(lines)


# --- the look ---

func build() -> void:
	var w := LANES * LANE_W
	var tiles := tile_material()
	box(Vector3(w, 0.1, LENGTH), Vector3(lane_x, -DEPTH - 0.05, -LENGTH / 2), tiles)
	for x in [-w / 2, w / 2]:
		box(Vector3(0.1, DEPTH + DECK, LENGTH), Vector3(lane_x + x, (DECK - DEPTH) / 2, -LENGTH / 2), tiles)
	for z in [0.0, -LENGTH]:
		box(Vector3(w, DEPTH + DECK, 0.1), Vector3(lane_x, (DECK - DEPTH) / 2, z), tiles)
	var deck := plain(Color(0.82, 0.8, 0.74))
	for side in [-1.0, 1.0]:
		box(Vector3(8.0, 0.2, LENGTH + 16.0), Vector3(lane_x + side * (w / 2 + 4.0), DECK - 0.1, -LENGTH / 2), deck)
	for z in [8.0, -LENGTH - 8.0]:
		box(Vector3(w, 0.2, 16.0), Vector3(lane_x, DECK - 0.1, z), deck)
	var line := plain(Color(0.08, 0.15, 0.4))
	for i in LANES:
		var x := lane_x - w / 2 + (i + 0.5) * LANE_W
		box(Vector3(0.25, 0.02, LENGTH - 4.0), Vector3(x, -DEPTH + 0.01, -LENGTH / 2), line)
		for z in [-0.01, -LENGTH + 0.01]:
			box(Vector3(0.25, 1.0, 0.02), Vector3(x, -DEPTH / 2, z), line)
		box(Vector3(1.0, 0.02, 0.25), Vector3(x, -DEPTH + 0.01, -2.0), line)
		box(Vector3(1.0, 0.02, 0.25), Vector3(x, -DEPTH + 0.01, -LENGTH + 2.0), line)
	var rope := [plain(Color(0.9, 0.15, 0.1)), plain(Color(0.95, 0.95, 0.95)), plain(Color(0.1, 0.3, 0.9))]
	for i in range(1, LANES):
		var x := lane_x - w / 2 + i * LANE_W
		for k in int(LENGTH / 0.5):
			var z := -0.25 - k * 0.5
			var near := z > -5.0 or z < -LENGTH + 5.0
			ball(Vector3(x, 0.0, z), rope[0] if near else rope[1 + k % 2])
	# Backstroke flags 5 m from each wall: a marker overhead to judge the wall by.
	for z in [-5.0, -LENGTH + 5.0]:
		box(Vector3(w + 2.0, 0.04, 0.04), Vector3(lane_x, 1.8, z), plain(Color(0.2, 0.2, 0.2)))


func tile_material() -> StandardMaterial3D:
	var img := Image.create(64, 64, false, Image.FORMAT_RGB8)
	img.fill(Color(0.72, 0.88, 0.95))
	for i in 64:
		for j in [0, 1]:
			img.set_pixel(i, j, Color(0.55, 0.7, 0.8))
			img.set_pixel(j, i, Color(0.55, 0.7, 0.8))
	var m := StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(img)
	m.uv1_triplanar = true
	m.uv1_scale = Vector3.ONE * 4.0
	m.roughness = 0.4
	return m


static func plain(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.7
	return m


func box(size: Vector3, at: Vector3, mat: Material) -> void:
	var m := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	b.material = mat
	m.mesh = b
	m.position = at
	add_child(m)


func ball(at: Vector3, mat: Material) -> void:
	var m := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = 0.06
	s.height = 0.12
	s.radial_segments = 8
	s.rings = 4
	s.material = mat
	m.mesh = s
	m.position = at
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(m)
