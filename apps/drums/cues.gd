class_name DrumsCues
# A steady drummer for the puppet. Each stick plays its strokes (the chart's hand for single hits, both for a big
# hit, alternating through a roll) straight through the face along its normal: wound up half a stroke in front, then
# a minimum-jerk stroke whose middle, its fastest point, is on the face at the note's time. A stroke is as long as
# the time to that hand's strokes before and after it allows. The head squats ahead of low drums.

const ROLL_HZ := 6.0
const STROKE_MAX := 0.3
const STROKE_MIN := 0.08
# Peak acceleration of a minimum-jerk move is this times its length over its duration squared.
const JERK_PEAK := 5.774
# What a stroke may ask of the hand, under the puppet's own limit.
const ACCEL := 50.0
const BIG_SPREAD := 0.08
const SQUAT_M := 0.45
const SQUAT_AHEAD_S := 0.8
const HEAD_MOVE_S := 0.4


# {"left": [stroke], "right": [stroke]}, each {t, drum, across (m from the centre), rim, len (m), dur (s)}.
static func plan(notes: Array) -> Dictionary:
	var out := {"left": [], "right": []}
	for n: Dictionary in notes:
		match n.kind:
			"big":
				out.left.append({"t": n.t, "drum": n.drum, "across": -BIG_SPREAD})
				out.right.append({"t": n.t, "drum": n.drum, "across": BIG_SPREAD})
			"roll":
				var k := 0
				while n.t + k / ROLL_HZ <= n.end:
					out["right" if k % 2 == 0 else "left"].append({"t": n.t + k / ROLL_HZ, "drum": n.drum, "across": 0.0})
					k += 1
			_:
				out["left" if n.hand == "l" else "right"].append({"t": n.t, "drum": n.drum, "across": 0.0, "rim": n.kind == "rim"})
	for side: String in out:
		out[side].sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.t < b.t)
		var list: Array = out[side]
		for i in list.size():
			var s: Dictionary = list[i]
			var gap := minf(s.t - (list[i - 1].t if i > 0 else -INF), (list[i + 1].t if i + 1 < list.size() else INF) - s.t)
			var dur := minf(gap / 2.4, sqrt(JERK_PEAK * STROKE_MAX / ACCEL))
			s.len = clampf(ACCEL * dur * dur / JERK_PEAK, STROKE_MIN, STROKE_MAX)
			s.dur = sqrt(JERK_PEAK * s.len / ACCEL)
	return out


# t: the song time of the puppet's current pose.
static func run(p: Puppet, w: DrumsWorld, t: float) -> void:
	if not p.memo.has("plan"):
		p.memo.plan = plan(w.notes)
		p.memo.next = {"left": 0, "right": 0}
	var squat := false
	for side: String in ["left", "right"]:
		var strokes: Array = p.memo.plan[side]
		var i: int = p.memo.next[side]
		while i < strokes.size() and strokes[i].t + strokes[i].dur / 2.0 < t:
			i += 1
		p.memo.next[side] = i
		if i >= strokes.size():
			continue
		var s: Dictionary = strokes[i]
		var d: Dictionary = w.drums[s.drum]
		squat = squat or (d.pose == "squat" and s.t - t < SQUAT_AHEAD_S)
		var aim := aim_at(d, s)
		var start: float = s.t - s.dur / 2.0
		if t < start:
			p.move_hand(side, hand_at(aim + d.normal * s.len / 2.0, d.normal), p.time + start - t)
		else:
			p.move_hand(side, hand_at(aim - d.normal * s.len / 2.0, d.normal), p.time + start + s.dur - t)
	var scale: float = w.drums.mid.centre.y / DrumsSim.layout.drums.mid.y
	p.move_head(Vector3(0.0, -SQUAT_M * scale if squat else 0.0, 0.0), p.time + HEAD_MOVE_S)


# Where on the drum a stroke lands: across the face for a big hit's two sticks, the rim band's near edge for a rim.
static func aim_at(d: Dictionary, s: Dictionary) -> Vector3:
	var n: Vector3 = d.normal
	var near := (Vector3.DOWN - n * n.dot(Vector3.DOWN)).normalized()
	if s.get("rim", false):
		return d.centre + near * (d.r + float(DrumsSim.layout.rim) / 2.0)
	return d.centre + near.cross(n) * s.across


# The wand pose that puts the stick's tip at `tip`, pointing into the face.
static func hand_at(tip: Vector3, n: Vector3) -> Transform3D:
	var b := Basis.looking_at(-n, Vector3.UP if absf(n.y) < 0.95 else Vector3.BACK)
	return Transform3D(b, tip + n * DrumsSim.STICK_M)
