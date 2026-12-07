class_name SwimCues

# The strokes as hand paths, for the lesson's ghost arms and the puppet. Positions are of the palm (the point the
# paddle physics uses), from the shoulders' centre in the body frame (x right, y up, -z ahead); the water surface is
# y = 0. Standing, crawl and butterfly are a windmill: each straight arm circles the shoulder, pulling from ahead down
# past the hip under the water and coming back over the top through the air, palm facing its motion while it
# pulls. Breaststroke stays under water: hands sweep out and back from in front, come in under the chest, then slide
# forward together, palms facing each other, and glide.

const PERIOD := {"crawl": 1.5, "breast": 1.8, "fly": 1.6}
const PULL_SHARE := {"crawl": 0.55, "breast": 0.4, "fly": 0.55}
const PHASE := {"crawl": 0.5, "breast": 0.0, "fly": 0.0}
const RADIUS := 0.55
const SHOULDER_X := 0.2
const BREAST_Y := -0.15
const BREAST := [Vector3(0.1, 0.0, -0.6), Vector3(0.45, 0.0, -0.35), Vector3(0.12, 0.0, -0.1)]
const SLIDE_SHARE := 0.4
const LEAD_S := 0.08
const REEF_DIVE_M := 6.0


# A hand frame whose paddle normal (SwimSim.normal_of) points along `palm`.
static func facing(palm: Vector3, paddle := "palm") -> Basis:
	var n := palm.normalized()
	var up := Vector3.UP if absf(n.y) < 0.9 else Vector3.BACK
	var z := n.cross(up).normalized()
	var b := Basis(n, z.cross(n), z)
	return b if paddle != "flat" else Basis(z, n, z.cross(n))


# The palm's place and facing at `t` s into a stroke of `kind`, body frame from the shoulders.
static func hand(kind: String, side: String, t: float) -> Dictionary:
	var phase := fposmod(t / PERIOD[kind] + (PHASE[kind] if side == "left" else 0.0), 1.0)
	var s: float = PULL_SHARE[kind]
	var mirror := Vector3(-1.0 if side == "left" else 1.0, 1.0, 1.0)
	if kind == "breast":
		return breast(phase, s, mirror)
	# alpha from straight up, turning forward: 90 deg ahead at the surface, 180 down, 270 behind.
	var alpha := PI / 2 + (PI * phase / s if phase < s else PI + PI * (phase - s) / (1.0 - s))
	var at := Vector3(SHOULDER_X, RADIUS * cos(alpha), -RADIUS * sin(alpha)) * mirror
	return {"at": at, "palm": Vector3(0.0, -sin(alpha), -cos(alpha))}


static func breast(phase: float, s: float, mirror: Vector3) -> Dictionary:
	var p: Array = BREAST.map(func(v: Vector3) -> Vector3: return (v + Vector3(0.0, BREAST_Y, 0.0)) * mirror)
	if phase < s:
		var k := phase / s * 2.0
		var a: Vector3 = p[0] if k < 1.0 else p[1]
		var b: Vector3 = p[1] if k < 1.0 else p[2]
		return {"at": a.lerp(b, fmod(k, 1.0)), "palm": b - a}
	var slide := minf((phase - s) / (1.0 - s) / SLIDE_SHARE, 1.0)
	return {"at": p[2].lerp(p[0], slide), "palm": Vector3(mirror.x, 0.0, 0.0)}


# The hand's pose in the room for a palm pose `h` of the swimmer `sim` (anchor, facing), shifted by `offset`.
static func room_pose(sim: SwimSim, h: Dictionary, offset := Vector3.ZERO) -> Transform3D:
	var turn := Basis(Vector3.UP, sim.face_yaw)
	var b := turn * facing(h.palm, sim.paddle)
	return Transform3D(b, sim.anchor + turn * h.at + offset - b * Hands.PALM_OFFSET)


# Exact kinematics, no puppet: `seconds` of `kind` at tick `dt`, the head still over the anchor.
static func swim(sim: SwimSim, kind: String, seconds: float, dt: float, offset := Vector3.ZERO) -> void:
	var head := Transform3D(Basis(Vector3.UP, sim.face_yaw), sim.anchor + Vector3.UP * sim.shoulder_drop)
	for i in int(round(seconds / dt)):
		var t := i * dt
		sim.step(dt, head, room_pose(sim, hand(kind, "left", t), offset), room_pose(sim, hand(kind, "right", t), offset), false)


# The puppet's hands chase the stroke's path a little ahead of now.
static func drive(p: Puppet, sim: SwimSim, kind: String) -> void:
	for side in ["left", "right"]:
		p.move_hand(side, room_pose(sim, hand(kind, side, p.time + LEAD_S)), p.time + LEAD_S)


# The app's puppet: takes the lesson (presses on through the intro, dives with a grip held looking down), else
# starts a swim and swims `app.puppet_stroke`; on the reef it turns its head toward the nearest thing not yet found and dives
# when over it.
static func run(p: Puppet, app: Node) -> void:
	var sim: SwimSim = app.sim
	if not p.memo.has("started"):
		p.memo.started = true
		app.restart(Transform3D(Basis.IDENTITY, p.home))
	var lesson: SwimLesson = app.lesson
	var id: String = lesson.current().get("id", "")
	var kind: String = lesson.ghost() if lesson.ghost() != "" else app.puppet_stroke
	# Outside the lesson, start a swim with both triggers held (GameFlow), once each time it isn't playing.
	if app.flow.state != "playing" and not p.memo.has("starting"):
		p.memo.starting = true
		for side in ["left", "right"]:
			p.press(side, "trigger_click", p.time + 1.0, 1.0)
	if app.flow.state == "playing":
		p.memo.erase("starting")
	var pitch := 0.0
	var yaw := 0.0
	match id:
		"water":
			if not p.memo.has("go"):
				p.memo.go = true
				p.press("right", "trigger_click", p.time + 1.0, 0.2)
		"dive":
			kind = "breast"
			pitch = -0.5
			p.press("right", "grab_click", p.time, 0.1)
		"surface":
			kind = "breast"
	if id == "" and app.place_name == "reef":
		var goal := reef_goal(sim, app.reef)
		yaw = goal.yaw
		pitch = goal.pitch
		if goal.dive:
			p.press("right", "grab_click", p.time, 0.1)
		if goal.dive or sim.depth() > 0.5:
			kind = "breast"
	p.head.goal_rot = Quaternion.from_euler(Vector3(pitch, yaw, 0.0))
	p.head.arrive = p.time + 0.5
	drive(p, sim, kind)


# Head yaw in the room toward the nearest unfound find; once near, diving, head pitched toward it, breaststroke.
static func reef_goal(sim: SwimSim, reef: SwimReef) -> Dictionary:
	var left := SwimReef.FINDS.filter(func(f: Dictionary) -> bool: return not f.id in reef.found)
	if left.is_empty():
		return {"yaw": 0.0, "pitch": 0.0, "dive": false}
	var b := sim.body.pos
	var near: Dictionary = left.reduce(func(a: Dictionary, f: Dictionary) -> Dictionary:
		return f if Vector2(f.x - b.x, f.z - b.z).length() < Vector2(a.x - b.x, a.z - b.z).length() else a)
	var to := Vector2(near.x - b.x, near.z - b.z)
	var drop := SwimReef.height(near.x, near.z) + 0.5 - b.y
	var close := to.length() < REEF_DIVE_M and drop < 0.0
	return {"yaw": wrapf(atan2(-to.x, -to.y) - sim.room_yaw, -PI, PI), "dive": close,
			"pitch": clampf(atan2(drop, to.length()), -1.2, 0.0) if close else 0.0}
