extends App

# Fly as an animal. The rider's arms are the wings (pilot.gd -> wingmap.gd), the flight model (flight.gd) moves the
# bird through the air (air.gd: wind, thermals, ridge lift over terrain.gd), and the play space rides along at the
# bird's eyes. The world runs `time scale` times real time so a fast wingbeat can be made with human arms.

const INSTRUMENTS_AT := Vector3(-0.32, -0.4, -0.7)
const INSTRUMENTS_EVERY_S := 0.1
const STAND_M := 0.35
const LAUNCH_MS := 5.0
const MIDAIR_ABOVE := Vector3(0.0, 150.0, -250.0)
# The easy start: out from the ridge's windward face, high enough to be in its lift, crabbing along it into the wind.
const NEAR_LIFT := {"x": -250.0, "out": 0.9 * SoarTerrain.RIDGE_W, "agl": 100.0, "heading": -1.1}
# A condor can't stop in the air: a touchdown counts as a landing at a run-on speed if it doesn't drop onto the ground.
const LANDING_MS := 13.0
const LANDING_SINK := 2.5
const SETUP_LOG_S := 2.0
# Below the horizon and to the side, clear of the flight path and the tutorial's rings.
const TUTORIAL_AT := Vector3(0.5, -0.32, -1.2)
const SPEEDBAR_ABOVE := 0.2
# During ground school the wing diagram is the teaching aid: big, in the middle below the text.
const DIAGRAM_SCHOOL := {"at": Vector3(0.0, -0.02, -1.2), "scale": 0.2}
const DIAGRAM_AT := Vector3(-0.32, -0.17, -0.7)
const DIAGRAM_SCALE := 0.09
const DIAGRAM_TIP := 1.2
const BUFFET_EVERY_S := 0.09
const NEAR_STALL := 0.03
const VIEWS := ["level horizon", "pitch with the bird", "bank and pitch with the bird"]
const SCHEMA := [
	{"key": "flight", "type": "action", "options": ["calibrate wings", "tutorial", "end set-up or tutorial"], "label": "flight"},
	{"key": "species", "type": "choice", "default": "condor", "options": [], "label": "animal", "group": "flight"},
	{"key": "start", "type": "choice", "default": "glide near lift", "options": ["glide near lift", "ledge", "high glide"], "label": "start", "group": "flight"},
	{"key": "time_auto", "type": "bool", "default": true, "label": "time scale from the wingbeat", "group": "flight"},
	{"key": "time_scale", "type": "float", "default": 0.5, "min": 0.05, "max": 1.0, "step": 0.05, "label": "time scale", "group": "flight"},
	{"key": "assist", "type": "float", "default": 0.5, "min": 0.0, "max": 1.5, "step": 0.1, "label": "stability assist (virtual fin)", "group": "flight"},
	{"key": "hold", "type": "choice", "default": "forward", "options": ["forward", "outward"], "label": "wands point", "group": "arms", "tab": "wings"},
	{"key": "tilt_roll", "type": "float", "default": 0.2, "min": 0.0, "max": 1.5, "step": 0.1, "label": "arm tilt -> roll", "group": "arms", "tab": "wings"},
	{"key": "min_span", "type": "float", "default": 0.35, "min": 0.2, "max": 0.9, "step": 0.05, "label": "folded span share", "group": "arms", "tab": "wings"},
	{"key": "tail_pitch", "type": "float", "default": 0.0, "min": 0.0, "max": 1.5, "step": 0.1, "label": "head pitch -> tail", "group": "head", "tab": "wings"},
	{"key": "tail_yaw", "type": "float", "default": 0.0, "min": 0.0, "max": 1.5, "step": 0.1, "label": "head yaw -> tail twist", "group": "head", "tab": "wings"},
	{"key": "view", "type": "choice", "default": "level horizon", "options": VIEWS, "label": "view", "group": "comfort", "tab": "comfort"},
	{"key": "vignette", "type": "float", "default": 0.6, "min": 0.0, "max": 1.0, "step": 0.1, "label": "vignette in turns", "group": "comfort", "tab": "comfort"},
	{"key": "cockpit", "type": "bool", "default": true, "label": "show beak and wings", "group": "comfort", "tab": "comfort"},
	{"key": "smoothing", "type": "float", "default": 0.08, "min": 0.0, "max": 0.4, "step": 0.02, "label": "arm smoothing s", "group": "comfort", "tab": "comfort"},
	{"key": "view_smoothing", "type": "float", "default": 0.3, "min": 0.0, "max": 1.5, "step": 0.05, "label": "view turn smoothing s", "group": "comfort", "tab": "comfort"},
	{"key": "instruments", "type": "bool", "default": true, "label": "instruments", "group": "aids", "tab": "comfort"},
	{"key": "vario", "type": "bool", "default": true, "label": "vario beeps", "group": "aids", "tab": "comfort"},
	{"key": "buffet", "type": "bool", "default": true, "label": "stall buffet in the wands", "group": "aids", "tab": "comfort"},
	{"key": "wind", "type": "float", "default": 7.0, "min": 0.0, "max": 15.0, "step": 0.5, "label": "wind m/s", "group": "air", "tab": "world"},
	{"key": "wind_from", "type": "float", "default": 0.0, "min": -180.0, "max": 180.0, "step": 5.0, "label": "wind from deg (0 = facing the ledge)", "group": "air", "tab": "world"},
	{"key": "thermals", "type": "int", "default": 8, "min": 0, "max": 24, "step": 1, "label": "thermals", "group": "air", "tab": "world"},
	{"key": "thermal_strength", "type": "float", "default": 2.5, "min": 0.5, "max": 6.0, "step": 0.25, "label": "thermal core m/s", "group": "air", "tab": "world"},
	{"key": "cloudbase", "type": "float", "default": 1500.0, "min": 600.0, "max": 3000.0, "step": 100.0, "label": "cloudbase m", "group": "air", "tab": "world"},
	{"key": "density", "type": "float", "default": 1.225, "min": 0.7, "max": 1.3, "step": 0.025, "label": "air density kg/m3", "group": "air", "tab": "world"},
]

var terrain := SoarTerrain.new()
var air := SoarAir.new(terrain)
var species: SoarSpecies
var flight: SoarFlight
var pilot := SoarPilot.new()
var scenery := SoarScenery.new()
var cockpit := SoarCockpit.new()
var comfort := SoarComfort.new()
var vario := SoarVario.new()
var instruments := Label3D.new()
var warning := Label3D.new()
var lesson := Label3D.new()
var speedbar := SoarSpeedBar.new()
var flight_log := SoarFlightLog.new()
var diagram := SoarCockpit.new()
var calibration := SoarCalibration.new()
var calib_view := SoarCalibView.new()
var tutorial := SoarTutorial.new()
# setup (calibrating the wings), perched, flying, landed, crashed
var phase := "perched"
var grabbing := false
var skipping := false
# An airborne start waits, the bird frozen in its glide, until the rider holds the wings out.
var waiting := false
var down_s := 0.0
# Start and restart: both triggers held while not flying (common/game_flow.gd).
var game: GameFlow
var since_instruments := 0.0
var since_buffet := 0.0
var view_basis := Basis.IDENTITY
var last_vel := Vector3.ZERO
var time_scale := 1.0


func _ready() -> void:
	super()
	rig.camera.far = 40000.0
	rig.spectator.far = 40000.0
	scenery.build(terrain, air)
	add_child(scenery)
	add_child(cockpit)
	rig.camera.add_child(comfort)
	add_child(vario)
	add_instruments()
	rig.origin.add_child(calib_view)
	calib_view.visible = false
	tutorial.app = self
	add_child(tutorial)
	rig.puppet.room_frame = true
	http.route("/flight", func(_q: Dictionary) -> Dictionary: return flight_state())
	http.route("/chase", chase, "image/jpeg")
	var schema := SCHEMA.duplicate(true)
	schema[1].options = SoarSpecies.ids()
	declare([GameFlow.action()] + schema + SoarScenery.settings())
	game = GameFlow.adopt(self, "fly")
	game.started.connect(restart)
	game.stopped.connect(func() -> void: phase = "idle")
	game.start()
	match SoarPilot.opening(pilot.cal.saved, SoarTutorial.finished_before()):
		"setup":
			start_setup()
		"tutorial":
			start_tutorial()


func apply_settings() -> void:
	var v := settings.values
	if species == null or species.data.id != v.species:
		species = SoarSpecies.named(v.species)
		flight = SoarFlight.new(species, air)
		for c in cockpit.get_children() + diagram.get_children():
			c.queue_free()
		cockpit.build(species)
		diagram.build(species, false)
		for c in speedbar.get_children():
			c.queue_free()
		var d: Dictionary = species.data
		speedbar.build(sqrt(2.0 * species.weight() / (1.225 * d.wing_area_m2 * d.cl_max)), SoarTutorial.GREEN_MS)
		diagram.colours.body = Color(0.7, 0.78, 0.9)
		diagram.colours.coverts = Color(0.95, 0.95, 0.9)
	time_scale = species.default_time_scale() if v.time_auto else v.time_scale
	flight.assist = v.assist
	pilot.body = Settings.new(Body.SCHEMA, "user://body.json").values
	pilot.hold = v.hold
	pilot.min_span = v.min_span
	pilot.tilt_roll = v.tilt_roll
	calib_view.body = pilot.body
	pilot.smoothing = v.smoothing
	pilot.tail_pitch_gain = v.tail_pitch
	pilot.tail_yaw_gain = v.tail_yaw
	var from := deg_to_rad(v.wind_from)
	var wind: Vector3 = Vector3(sin(from), 0.0, cos(from)) * v.wind
	if tutorial.running():
		tutorial.saved_wind = wind
	else:
		air.wind = wind
	air.thermal_strength = v.thermal_strength
	air.cloudbase = v.cloudbase
	air.density = v.density
	if air.thermal_count != v.thermals:
		air.thermal_count = v.thermals
		air.reset()
	comfort.strength = v.vignette
	cockpit.visible = v.cockpit
	show_aids(phase != "setup")
	vario.on = v.vario
	scenery.apply(v, rig.environment, $Sun)


func act(key: String, value: String) -> void:
	if game.act(key, value) or key != "flight":
		return
	match value:
		"calibrate wings":
			start_setup()
		"tutorial":
			start_tutorial()
		"end set-up or tutorial":
			if phase == "setup":
				calib_view.visible = false
				show_aids(true)
				restart()
			elif tutorial.running():
				tutorial.end()


func restart() -> void:
	# Every way back into the air (the HUD, the puppet, the tutorial) goes through the shared flow, which calls back.
	if game.state != "playing":
		game.start()
		return
	if not pilot.cal.saved:
		pilot.face(rig.camera.transform)
	if tutorial.running():
		if tutorial.current().id == "land":
			tutorial.advance()
		else:
			place_tutorial()
			tutorial.step -= 1
			tutorial.advance()
			return
	flight.omega = Vector3.ZERO
	match settings.values.get("start", "glide near lift"):
		"ledge":
			flight.basis = Basis.IDENTITY
			flight.pos = perch()
			flight.vel = Vector3.ZERO
			phase = "perched"
		"high glide":
			glide_at(terrain.ledge + MIDAIR_ABOVE, 0.0)
		_:
			var x: float = NEAR_LIFT.x
			var z: float = terrain.crest_z(x) - NEAR_LIFT.out
			glide_at(Vector3(x, terrain.smooth(x, z) + NEAR_LIFT.agl, z), NEAR_LIFT.heading)
	settle_view()


# Airborne at `at`, trimmed in a straight glide with neutral wings, heading `heading` (rad, 0 = -Z).
func glide_at(at: Vector3, heading: float) -> void:
	flight.set_wings(SoarFlight.neutral(), SoarFlight.neutral(), 0.0)
	flight.trim()
	var turn := Basis(Vector3.UP, heading)
	flight.basis = turn * flight.basis
	flight.vel = turn * flight.vel + air.wind
	flight.omega = Vector3.ZERO
	flight.pos = at
	phase = "flying"
	waiting = true
	flight_log.reset()


func settle_view() -> void:
	last_vel = flight.vel
	view_basis = Basis(Vector3.UP, SoarTutorial.heading_of(flight))
	place_view(0.0)


func start_setup() -> void:
	if tutorial.running():
		tutorial.end()
	pilot.face(rig.camera.transform)
	calibration.start()
	skipping = true
	calib_view.visible = true
	show_aids(false)
	phase = "setup"


func show_aids(on: bool) -> void:
	instruments.visible = on and settings.values.instruments
	diagram.visible = instruments.visible
	warning.visible = false
	lesson.visible = on
	speedbar.visible = instruments.visible


func start_tutorial() -> void:
	calib_view.visible = false
	show_aids(true)
	if tutorial.running():
		tutorial.end()
	tutorial.begin()


func place_tutorial() -> void:
	var start := tutorial.start_pose()
	glide_at(start.pos, start.heading)
	settle_view()


func setup_step(delta: float) -> void:
	var grab: bool = rig.pressed(rig.left, "grab_click") or rig.pressed(rig.right, "grab_click")
	if grab and not grabbing:
		calibration.redo()
	grabbing = grab
	var trigger := triggered()
	if trigger and not skipping:
		calibration.skip()
	skipping = trigger
	pilot.calibrate(calibration, rig.camera.transform, rig.left.transform, rig.right.transform, delta)
	calib_view.show_step(calibration, pilot.cal.head, pilot.cal.yaw, delta)
	since_instruments += delta
	if since_instruments > SETUP_LOG_S and not calibration.done():
		since_instruments = 0.0
		print("soar set-up %s: still %s, meters %s, arms %s" % [calibration.current().id, calibration.still,
				JSON.stringify(calibration.meter), JSON.stringify(pilot.measure(rig.camera.transform, rig.left.transform, rig.right.transform))])
	if not calibration.done():
		return
	pilot.adopt(calibration)
	print("soar wings calibrated: %s" % JSON.stringify({"left": pilot.cal.left, "right": pilot.cal.right}))
	calib_view.visible = false
	show_aids(true)
	if SoarPilot.opening(true, SoarTutorial.finished_before()) == "fly":
		restart()
	else:
		start_tutorial()


# At the ledge's lip, facing out over the drop.
func perch() -> Vector3:
	var at := terrain.ledge + Vector3(0.0, 0.0, 1.0 - SoarTerrain.LEDGE_R)
	return Vector3(at.x, terrain.height(at.x, at.z) + STAND_M, at.z)


func launch() -> void:
	if phase != "perched":
		return
	phase = "flying"
	flight_log.reset()
	flight.basis = Basis.IDENTITY
	flight.vel = Vector3(0.0, 1.0, -LAUNCH_MS)


func _physics_process(delta: float) -> void:
	if phase == "setup":
		setup_step(delta)
		place_view(delta)
		return
	var shapes := pilot.read(rig.camera.transform, rig.left.transform, rig.right.transform, delta)
	var dt := delta * time_scale * tutorial.slowed()
	flight.set_wings(shapes.left.duplicate(), shapes.right.duplicate(), dt)
	flight.tail_pitch = pilot.tail.pitch
	flight.tail_twist = pilot.tail.twist
	air.step(dt)
	match phase:
		"perched":
			if pilot.wants_launch() or triggered():
				launch()
		"flying":
			if waiting:
				waiting = not SoarPilot.arms_out(pilot.raw)
				dt = 0.0
			if tutorial.pinned():
				dt = 0.0
			flight.step(dt)
			if dt > 0.0:
				flight_log.record(flight.pos, flight.pos.y - terrain.height(flight.pos.x, flight.pos.z), air, dt)
			touch_down()
		_:
			down_s += delta
	tutorial.step_on(delta)
	tutorial.done_s -= delta
	place_view(delta)
	cockpit.transform = Transform3D(flight.basis, flight.pos)
	cockpit.draw(flight)
	diagram.draw(flight, true)
	scenery.update(dt, rig.camera.global_position)
	feedback(delta)


func triggered() -> bool:
	return rig.pressed(rig.left, "trigger_click") or rig.pressed(rig.right, "trigger_click")


func touch_down() -> void:
	var ground := terrain.height(flight.pos.x, flight.pos.z)
	if flight.pos.y - ground > STAND_M:
		return
	var soft := flight.vel.length() < LANDING_MS and flight.vel.y > -LANDING_SINK
	phase = "landed" if soft else "crashed"
	print("soar %s at %s, %.1f m/s, sink %.1f; %s" % [phase, flight.pos.round(), flight.vel.length(), -flight.vel.y,
			flight_log.summary(phase).replace("\n", " ")])
	flight.pos.y = ground + STAND_M
	flight.vel = Vector3.ZERO
	flight.omega = Vector3.ZERO
	down_s = 0.0
	game.finish(flight_log.summary(phase))


# The room rides at the bird's eyes. The view turns with the bird's heading only, or also its pitch, or fully.
func place_view(delta: float) -> void:
	var d: Dictionary = species.data
	var eye := flight.pos + flight.basis * Vector3(0.0, d.eye_above_m, -d.eye_ahead_m)
	var fwd := -flight.basis.z
	var want := Basis(Vector3.UP, atan2(-fwd.x, -fwd.z))
	match settings.values.get("view", VIEWS[0]):
		"pitch with the bird":
			want = want * Basis(Vector3.RIGHT, asin(clampf(fwd.y, -1.0, 1.0)))
		"bank and pitch with the bird":
			want = flight.basis
	var tau: float = settings.values.get("view_smoothing", 0.3)
	var before := view_basis
	var k := 1.0 if tau <= 0.0 or delta <= 0.0 else 1.0 - exp(-delta / tau)
	view_basis = Basis(view_basis.get_rotation_quaternion().slerp(want.get_rotation_quaternion(), k))
	var place := view_basis * Basis(Vector3.UP, pilot.cal.yaw).inverse()
	rig.origin.global_transform = Transform3D(place, eye - place * pilot.cal.head)
	if delta > 0.0:
		var turn := (before.inverse() * view_basis).get_rotation_quaternion().get_angle() / delta
		var accel := ((flight.vel - last_vel) / (delta * maxf(time_scale, 0.01)) + Vector3(0.0, SoarSpecies.G, 0.0)).length() - SoarSpecies.G
		comfort.feel(turn, absf(accel) * time_scale, delta)
	last_vel = flight.vel


func feedback(delta: float) -> void:
	var t := flight.telemetry
	# Stall warnings only once the bird is free: before take-off it hangs frozen at whatever the arms say.
	var airborne := phase == "flying" and not waiting
	vario.climb = flight.vel.y if airborne else 0.0
	since_buffet += delta
	if settings.values.buffet and airborne and since_buffet > BUFFET_EVERY_S and t.has("left"):
		since_buffet = 0.0
		# A light buzz as a wing nears its stall (about 3 deg before), strong once it has stalled.
		for side in ["left", "right"]:
			if t[side].stall > NEAR_STALL:
				rig.pulse(rig.left if side == "left" else rig.right, clampf(t[side].stall, 0.15, 1.0), 0.04)
	if phase == "flying":
		workout.met_hint(SoarPilot.effort(pilot.raw, workout.motion_met()))
	since_instruments += delta
	if since_instruments < INSTRUMENTS_EVERY_S:
		return
	since_instruments = 0.0
	place_instruments()
	var f := flight_state()
	warning.visible = f.stall > 0.3 and airborne
	var lines := [phase.to_upper() if phase != "flying" else "",
			"airspeed %3.0f km/h" % (f.airspeed * 3.6), "vario %+.1f m/s" % f.climb, "AoA L %+.0f  R %+.0f deg" % [f.aoa_left, f.aoa_right],
			"height %.0f m" % f.agl, "time x%.2f" % time_scale]
	if waiting and phase == "flying":
		lines[0] = "hold your arms out level to fly"
	match phase:
		"perched":
			lines[0] = "spread your wings and lean\nforward (or trigger) to launch"
		"landed", "crashed":
			lines[0] = phase.to_upper()
	instruments.text = "\n".join(lines.filter(func(l: String) -> bool: return l != ""))
	lesson.text = tutorial.text()
	speedbar.visible = instruments.visible and airborne
	speedbar.show_speed(f.airspeed, f.stall > NEAR_STALL)


func flight_state() -> Dictionary:
	var t := flight.telemetry
	var stall := maxf(t.left.stall, t.right.stall) if t.has("left") else 0.0
	return {"state": phase, "airspeed": snappedf(t.get("airspeed", 0.0), 0.1), "climb": snappedf(flight.vel.y, 0.1),
			"aoa_left": snappedf(rad_to_deg(t.left.alpha) if t.has("left") else 0.0, 0.1), "aoa_right": snappedf(rad_to_deg(t.right.alpha) if t.has("right") else 0.0, 0.1),
			"stall": snappedf(stall, 0.01), "agl": snappedf(flight.pos.y - terrain.height(flight.pos.x, flight.pos.z), 1.0),
			"time_scale": snappedf(time_scale, 0.01), "pos": flight.pos.round(), "span": [snappedf(flight.shapes.left.span, 0.01), snappedf(flight.shapes.right.span, 0.01)],
			"twist": [snappedf(rad_to_deg(flight.shapes.left.twist), 0.1), snappedf(rad_to_deg(flight.shapes.right.twist), 0.1)],
			"thermals": air.thermals.size(), "setup": "%s %.2f" % [calibration.current().get("id", "done"), calibration.progress()],
			"lesson": tutorial.current().get("id", ""), "lesson_goal": tutorial.feedback,
			"ring": tutorial.rings[0].global_position.round() if tutorial.rings.size() > 0 else null, "attitude": (flight.basis.get_euler() * 180.0 / PI).round()}


# Headless: a JPEG from d m behind and a little above the bird, looking along its heading (turned `around` deg).
func chase(q: Dictionary) -> PackedByteArray:
	var d := float(q.get("d", 4.0))
	var fwd := -flight.basis.z
	var yaw := atan2(-fwd.x, -fwd.z) + deg_to_rad(float(q.get("around", 0.0)))
	var at := flight.pos + Basis(Vector3.UP, yaw) * Vector3(0.0, 0.25 * d, d)
	return await rig.snapshot(at.x, at.y, at.z, rad_to_deg(yaw), -12.0)


func status() -> Dictionary:
	var f := flight_state()
	return {"state": f.state, "setup": f.setup, "lesson": f.lesson, "airspeed": f.airspeed, "climb": f.climb, "agl": f.agl, "aoa": "%s / %s" % [f.aoa_left, f.aoa_right],
			"stall": f.stall, "time": f.time_scale}.merged(game.status())


func add_instruments() -> void:
	for l: Label3D in [instruments, warning, lesson]:
		l.pixel_size = 0.0011
		l.font_size = 36
		l.outline_size = 12
		l.outline_modulate = Color.BLACK
		l.no_depth_test = true
		l.render_priority = 50
		rig.origin.add_child(l)
		HowToCard.back(l)
	instruments.modulate = Color(0.85, 1.0, 0.85)
	lesson.font_size = 40
	lesson.pixel_size = 0.0014
	warning.text = "STALL"
	warning.font_size = 90
	warning.modulate = Color(1.0, 0.25, 0.2)
	warning.visible = false
	for n: Node3D in [diagram, speedbar]:
		rig.origin.add_child(n)



# Low in front of where the rider faces, tilted up toward the eyes, like a panel.
func place_instruments() -> void:
	var rider := Basis(Vector3.UP, pilot.cal.yaw)
	var head: Vector3 = pilot.cal.head
	var at: Vector3 = head + rider * INSTRUMENTS_AT
	instruments.transform = Transform3D(Basis.looking_at(at - head), at)
	warning.transform = Transform3D(instruments.basis, at + rider * Vector3(0.0, 0.32, 0.0))
	var lesson_at: Vector3 = head + rider * TUTORIAL_AT
	lesson.transform = Transform3D(Basis.looking_at(lesson_at - head), lesson_at)
	speedbar.transform = Transform3D(instruments.basis, at + rider * Vector3(0.0, SPEEDBAR_ABOVE, 0.0))
	# The wing diagram: the bird's wings as they are now, level in the rider's frame, tipped nose-down so the rider
	# sees their top (span, sweep, fold) as well as their dihedral.
	var tip := Basis(Vector3.RIGHT, -DIAGRAM_TIP)
	var school := tutorial.pinned()
	var size: float = DIAGRAM_SCHOOL.scale if school else DIAGRAM_SCALE
	diagram.transform = Transform3D((rider * tip).scaled(Vector3.ONE * size), head + rider * (DIAGRAM_SCHOOL.at if school else DIAGRAM_AT))


func puppet_cues(p: Puppet) -> void:
	SoarCues.run(p, self)
