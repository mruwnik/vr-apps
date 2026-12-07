class_name SoarTutorial
extends Node3D

# A first flight that teaches one thing at a time and moves on only when the rider has done it. Starts with a ground
# school: the bird pinned high over the valley (the flight frozen) while its wings follow the arms live, one control at
# a time. Then a released straight glide in slowed, calm air, then rings, turns, a thermal, flapping and a landing. Each step has a goal marker in the world (rings, a glowing thermal column) and a live
# line of feedback; the training assists (auto-level, a stall margin on the wings' twist, extra stability) start
# generous and fade with each step. The app calls begin(), then step_on(dt) every tick while running.

const SAVE := "user://soar_tutorial.json"
const START_BACK := 1500.0
const START_AGL := 600.0
const RING_EVERY := 110.0
const RING_DROP := 8.0
const RING_R := 14.0
const RINGS_TO_PASS := 2
const TURN_DONE := deg_to_rad(20.0)
const FAST_MS := 17.0
const SLOW_MS := 13.0
const THERMAL_AHEAD := 260.0
const THERMAL := {"radius": 110.0, "strength": 3.2}
const CLIMB_M := 30.0
const STROKES := 4
const STROKE_DIHEDRAL := 0.25
const DONE_SHOW_S := 8.0
const POSE_HOLD_S := 2.0
const POSE_EXT := 0.75
const POSE_LEVEL := 0.15
const POSE_TWIST := 0.05
const STALL_SEEN := 0.3
const UNSTALLED := 0.05
const SWEEP_TRY := 0.25
const BANK_TRY := deg_to_rad(15.0)
# Ground school shows the bank an arm tilt would fly (rad of bank per rad of the arms' mean tilt).
const BANK_PER_TILT := 1.2
const FOLD_SPAN := 0.6
# The recovery lesson: a stalled wing drops the pinned bird this far; levelled within RECOVERED_BANK counts.
const DROP := deg_to_rad(25.0)
const RECOVERED_BANK := deg_to_rad(10.0)
const WANDS_DOWN := -0.02
const GREEN_MS := [12.5, 17.0]
const GREEN_S := 10.0
const STEADY_TIME := 0.6
const STEPS := [
	{"id": "pose", "assist": 1.0, "pinned": true, "text": "GLIDE POSE\nArms out wide and level.\nWands flat, pointing forward. Hold it."},
	{"id": "aoa", "assist": 1.0, "pinned": true, "text": "WRISTS = SPEED\nTip the wands UP = slower, DOWN = faster.\nTip them slowly up until STALL shows, then flat."},
	{"id": "sweep", "assist": 1.0, "pinned": true, "text": "SWEEP = FINE TRIM\nArms a little forward = nose up, back = nose down.\nOnly for small corrections. Try both, then level."},
	{"id": "tilt", "assist": 1.0, "pinned": true, "text": "TILT = TURN\nTilt your arms like a plane's wings.\nRight arm up banks left. Try both ways."},
	{"id": "fold", "assist": 1.0, "pinned": true, "text": "FOLD = DIVE\nPull both arms in, then spread again."},
	{"id": "recover", "assist": 1.0, "pinned": true, "text": "IF A WING STALLS\nTip the wands up until a wing stalls and drops.\nThen level against the bank and tip the wands down."},
	{"id": "careful", "assist": 1.0, "pinned": true, "text": "BE CAREFUL\nNever drop your arms. Keep the wands near flat.\nSmall, gentle moves. Glide pose to fly."},
	{"id": "steady", "assist": 1.0, "text": "FLYING!\nGlide straight. Keep the speed marker\nin the GREEN band for 10 s (tip the wands)."},
	{"id": "glide", "assist": 1.0, "text": "Hold your arms out like wings and glide.\nSteer gently through the rings."},
	{"id": "left", "assist": 0.8, "text": "Turn LEFT: tilt your arms like a plane,\nleft arm down, right arm up.\nTurn until you face the new ring."},
	{"id": "right", "assist": 0.8, "text": "Now turn RIGHT: right arm down, left arm up."},
	{"id": "pitch", "assist": 0.6, "text": "SPEED\nTip the wands DOWN to go faster (over 61 km/h),\nthen UP to slow down (under 47 km/h)."},
	{"id": "thermal", "assist": 0.4, "text": "Rising air! Fly into the glowing column\nand circle inside it (keep one arm tilted)\nuntil you have climbed 30 m."},
	{"id": "flap", "assist": 0.2, "text": "Flap: sweep both arms down hard,\nthen back up. Four strokes."},
	{"id": "land", "assist": 0.0, "text": "Glide down and land in the meadow:\ntip the wands up just above the ground to slow down.\n(Or restart from the menu.)"},
]

var app: Node
var step := -1
var goal := {}
var rings: Array = []
var column := MeshInstance3D.new()
var thermal := {}
var done_s := 0.0
var feedback := ""
var saved_wind := Vector3.ZERO
# The pinned bird's attitude (trimmed, wings level).
var pin := Basis.IDENTITY


static func finished_before() -> bool:
	return FileAccess.file_exists(SAVE)


func running() -> bool:
	return step >= 0 and step < STEPS.size()


func current() -> Dictionary:
	return STEPS[step] if running() else {}


# The bird hangs still in the air while ground school runs.
func pinned() -> bool:
	return running() and STEPS[step].get("pinned", false)


# Sim time runs this much slower than usual (the first released glide).
func slowed() -> float:
	return STEADY_TIME if running() and STEPS[step].id == "steady" else 1.0


func _init() -> void:
	var cyl := CylinderMesh.new()
	cyl.top_radius = 1.0
	cyl.bottom_radius = 1.0
	cyl.height = 1.0
	cyl.cap_top = false
	cyl.cap_bottom = false
	cyl.material = SoarCalibView.glow(Color(1.0, 0.85, 0.35, 0.18))
	(cyl.material as StandardMaterial3D).no_depth_test = false
	column.mesh = cyl
	column.visible = false
	add_child(column)


# Where the tutorial starts: over the open valley, facing away from the ridge.
func start_pose() -> Dictionary:
	var at: Vector3 = app.terrain.ledge + Vector3(0.0, 0.0, -START_BACK)
	at.y = app.terrain.height(at.x, at.z) + START_AGL
	return {"pos": at, "heading": 0.0}


func begin() -> void:
	saved_wind = app.air.wind
	app.air.wind = Vector3.ZERO
	app.place_tutorial()
	pin = app.flight.basis
	step = -1
	advance()


func end() -> void:
	app.air.wind = saved_wind
	app.air.thermals.erase(thermal)
	clear_rings()
	column.visible = false
	app.flight.level = 0.0
	app.pilot.twist_cap = INF
	step = STEPS.size()


func advance() -> void:
	step += 1
	clear_rings()
	column.visible = false
	if step >= STEPS.size():
		done_s = DONE_SHOW_S
		FileAccess.open(SAVE, FileAccess.WRITE).store_string(JSON.stringify({"done": true}))
		end()
		return
	var a: float = STEPS[step].assist
	app.flight.level = a
	# Ground school must let the rider find the stall.
	app.pilot.twist_cap = INF if STEPS[step].get("pinned", false) else lerpf(0.15, SoarWingMap.BIRD.twist[1], 1.0 - a)
	var f: SoarFlight = app.flight
	var heading := heading_of(f)
	match STEPS[step].id:
		"glide":
			goal = {"passed": 0}
			for i in 3:
				add_ring(f.pos + Basis(Vector3.UP, heading) * Vector3(0.0, -RING_DROP * (i + 1), -RING_EVERY * (i + 1)))
		"left", "right":
			var turn := PI / 2 * (1.0 if STEPS[step].id == "left" else -1.0)
			goal = {"heading": heading + turn}
			add_ring(f.pos + Basis(Vector3.UP, heading + turn) * Vector3(0.0, -10.0, -150.0))
		"pitch":
			goal = {"fast": false}
		"thermal":
			var at: Vector3 = f.pos + Basis(Vector3.UP, heading) * Vector3(0.0, 0.0, -THERMAL_AHEAD)
			thermal = {"x": at.x, "z": at.z, "radius": THERMAL.radius, "strength": THERMAL.strength, "age": 300.0,
					"life": 1e9, "base": app.terrain.height(at.x, at.z)}
			# First in the list: the air keeps only its first `thermal_count` thermals.
			app.air.thermals.push_front(thermal)
			goal = {"entered": INF, "best": -INF}
		"flap":
			goal = {"strokes": 0, "up": false}
		"land":
			goal = {}
		"steady":
			goal = {"green_s": 0.0}
		_:
			goal = {"held": 0.0}
			f.basis = pin


static func heading_of(f: SoarFlight) -> float:
	var fwd := -f.basis.z
	return atan2(-fwd.x, -fwd.z)


# Called every tick while running (dt in sim seconds); checks the goal, updates markers and feedback.
func step_on(dt: float) -> void:
	if not running():
		return
	var f: SoarFlight = app.flight
	if pinned():
		ground(STEPS[step].id, f, dt)
		return
	match STEPS[step].id:
		"steady":
			var v: float = f.telemetry.get("airspeed", 0.0)
			var green: bool = v > GREEN_MS[0] and v < GREEN_MS[1]
			goal.green_s = goal.green_s + dt if green else 0.0
			feedback = "%.0f km/h %s  %d / %d s" % [v * 3.6, "GREEN" if green else ("too slow: tip the wands down" if v < GREEN_MS[0] else "too fast: tip the wands up"), int(goal.green_s), int(GREEN_S)]
			if goal.green_s >= GREEN_S:
				advance()
		"glide":
			check_rings(f)
			feedback = "rings %d / %d" % [goal.passed, RINGS_TO_PASS]
			if goal.passed >= RINGS_TO_PASS:
				advance()
		"left", "right":
			check_rings(f)
			var off := wrapf(goal.heading - heading_of(f), -PI, PI)
			feedback = "turn %+.0f deg more" % rad_to_deg(off)
			if absf(off) < TURN_DONE:
				advance()
		"pitch":
			var v: float = f.telemetry.get("airspeed", 0.0)
			if v > FAST_MS:
				goal.fast = true
			feedback = "%.0f km/h: %s" % [v * 3.6, "now slow down: tip the wands up" if goal.fast else "go faster: tip the wands down"]
			if goal.fast and v < SLOW_MS:
				advance()
		"thermal":
			var c: Vector2 = app.air.core(thermal, f.pos.y)
			var r := Vector2(f.pos.x, f.pos.z).distance_to(c)
			column.visible = true
			column.transform = Transform3D(Basis.from_scale(Vector3(THERMAL.radius * 0.7, 240.0, THERMAL.radius * 0.7)), Vector3(c.x, f.pos.y, c.y))
			if r < THERMAL.radius and goal.entered == INF:
				goal.entered = f.pos.y
			if goal.entered < INF:
				goal.best = maxf(goal.best, f.pos.y)
			var climbed: float = goal.best - goal.entered if goal.entered < INF else 0.0
			feedback = "%s, climbed %.0f / %.0f m" % ["inside" if r < THERMAL.radius else "%.0f m to the column" % (r - THERMAL.radius), climbed, CLIMB_M]
			if climbed >= CLIMB_M:
				advance()
		"flap":
			var d: float = 0.5 * (f.shapes.left.dihedral + f.shapes.right.dihedral)
			if d > STROKE_DIHEDRAL:
				goal.up = true
			elif d < -STROKE_DIHEDRAL and goal.up:
				goal.up = false
				goal.strokes += 1
			feedback = "strokes %d / %d" % [goal.strokes, STROKES]
			if goal.strokes >= STROKES:
				advance()
		"land":
			feedback = "height %.0f m" % (f.pos.y - app.terrain.height(f.pos.x, f.pos.z))
			if app.phase in ["landed", "crashed"]:
				advance()


# Ground school: one control at a time, pinned, with the wings (and for the tilt, the bank) following the arms live.
func ground(id: String, f: SoarFlight, dt: float) -> void:
	var raw: Dictionary = app.pilot.raw
	if not raw.has("left"):
		return
	var l: Dictionary = raw.left
	var r: Dictionary = raw.right
	var t: Dictionary = f.telemetry
	var stall: float = maxf(t.left.stall, t.right.stall) if t.has("left") else 0.0
	var tilt: float = 0.5 * (r.dihedral - l.dihedral)
	# Bank as the pinned bird shows it: positive is a left bank (right wing up), as a raised right arm makes.
	var bank: float = tilt * BANK_PER_TILT + goal.get("drop", 0.0)
	f.basis = pin * Basis(Vector3.FORWARD, -bank) if id in ["tilt", "recover"] else pin
	var pose := glide_pose(l, r)
	match id:
		"pose", "careful":
			goal.held = goal.held + dt if pose == "" else 0.0
			feedback = pose if pose != "" else "good, hold it... %d" % ceili(POSE_HOLD_S - goal.held)
			if goal.held >= POSE_HOLD_S:
				advance()
		"aoa":
			if stall > STALL_SEEN:
				goal.stalled = true
			feedback = "angle of attack L %+.0f  R %+.0f deg  %s" % [rad_to_deg(t.left.alpha), rad_to_deg(t.right.alpha),
					"STALL! now back to flat" if stall > STALL_SEEN else ("now back to flat" if goal.get("stalled") else "tip the wands slowly up")]
			if goal.get("stalled") and stall < UNSTALLED and pose == "":
				advance()
		"sweep":
			var sweep: float = 0.5 * (l.sweep + r.sweep)
			goal.forward = goal.get("forward", false) or sweep < -SWEEP_TRY
			goal.back = goal.get("back", false) or sweep > SWEEP_TRY
			feedback = "forward %s   back %s" % ["done" if goal.forward else "-", "done" if goal.back else "-"]
			if goal.forward and goal.back and pose == "":
				advance()
		"tilt":
			goal.left = goal.get("left", false) or bank > BANK_TRY
			goal.right = goal.get("right", false) or bank < -BANK_TRY
			feedback = "bank %s %.0f deg   left %s   right %s" % ["left" if bank > 0.0 else "right", rad_to_deg(absf(bank)),
					"done" if goal.left else "-", "done" if goal.right else "-"]
			if goal.left and goal.right and pose == "":
				advance()
		"recover":
			if not goal.has("drop") and stall > STALL_SEEN:
				# The wing that stalls first drops: the left one down is a left bank.
				goal.drop = DROP if t.left.stall >= t.right.stall else -DROP
			var wands: float = 0.5 * (l.twist + r.twist)
			if not goal.has("drop"):
				feedback = "tip the wands slowly up until a wing stalls"
			elif stall > UNSTALLED or wands > WANDS_DOWN:
				feedback = "%s wing dropped: tip the wands DOWN" % ("left" if goal.drop > 0.0 else "right")
			elif absf(bank) > RECOVERED_BANK:
				feedback = "now level: %s arm up" % ("left" if goal.drop > 0.0 else "right")
			else:
				advance()
		"fold":
			goal.folded = goal.get("folded", false) or (l.span < FOLD_SPAN and r.span < FOLD_SPAN)
			feedback = "now spread again" if goal.folded else "pull both arms in"
			if goal.folded and pose == "":
				advance()


# What is off about the glide pose ("" when it is right).
static func glide_pose(l: Dictionary, r: Dictionary) -> String:
	if l.ext < POSE_EXT or r.ext < POSE_EXT:
		return "spread your arms wider"
	if absf(l.dihedral) > POSE_LEVEL or absf(r.dihedral) > POSE_LEVEL:
		return "arms level: %s" % ("left arm " + ("down" if l.dihedral > 0.0 else "up") if absf(l.dihedral) > POSE_LEVEL else "right arm " + ("down" if r.dihedral > 0.0 else "up"))
	if absf(l.twist) > POSE_TWIST or absf(r.twist) > POSE_TWIST:
		return "wands flat (tip them %s)" % ("down" if l.twist + r.twist > 0.0 else "up")
	return ""


func text() -> String:
	if running():
		return "%d / %d  %s\n> %s" % [step + 1, STEPS.size(), STEPS[step].text, feedback]
	return "Tutorial complete. Free flight!" if done_s > 0.0 else ""


func check_rings(f: SoarFlight) -> void:
	for ring: MeshInstance3D in rings.duplicate():
		var ahead := -ring.global_basis.y
		var rel := f.pos - ring.global_position
		if rel.dot(ahead) < 0.0:
			continue
		if rel.length() < RING_R * 1.3 and goal.has("passed"):
			goal.passed += 1
		rings.erase(ring)
		ring.queue_free()
		if goal.has("passed") and goal.passed + rings.size() < RINGS_TO_PASS:
			add_ring(f.pos + Basis(Vector3.UP, heading_of(f)) * Vector3(0.0, -RING_DROP, -RING_EVERY))


func add_ring(at: Vector3) -> void:
	var torus := TorusMesh.new()
	torus.inner_radius = RING_R - 0.8
	torus.outer_radius = RING_R
	torus.material = SoarCalibView.glow(Color(1.0, 0.8, 0.2, 0.85))
	(torus.material as StandardMaterial3D).no_depth_test = false
	var ring := MeshInstance3D.new()
	ring.mesh = torus
	add_child(ring)
	# Facing along the direction from the bird to the ring: the torus lies in its XZ plane, so stand it up.
	var along: Vector3 = (at - app.flight.pos) * Vector3(1, 0, 1)
	var yaw := atan2(-along.x, -along.z)
	ring.global_transform = Transform3D(Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, PI / 2), at)
	rings.append(ring)


func clear_rings() -> void:
	for r: Node in rings:
		r.queue_free()
	rings.clear()
