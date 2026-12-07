extends App

# Paddle a kayak (or a canoe) with the wands as the paddle's grips. The boat is the frame of reference: the play space
# rides in it, level, turning only with the boat's heading. Physics in boat.gd, the outing in session.gd.
# An outing starts with both triggers held (GameFlow) in the posture you'll paddle in: that seats you. Holding menu
# re-seats you at any time.

const DECK_AT := Vector3(0.0, 0.42, -0.85)
const DECK_TILT := -0.9
const CARD_AT := Vector3(0.0, 1.5, -2.2)
const ARROW_AT := Vector3(0.0, 0.25, -2.0)
const READOUT_EVERY_S := 0.1
const CATCH_PULSE := 0.25
const NOTE_S := 4.0
# Head this far above or below the seated eye for this long: offer to re-seat.
const SLUMP_M := 0.25
const SLUMP_S := 2.0
const SAME_SIDE := 6
const OFF_PACE := Color(1.0, 0.45, 0.75)
const ON_PACE := Color(0.5, 1.0, 0.55)
const KAYAK_HOWTO := """HOW TO PADDLE
Hold the wands as the paddle's shaft, a little wider than your shoulders.
Stroke: lower one hand to dip that blade by your feet and pull it back to your hip, turning your torso with it. Then the other side.
Arc on the deck: how far round the blade swept. 80° and more is a long stroke.
Turn: a wide sweep on the outside, or strokes on one side only.
Brake: push the blade forward.
Get into the posture you will paddle in (sit or stand) before you start. Hold menu to re-seat."""
const CANOE_HOWTO := """HOW TO PADDLE A CANOE
One blade, below your lower hand; the upper hand holds the grip on top.
Stroke: dip it by your feet and pull back to your hip, shaft upright.
The canoe turns away from the side you paddle on: switch sides every few strokes to go straight.
Turn: wide sweeps on the outside. Brake: push the blade forward.
Get into the posture you will paddle in (sit or stand) before you start. Hold menu to re-seat."""
const SCHEMA := [
	{"key": "course", "type": "choice", "default": "lake", "options": ["lake", "river"], "label": "course", "group": "outing"},
	{"key": "mode", "type": "choice", "default": "free", "options": PaddleSession.MODES, "label": "mode", "group": "outing"},
	{"key": "boat", "type": "choice", "default": "kayak", "options": ["kayak", "canoe"], "label": "boat", "group": "outing"},
	{"key": "eye_height", "type": "float", "default": 0.8, "min": 0.4, "max": 1.4, "step": 0.05, "label": "seated eye height above water m", "group": "outing"},
	{"key": "paddle_m", "type": "float", "default": 2.15, "min": 1.9, "max": 2.6, "step": 0.05, "label": "kayak paddle length m", "group": "outing"},
	{"key": "intervals", "type": "int", "default": 8, "min": 1, "max": 20, "step": 1, "label": "intervals", "group": "intervals", "tab": "workout"},
	{"key": "hard_s", "type": "int", "default": 60, "min": 10, "max": 600, "step": 5, "label": "hard s", "group": "intervals", "tab": "workout"},
	{"key": "easy_s", "type": "int", "default": 60, "min": 10, "max": 600, "step": 5, "label": "easy s", "group": "intervals", "tab": "workout"},
	{"key": "hard_split", "type": "int", "default": 195, "min": 90, "max": 400, "step": 5, "label": "hard target split s/500 m", "group": "targets", "tab": "workout"},
	{"key": "easy_split", "type": "int", "default": 255, "min": 90, "max": 600, "step": 5, "label": "easy target split s/500 m", "group": "targets", "tab": "workout"},
	{"key": "hard_rate", "type": "int", "default": 80, "min": 20, "max": 140, "step": 1, "label": "hard target strokes/min", "group": "targets", "tab": "workout"},
	{"key": "easy_rate", "type": "int", "default": 55, "min": 20, "max": 140, "step": 1, "label": "easy target strokes/min", "group": "targets", "tab": "workout"},
	{"key": "vignette", "type": "float", "default": 0.6, "min": 0.0, "max": 1.0, "step": 0.1, "label": "vignette in turns and bumps", "group": "comfort", "tab": "comfort"},
	{"key": "travel", "type": "float", "default": 1.0, "min": 0.25, "max": 1.0, "step": 0.05, "label": "world speed (shown speeds stay real)", "group": "comfort", "tab": "comfort"},
	{"key": "current", "type": "float", "default": 0.8, "min": 0.0, "max": 2.0, "step": 0.1, "label": "river current m/s", "group": "water", "tab": "comfort"},
]

var session := PaddleSession.new()
var scenery := PaddleScenery.new()
var view := PaddleBoatView.new()
var ghost := Node3D.new()
var deck := Label3D.new()
var target_label := Label3D.new()
var card := Label3D.new()
var plate := MeshInstance3D.new()
var arrow := MeshInstance3D.new()
var comfort := PaddleComfort.new()
var flow: GameFlow
var since_readout := 0.0
var built := ""
var last_stroke := {}
var note := ""
var note_left := 0.0
var slumped_s := 0.0
var same_side := 0
var last_side := ""
var last_vel := Vector3.ZERO


func _ready() -> void:
	super()
	rig.camera.far = 4000.0
	rig.spectator.far = 4000.0
	add_child(scenery)
	add_child(view)
	add_ghost()
	add_deck()
	rig.camera.add_child(comfort)
	rig.on_home = sit_here
	rig.home_note = "re-seated"
	rig.puppet.room_frame = true
	session.meter.stroke.connect(on_stroke)
	http.route("/paddle", func(_q: Dictionary) -> Dictionary: return paddle_state())
	http.route("/chase", chase, "image/jpeg")
	declare([GameFlow.action(["finish", "re-seat"])] + SCHEMA)
	flow = GameFlow.adopt(self, "start in this posture")
	flow.started.connect(begin)
	flow.stopped.connect(restart)


func apply_settings() -> void:
	var v := settings.values
	comfort.strength = v.vignette
	session.boat.travel = v.travel
	session.eye = Vector3(0.0, v.eye_height, PaddleSession.EYE.z)
	card.text = CANOE_HOWTO if v.boat == "canoe" else KAYAK_HOWTO
	var outing := "%s %s %s %s" % [v.course, v.mode, v.boat, v.current]
	if outing != built or (v.boat == "kayak" and session.boat.paddle_m != v.paddle_m):
		built = outing
		restart()
		if flow and flow.state != "idle":
			flow.stop()


func restart() -> void:
	var v := settings.values
	if v.boat == "kayak":
		session.boat.paddle_m = v.paddle_m
	session.start(v.course, v.mode, v.boat, v.current, {"count": v.intervals, "hard_s": float(v.hard_s), "easy_s": float(v.easy_s),
			"hard_split": float(v.hard_split), "easy_split": float(v.easy_split), "hard_rate": float(v.hard_rate), "easy_rate": float(v.easy_rate)})
	scenery.build(session.course)
	view.build(session.boat)
	ghost.visible = false
	same_side = 0


# Both triggers held: seat the paddler as they are now and put the boat on the start.
func begin() -> void:
	sit_here()
	restart()
	say("go: your first stroke starts the clock")


func act(key: String, value: String) -> void:
	if key == "game" and value == "finish":
		end()
		return
	if key == "game" and value == "re-seat":
		sit_here()
		return
	flow.act(key, value)


func end() -> void:
	if flow.state != "playing":
		return
	if session.running:
		session.finish()
	flow.finish(session.result if session.result != "" else "stopped")


func sit_here() -> void:
	session.sit(rig.camera.transform)
	slumped_s = 0.0
	say("seated: eyes %.2f m above the water" % session.eye.y)


func say(text: String) -> void:
	note = text
	note_left = NOTE_S


func _physics_process(delta: float) -> void:
	if flow.state == "playing":
		paddle(delta)
	else:
		session.hold(palm(rig.left), palm(rig.right))
	var boat := session.boat
	rig.origin.global_transform = boat.transform() * session.seat
	view.transform = boat.transform()
	view.draw(boat)
	scenery.follow(boat.pos)
	scenery.light(session.course.next)
	var g := session.ghost_pose()
	ghost.visible = not g.is_empty() and session.running
	if ghost.visible:
		ghost.transform = Transform3D(Basis(Vector3.UP, g.yaw), g.pos)
	card.visible = flow.state == "idle"
	note_left -= delta
	since_readout += delta
	if since_readout >= READOUT_EVERY_S:
		since_readout = 0.0
		readout()


func paddle(delta: float) -> void:
	var event := session.tick(delta, palm(rig.left), palm(rig.right))
	var boat := session.boat
	var accel := (boat.vel - last_vel).length() / maxf(delta, 1e-6)
	last_vel = boat.vel
	comfort.feel(absf(boat.omega), accel, delta)
	match event:
		"bump":
			for hand in [rig.left, rig.right]:
				rig.pulse(hand, 0.8, 0.15)
		"buoy":
			say("buoy %d rounded" % session.course.next)
		"lap":
			say("lap %d: %s" % [session.course.laps, PaddleMeter.clock(session.clock)])
		"finish":
			for hand in [rig.left, rig.right]:
				rig.pulse(hand, 0.6, 0.4)
			flow.finish(session.result)
	check_seat(delta)


# A head well above or below where it was seated (stood up, slumped): offer a re-seat.
func check_seat(delta: float) -> void:
	var off: float = (session.seat * rig.camera.position).y - session.eye.y
	slumped_s = slumped_s + delta if absf(off) > SLUMP_M else 0.0
	if slumped_s > SLUMP_S:
		say("head %.2f m %s: hold menu to re-seat" % [absf(off), "high" if off > 0.0 else "low"])


# The grip point of a wand: where the palm closes on the shaft.
func palm(hand: XRController3D) -> Transform3D:
	return Transform3D(hand.transform.basis, hand.transform * Hands.PALM_OFFSET)


func on_stroke(s: Dictionary) -> void:
	last_stroke = s
	var i := 0 if s.side == "left" or session.boat.blades.size() == 1 else 1
	view.splash_at(i, session.boat.blades[i].tip, clampf(s.power / 200.0, 0.0, 1.5))
	rig.pulse(rig.left if s.side == "left" else rig.right, CATCH_PULSE, 0.03)
	workout.count("stroke")
	same_side = same_side + 1 if s.side == last_side else 1
	last_side = s.side
	if session.boat.kind == "canoe" and same_side >= SAME_SIDE:
		say("switch sides")


func readout() -> void:
	var m := session.meter
	var lines := ["%s /500m   %2.0f /min   %3.0f W" % [PaddleMeter.clock(m.split()), m.rate(), m.power]]
	var second := "%.2f km   %s   arc %2.0f°" % [m.distance_m / 1000.0, PaddleMeter.clock(session.clock), m.arc_deg]
	var gap := session.ghost_gap()
	if not is_nan(gap):
		second = "%s   ghost %+.1f s" % [PaddleMeter.clock(session.clock), gap]
	lines.append(second)
	lines.append(where())
	if note_left > 0.0:
		lines.append(note)
	deck.text = "\n".join(lines)
	point_arrow()
	var t := session.target()
	target_label.visible = flow.state == "playing" and session.mode == "intervals" and not session.over
	if t.is_empty():
		target_label.text = "first stroke starts interval 1"
		target_label.modulate = Color(1, 1, 1)
		return
	target_label.text = "%s %d/%d  %s left\ntarget %s /500m  %d /min" % [t.kind.to_upper(), session.block / 2 + 1, session.plan.size() / 2,
			PaddleMeter.clock(session.block_left), PaddleMeter.clock(t.split), t.rate]
	target_label.modulate = ON_PACE if m.split() <= t.split else OFF_PACE


func where() -> String:
	var c := session.course
	if c.kind == "river":
		return "river: %d of %d m%s" % [c.progress_m, PaddleCourse.FINISH_S, ("   bumps %d" % c.bumps) if c.bumps > 0 else ""]
	var to: Vector3 = PaddleCourse.LAKE_BUOYS[c.next] - session.boat.pos
	var off := rad_to_deg(wrapf(atan2(-to.x, -to.z) - session.boat.yaw, -PI, PI))
	var side := "ahead" if absf(off) < 10.0 else ("%.0f° %s" % [absf(off), "left" if off > 0.0 else "right"])
	var name := "start line" if c.next == PaddleCourse.LAKE_BUOYS.size() - 1 else "buoy %d" % (c.next + 1)
	return "%s: %d m %s   laps %d" % [name, to.length(), side, c.laps]


# The deck arrow points (level, in the boat) at where to go next.
func point_arrow() -> void:
	var to := session.boat.transform().affine_inverse() * session.course.aim(session.boat.pos)
	arrow.transform = Transform3D(Basis(Vector3.UP, atan2(-to.x, -to.z)) * Basis(Vector3.RIGHT, -PI / 2), ARROW_AT)


func paddle_state() -> Dictionary:
	var m := session.meter
	var b := session.boat
	return {"course": session.course.kind, "mode": session.mode, "boat": b.kind, "game": flow.state if flow else "", "pos": b.pos.round(),
			"heading_deg": snappedf(rad_to_deg(b.yaw), 0.1), "speed": snappedf(b.forward_speed(), 0.01), "ground_speed": snappedf(b.vel.length(), 0.01),
			"split": PaddleMeter.clock(m.split()), "rate": snappedf(m.rate(), 0.1), "power": snappedf(m.power, 1.0), "distance": snappedf(m.distance_m, 0.1),
			"strokes": m.strokes, "arc_deg": snappedf(m.arc_deg, 1.0), "next_buoy": session.course.next, "laps": session.course.laps,
			"river_m": snappedf(session.course.progress_m, 1.0), "bumps": session.course.bumps, "clock": snappedf(session.clock, 0.1),
			"block": session.block, "block_left": snappedf(session.block_left, 0.1), "target": session.target(), "best": session.best if session.best < INF else null,
			"result": session.result, "note": note if note_left > 0.0 else "", "deck": deck.text, "last_stroke": last_stroke,
			"eye_in_boat": (session.seat * rig.camera.position).round(),
			"blades": b.blades.map(func(x: Dictionary) -> float: return snappedf(x.submerged, 0.01))}


func status() -> Dictionary:
	var s := paddle_state()
	return {"game": s.game, "course": s.course, "mode": s.mode, "split": s.split, "rate": s.rate, "power": s.power, "distance": s.distance}


# Headless: a JPEG from d m behind and above the boat, looking along it (turned `around` deg).
func chase(q: Dictionary) -> PackedByteArray:
	var d := float(q.get("d", 4.0))
	var yaw := session.boat.yaw + deg_to_rad(float(q.get("around", 0.0)))
	var at := session.boat.pos + Basis(Vector3.UP, yaw) * Vector3(0.0, 0.35 * d, d)
	return await rig.snapshot(at.x, at.y, at.z, rad_to_deg(yaw), -15.0, Vector2i(int(q.get("w", 0)), int(q.get("h", 0))), q.get("clean", "") == "1")


func add_ghost() -> void:
	var hull := MeshInstance3D.new()
	hull.mesh = PaddleBoatView.hull_mesh(PaddleBoat.PRESETS.kayak)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.8, 0.9, 1.0, 0.35)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hull.material_override = m
	hull.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ghost.add_child(hull)
	ghost.visible = false
	add_child(ghost)


# The readout lies on the foredeck on a dark plate, tilted up toward the eyes; the how-to card stands over the bow.
func add_deck() -> void:
	var tilt := Basis(Vector3.RIGHT, DECK_TILT)
	for l: Label3D in [deck, target_label, card]:
		l.pixel_size = 0.001
		l.font_size = 40
		l.outline_size = 8
		l.outline_modulate = Color(0, 0, 0)
		l.modulate = Color(0.95, 1.0, 0.97)
		l.render_priority = 2
		view.add_child(l)
	deck.transform = Transform3D(tilt, DECK_AT)
	target_label.font_size = 48
	target_label.transform = Transform3D(tilt, DECK_AT + tilt * Vector3(0.0, 0.135, 0.0))
	var quad := QuadMesh.new()
	quad.size = Vector2(0.6, 0.48)
	plate.mesh = quad
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.03, 0.05, 0.07, 0.8)
	dark.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dark.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dark.render_priority = 1
	plate.material_override = dark
	plate.transform = Transform3D(tilt, DECK_AT + tilt * Vector3(0.0, 0.08, -0.005))
	view.add_child(plate)
	card.font_size = 48
	card.pixel_size = 0.0016
	card.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	card.width = 1000.0
	card.transform = Transform3D(Basis.IDENTITY, CARD_AT)
	var back := MeshInstance3D.new()
	var board := QuadMesh.new()
	board.size = Vector2(1.75, 1.25)
	back.mesh = board
	back.material_override = plate.material_override
	back.position = Vector3(0, 0, -0.01)
	card.add_child(back)
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 0.1
	cone.height = 0.35
	arrow.mesh = cone
	var lit := StandardMaterial3D.new()
	lit.albedo_color = Color(1.0, 0.85, 0.2)
	lit.emission_enabled = true
	lit.emission = Color(1.0, 0.7, 0.1)
	arrow.material_override = lit
	view.add_child(arrow)


func puppet_cues(p: Puppet) -> void:
	PaddleCues.run(p, self)
