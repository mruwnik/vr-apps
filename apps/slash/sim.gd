class_name SlashSim

const CELL_M := 0.6
const COLS := 4
const ROW_Y := [0.9, 1.5, 2.1]
const BOX_HALF := 0.25
const BOMB_HALF := 0.2
const HIT_Z := -0.6
const PASSED_Z := 0.3
const REACH_Z := 2.5
const MIN_TIP_SPEED := 3.0
const MIN_ALONG := 2.0
const MAX_ANGLE_DEG := 60.0
const FULL_SWING_DEG := 100.0
const SWING_WINDOW_S := 0.15
const FIT_FRAMES := 4
const SLAB_M := 0.5
const WALL_TOP := 1.5
const CEILING_FROM := 1.4
const CEILING_TOP := 3.0
const HEAD_R := 0.12
const SUBSTEP_M := 0.03
const MAX_SUBSTEPS := 64
const MAX_SAME_HAND := 3
# Off the stand plane by more than this and the beat visibly lands early or late (15 cm at 6 m/s is 25 ms).
const STAND_TOL_Z := 0.15
const STAND_TOL_X := 0.25
# Arrow directions in the player's view (x right, y up): up, down, left, right, then the diagonals.
const DIRS := [Vector2(0, 1), Vector2(0, -1), Vector2(-1, 0), Vector2(1, 0),
		Vector2(-0.7071068, 0.7071068), Vector2(0.7071068, 0.7071068), Vector2(-0.7071068, -0.7071068), Vector2(0.7071068, -0.7071068)]


static func cell_x(col: int) -> float:
	return (col - (COLS - 1) / 2.0) * CELL_M


static func speed(bpm: float, block_m: float) -> float:
	return block_m * bpm / 60.0


static func note_z(t: float, now: float, spd: float) -> float:
	return HIT_Z - (t - now) * spd


# A slab's front face reaches the head plane (z = 0) at t.
static func slab_front_z(t: float, now: float, spd: float) -> float:
	return -(t - now) * spd


static func slab_x_range(o: Dictionary) -> Vector2:
	return Vector2(cell_x(o.col) - CELL_M / 2.0, cell_x(o.col + o.width - 1) + CELL_M / 2.0)


static func head_in_slab(o: Dictionary, now: float, spd: float, depth: float, wall_top: float, head: Vector3) -> bool:
	var front := slab_front_z(o.t, now, spd)
	if head.z - HEAD_R > front or head.z + HEAD_R < front - depth:
		return false
	var xs := slab_x_range(o)
	if head.x + HEAD_R < xs.x or head.x - HEAD_R > xs.y:
		return false
	var low := 0.0 if o.kind == "wall" else CEILING_FROM
	var high := wall_top if o.kind == "wall" else CEILING_TOP
	return head.y + HEAD_R > low and head.y - HEAD_R < high


# "" when the head is on the stand pad, else which way to step. The player faces -z.
static func stand_hint(head: Vector3, stand_z: float, spd: float) -> String:
	var dz := head.z - stand_z
	var out: Array[String] = []
	if absf(dz) > STAND_TOL_Z:
		out.append("step %s %d cm: blocks reach you %d ms %s" % ["forward" if dz > 0.0 else "back", roundi(absf(dz) * 100.0),
				roundi(absf(dz) / spd * 1000.0), "late" if dz > 0.0 else "early"])
	if absf(head.x) > STAND_TOL_X:
		out.append("step %s %d cm" % ["left" if head.x > 0.0 else "right", roundi(absf(head.x) * 100.0)])
	return ", ".join(out)


static func segment_hits_box(a: Vector3, b: Vector3, center: Vector3, half: float) -> bool:
	var low := center - Vector3.ONE * half
	var high := center + Vector3.ONE * half
	var d := b - a
	var t0 := 0.0
	var t1 := 1.0
	for i in 3:
		if absf(d[i]) < 1e-9:
			if a[i] < low[i] or a[i] > high[i]:
				return false
			continue
		var u := (low[i] - a[i]) / d[i]
		var v := (high[i] - a[i]) / d[i]
		t0 = maxf(t0, minf(u, v))
		t1 = minf(t1, maxf(u, v))
		if t0 > t1:
			return false
	return true


# The blade went from (ring0, tip0) to (ring1, tip1) this frame; walk the quad it swept in steps too
# small to jump a block. Returns how near the box centre the blade came, or -1 for no contact.
static func sweep(ring0: Vector3, tip0: Vector3, ring1: Vector3, tip1: Vector3, center: Vector3, half: float) -> float:
	var moved := maxf(ring0.distance_to(ring1), tip0.distance_to(tip1))
	var n := clampi(ceili(moved / SUBSTEP_M), 1, MAX_SUBSTEPS)
	var best := -1.0
	for i in n + 1:
		var k := float(i) / n
		var a := ring0.lerp(ring1, k)
		var b := tip0.lerp(tip1, k)
		if not segment_hits_box(a, b, center, half):
			continue
		var d := Geometry3D.get_closest_point_to_segment(center, a, b).distance_to(center)
		best = d if best < 0.0 else minf(best, d)
	return best


# Least-squares slope through equally spaced samples.
static func fit_velocity(points: Array[Vector3], dt: float) -> Vector3:
	var n := points.size()
	if n < 2:
		return Vector3.ZERO
	var mean := (n - 1) / 2.0
	var num := Vector3.ZERO
	var den := 0.0
	for i in n:
		num += points[i] * (i - mean)
		den += (i - mean) * (i - mean)
	return num / (den * dt)


static func swing_angle(dirs: Array[Vector3]) -> float:
	if dirs.size() < 2:
		return 0.0
	return rad_to_deg(dirs[0].angle_to(dirs[-1]))


static func swing_factor(deg: float) -> float:
	return clampf(deg / FULL_SWING_DEG, 0.0, 1.0)


static func accuracy(dist: float) -> float:
	return 1.0 - 0.5 * clampf(dist / (BOX_HALF * sqrt(2.0)), 0.0, 1.0)


static func direction_ok(dir: int, vel: Vector3) -> bool:
	if dir < 0:
		return true
	var v := Vector2(vel.x, vel.y)
	var want: Vector2 = DIRS[dir]
	return v.dot(want) > MIN_ALONG and absf(v.angle_to(want)) < deg_to_rad(MAX_ANGLE_DEG)


# "none": not a swing at all, the block carries on. "bad": a swing that hit it wrongly.
static func judge(note: Dictionary, hand: String, vel: Vector3, swing_deg: float, dist: float) -> Dictionary:
	if vel.length() <= MIN_TIP_SPEED:
		return {"kind": "none", "score": 0}
	if note.hand != hand:
		return {"kind": "bad", "why": "wrong colour", "score": 0}
	if not direction_ok(note.dir, vel):
		return {"kind": "bad", "why": "wrong way", "score": 0}
	return {"kind": "cut", "score": roundi(100.0 * swing_factor(swing_deg) * accuracy(dist))}


# Rules the generator keeps and a hand edit can break.
static func map_problems(map: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var beat_s: float = 60.0 / float(map.bpm)
	var notes: Array = map.notes
	for i in notes.size():
		var n: Dictionary = notes[i]
		if not (int(n.col) in range(COLS) and int(n.row) in range(ROW_Y.size()) and n.hand in ["l", "r"] and int(n.dir) in range(-1, DIRS.size())):
			out.append("note %d outside the grid or with a bad hand or direction" % i)
		if i > 0 and n.t < notes[i - 1].t:
			out.append("note %d out of time order" % i)
		for j in range(i + 1, notes.size()):
			if notes[j].t - n.t >= beat_s - 1e-3:
				break
			if notes[j].col == n.col and notes[j].row == n.row:
				out.append("notes %d and %d share a cell within a beat" % [i, j])
	var run := 0
	var last := ""
	for group in same_time_hands(notes):
		run = run + 1 if group == last else 1
		last = group
		if run > MAX_SAME_HAND:
			out.append("run of %d notes in the %s hand" % [run, group])
	return out


# Hands per time step; a double ("lr") never extends a run.
static func same_time_hands(notes: Array) -> Array[String]:
	var out: Array[String] = []
	var i := 0
	while i < notes.size():
		var hands := ""
		var j := i
		while j < notes.size() and absf(notes[j].t - notes[i].t) < 1e-3:
			hands += notes[j].hand
			j += 1
		out.append(hands if hands.length() == 1 else "both%d" % i)
		i = j
	return out
