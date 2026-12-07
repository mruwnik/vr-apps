class_name SwimPool
extends Node3D

# A 25 m outdoor pool. The swimmer has a lane; reaching a wall (an outstretched arm away) ends the length: the time is
# kept, the room turns half round behind a vignette and the swimmer pushes off back down the lane. Interval sets: reps
# of some lengths, each rep starting on the send-off clock (rep n at n x send-off). Between reps the swimmer hangs on
# the wall (held still, the length clock stopped) and pushes off at the send-off, so every length is a whole pool.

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
# Metres along the lane of each length, push-off to touch.
var splits: Array[float] = []
var start_z := 0.0
var hold := Vector3.ZERO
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
	sim.body.pos = Vector3(lane_x, 0.0, -TOUCH_M - 0.05)
	sim.body.vel = Vector3.ZERO
	sim.floor_y = -DEPTH + KEEP_OFF
	toward = -1.0
	lengths = 0
	times.clear()
	splits.clear()
	start_z = sim.body.pos.z
	clock = 0.0
	set_clock = 0.0
	rep = 0
	rep_lengths = 0
	rep_times.clear()
	rep_start = 0.0
	resting = false


# Metres swum along the lane: whole lengths plus the one under way.
func distance(sim: SwimSim) -> float:
	var done: float = splits.reduce(func(a: float, m: float) -> float: return a + m, 0.0)
	return done + (0.0 if resting else absf(sim.body.pos.z - start_z))


func spec() -> Array:
	return SETS.get(set_name, SETS["free swim"])


func in_set() -> bool:
	return spec()[0] > 0 and rep < spec()[0]


func update(sim: SwimSim, dt: float) -> void:
	set_clock += dt
	var b := sim.body
	if resting and set_clock >= go_at:
		resting = false
		rep_start = go_at
		clock = 0.0
		start_z = b.pos.z
		b.vel = b.forward() * PUSH_MS
	if resting:
		b.pos = Vector3(hold.x, b.pos.y, hold.z)
		b.vel = Vector3(0.0, b.vel.y, 0.0)
		return
	clock += dt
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
	lengths += 1
	times.append(clock)
	splits.append(absf(b.pos.z - start_z))
	start_z = b.pos.z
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
	resting = rep < spec()[0] and go_at > set_clock
	hold = b.pos
	if resting:
		b.vel = Vector3.ZERO


static func clock_text(s: float) -> String:
	return "%d:%04.1f" % [int(s) / 60, fmod(s, 60.0)]


# One glanceable line: the length and its clock, or the rest countdown.
func status() -> String:
	var n: int = spec()[0]
	if n > 0 and rep >= n:
		return "set done  " + ", ".join(rep_times.map(clock_text))
	if resting:
		return "REST  rep %d/%d in %s" % [rep + 1, n, clock_text(go_at - set_clock)]
	var line := "length %d  %s" % [lengths + 1, clock_text(clock)]
	if n > 0:
		line += "   rep %d/%d" % [rep + 1, n]
	if times.size() > 0:
		line += "   best %s" % clock_text(times.min())
	return line


# --- the look ---

func build() -> void:
	var w := LANES * LANE_W
	var tiles := tile_material()
	box(Vector3(w, 0.1, LENGTH), Vector3(lane_x, -DEPTH - 0.05, -LENGTH / 2), tiles)
	for x in [-w / 2, w / 2]:
		box(Vector3(0.1, DEPTH + DECK, LENGTH), Vector3(lane_x + x, (DECK - DEPTH) / 2, -LENGTH / 2), tiles)
	for z in [0.0, -LENGTH]:
		box(Vector3(w, DEPTH + DECK, 0.1), Vector3(lane_x, (DECK - DEPTH) / 2, z), tiles)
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
	terrace(w)
	# Backstroke flags 5 m from each wall: a line of pennants overhead, a cue that the wall is near.
	for z in [-5.0, -LENGTH + 5.0]:
		pennants(w + 3.0, z)


# A stone terrace round the pool, lawn beyond, a hedge, trees and a clubhouse at the start end.
func terrace(w: float) -> void:
	var stone := plain(Color(0.78, 0.74, 0.66))
	var margin := 6.0
	var outer := Vector2(w + 2.0 * margin, LENGTH + 2.0 * margin)
	box(Vector3(margin, 0.2, outer.y), Vector3(lane_x - w / 2 - margin / 2, DECK - 0.1, -LENGTH / 2), stone)
	box(Vector3(margin, 0.2, outer.y), Vector3(lane_x + w / 2 + margin / 2, DECK - 0.1, -LENGTH / 2), stone)
	box(Vector3(w, 0.2, margin), Vector3(lane_x, DECK - 0.1, margin / 2), stone)
	box(Vector3(w, 0.2, margin), Vector3(lane_x, DECK - 0.1, -LENGTH - margin / 2), stone)
	# Lawn round the terrace (never over the pool).
	var lawn := plain(Color(0.3, 0.5, 0.22))
	var far := 200.0
	for side in [-1.0, 1.0]:
		box(Vector3(far, 0.1, far * 2.0), Vector3(lane_x + side * (outer.x + far) / 2, DECK - 0.05, -LENGTH / 2), lawn)
		box(Vector3(outer.x, 0.1, far), Vector3(lane_x, DECK - 0.05, -LENGTH / 2 + side * (outer.y + far) / 2), lawn)
	var hedge := plain(Color(0.16, 0.34, 0.14))
	for side in [-1.0, 1.0]:
		box(Vector3(0.8, 1.2, outer.y), Vector3(lane_x + side * (outer.x / 2 + 0.4), DECK + 0.6, -LENGTH / 2), hedge)
	box(Vector3(outer.x, 1.2, 0.8), Vector3(lane_x, DECK + 0.6, -LENGTH - margin - 0.4), hedge)
	box(Vector3(outer.x, 5.0, 8.0), Vector3(lane_x, DECK + 2.5, margin + 4.0), plain(Color(0.92, 0.9, 0.85)))
	box(Vector3(outer.x + 0.6, 0.3, 8.6), Vector3(lane_x, DECK + 5.15, margin + 4.0), plain(Color(0.55, 0.3, 0.25)))
	for k in 6:
		box(Vector3(2.0, 1.6, 0.05), Vector3(lane_x - outer.x / 2 + 2.5 + k * (outer.x - 5.0) / 5.0, DECK + 2.4, margin - 0.02), plain(Color(0.25, 0.35, 0.45)))
	var lounger := plain(Color(0.95, 0.95, 0.92))
	for k in 5:
		box(Vector3(0.7, 0.35, 1.9), Vector3(lane_x + w / 2 + 3.0, DECK + 0.17, -4.0 - k * 4.0), lounger)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	for k in 14:
		var side := -1.0 if k % 2 == 0 else 1.0
		tree(Vector3(lane_x + side * rng.randf_range(outer.x / 2 + 3.0, outer.x / 2 + 14.0), DECK, rng.randf_range(-LENGTH - 15.0, 4.0)), rng)


func tree(at: Vector3, rng: RandomNumberGenerator) -> void:
	var h := rng.randf_range(4.0, 8.0)
	var trunk := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = 0.15
	c.bottom_radius = 0.25
	c.height = h
	c.material = plain(Color(0.4, 0.28, 0.18))
	trunk.mesh = c
	trunk.position = at + Vector3(0.0, h / 2, 0.0)
	add_child(trunk)
	var crown := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = rng.randf_range(1.8, 3.0)
	s.height = s.radius * 1.6
	s.material = plain(Color(0.2, rng.randf_range(0.38, 0.5), 0.16))
	crown.mesh = s
	crown.position = at + Vector3(0.0, h, 0.0)
	add_child(crown)


# A line across the pool at z with triangular pennants in alternating colours.
func pennants(width: float, z: float) -> void:
	box(Vector3(width, 0.015, 0.015), Vector3(lane_x, 1.9, z), plain(Color(0.9, 0.9, 0.9)))
	var colours := [plain(Color(0.9, 0.15, 0.1)), plain(Color(1.0, 0.85, 0.1)), plain(Color(0.1, 0.35, 0.9))]
	for m: StandardMaterial3D in colours:
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	var n := int(width / 0.4)
	for k in n:
		var flag := MeshInstance3D.new()
		var p := PrismMesh.new()
		p.size = Vector3(0.22, 0.3, 0.005)
		p.material = colours[k % colours.size()]
		flag.mesh = p
		flag.rotation.z = PI
		flag.position = Vector3(lane_x - width / 2 + (k + 0.5) * width / n, 1.75, z)
		flag.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(flag)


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
