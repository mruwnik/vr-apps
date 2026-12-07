class_name SoarCues

# A rider for the puppet. In the set-up it shows each pose the ghost shows and holds it. Flying, it banks by tilting
# its arms (one up, one down) toward a heading: the tutorial's current goal, else beats along the ridge crabbing into
# the wind, always turning out over the valley. Arm poses are [share of reach, sweep, dihedral, wand pitch] per side,
# as SoarWingMap measures them.

const SPREAD := [0.9, 0.0, 0.0, 0.0]
const OUT_S := 6.0
const BEAT_M := 500.0
const MAX_BANK := 0.45
const BANK_PER_RAD := 0.8
const TILT_PER_RAD := 0.5
const MAX_TILT := 0.3
const TILT_DAMPING := 0.6
# Beats are flown crabbing this far into the wind (out from the slope), more when the slope comes close.
const CRAB := 0.5
const CLOSE_M := 80.0
const FLAP_HZ := 0.6
const FLARE_AGL := 12.0
const STALLING := 0.1


static func run(p: Puppet, app: Node) -> void:
	if not p.memo.has("started"):
		p.memo.started = true
		app.pilot.face(Transform3D(Basis.IDENTITY, p.home))
		if app.phase != "setup":
			app.restart()
	if app.phase == "setup":
		var ghost: Dictionary = app.calibration.current().get("ghost", {})
		var flap := [0.9, 0.0, 0.8 * sin(TAU * FLAP_HZ * p.time), 0.0]
		pose(p, app, ghost.get("left", flap), ghost.get("right", flap))
		return
	if app.phase in ["landed", "crashed"]:
		pose(p, app, SPREAD, SPREAD)
		if app.down_s > 2.0 and app.game.state == "over":
			for hand in ["left", "right"]:
				p.press(hand, "trigger_click", p.time, 0.8)
			p.memo.erase("leg")
		return
	if app.phase == "perched":
		pose(p, app, SPREAD, SPREAD)
		if p.time > 1.0:
			p.press("right", "trigger_click", p.time, 0.2)
		return
	fly(p, app)


static func fly(p: Puppet, app: Node) -> void:
	var f: SoarFlight = app.flight
	var agl: float = f.pos.y - app.terrain.height(f.pos.x, f.pos.z)
	var t: SoarTutorial = app.tutorial
	var id: String = t.current().get("id", "")
	var target := ridge_heading(p, f, agl)
	var pitch := 0.0
	var bank_override := INF
	var ground := ground_school(p, app, id)
	if ground.size() > 0:
		pose(p, app, ground[0], ground[1])
		return
	match id:
		"steady":
			target = SoarTutorial.heading_of(f)
		"glide", "left", "right":
			target = SoarTutorial.heading_of(f)
			if t.rings.size() > 0:
				var to: Vector3 = t.rings[0].global_position - f.pos
				target = atan2(-to.x, -to.z)
			if id != "glide":
				target = t.goal.heading
		"pitch":
			target = SoarTutorial.heading_of(f)
			pitch = 0.7 if t.goal.fast else -0.5
		"thermal":
			var c: Vector2 = app.air.core(t.thermal, f.pos.y)
			var to := Vector2(c.x - f.pos.x, c.y - f.pos.z)
			target = atan2(-to.x, -to.y)
			if to.length() < 0.6 * SoarTutorial.THERMAL.radius:
				bank_override = MAX_BANK
		"flap":
			var d := 0.8 * sin(TAU * FLAP_HZ * p.time)
			var w := [0.9 if cos(TAU * FLAP_HZ * p.time) < 0.0 else 0.6, 0.0, d, 0.0]
			pose(p, app, w, w)
			return
		"land":
			target = SoarTutorial.heading_of(f)
			pitch = 0.6 if agl < FLARE_AGL else -0.3
	var tilt := roll_command(f, target, bank_override)
	# Stall recovery, as taught: level the wings against the bank, wands down until flying again.
	if maxf(f.telemetry.left.stall, f.telemetry.right.stall) > STALLING:
		tilt = roll_command(f, SoarTutorial.heading_of(f), 0.0)
		pitch = -0.5
	pose(p, app, [0.9, 0.0, -tilt, pitch], [0.9, 0.0, tilt, pitch])


# Arm poses [left, right] for the tutorial's pinned lessons (empty when not in one): each control tried, then back.
static func ground_school(p: Puppet, app: Node, id: String) -> Array:
	var g: Dictionary = app.tutorial.goal
	var arm := func(sweep: float, dihedral: float, wrist: float) -> Array: return [0.9, sweep, dihedral, wrist]
	match id:
		"pose", "careful":
			return [SPREAD, SPREAD]
		"aoa":
			if g.get("stalled"):
				return [SPREAD, SPREAD]
			if not p.memo.has("aoa_from"):
				p.memo.aoa_from = p.time
			var w: float = minf(1.0, 0.25 * (p.time - p.memo.aoa_from))
			return [arm.call(0.0, 0.0, w), arm.call(0.0, 0.0, w)]
		"sweep":
			var s: float = 0.0 if g.get("forward") and g.get("back") else (0.5 if g.get("forward") else -0.5)
			return [arm.call(s, 0.0, 0.0), arm.call(s, 0.0, 0.0)]
		"tilt":
			var tilt: float = 0.0 if g.get("left") and g.get("right") else (-0.4 if g.get("left") else 0.4)
			return [arm.call(0.0, -tilt, 0.0), arm.call(0.0, tilt, 0.0)]
		"recover":
			if not g.has("drop"):
				if not p.memo.has("recover_from"):
					p.memo.recover_from = p.time
				var up: float = minf(1.0, 0.25 * (p.time - p.memo.recover_from))
				return [arm.call(0.0, 0.0, up), arm.call(0.0, 0.0, up)]
			# Raise the arm on the dropped side, wands down.
			var lift: float = 0.5 * signf(g.drop)
			return [arm.call(0.0, lift, -0.4), arm.call(0.0, -lift, -0.4)]
		"fold":
			return [SPREAD, SPREAD] if g.get("folded") else [[0.35, 0.3, -0.3, 0.0], [0.35, 0.3, -0.3, 0.0]]
	return []


# Tilt (rad of arm dihedral, right arm up positive) that banks toward heading `target`.
static func roll_command(f: SoarFlight, target: float, bank_override: float) -> float:
	var off := wrapf(target - SoarTutorial.heading_of(f), -PI, PI)
	var bank := clampf(off * BANK_PER_RAD, -MAX_BANK, MAX_BANK) if bank_override == INF else bank_override
	var rolled := asin(clampf(f.basis.x.y, -1.0, 1.0))
	return clampf((bank - rolled) * TILT_PER_RAD - f.omega.z * TILT_DAMPING, -MAX_TILT, MAX_TILT)


static func ridge_heading(p: Puppet, f: SoarFlight, agl: float) -> float:
	if not p.memo.has("leg"):
		p.memo.leg = {"until": p.time + OUT_S, "target": SoarTutorial.heading_of(f)}
	var leg: Dictionary = p.memo.leg
	if p.time > leg.until:
		# Heading +X is yaw -90 deg, -X is +90 deg; both reached through 0 (facing out over the valley).
		var along := PI / 2 - CRAB - (0.4 if agl < CLOSE_M else 0.0)
		leg.target = -along if f.pos.x < BEAT_M * (-1.0 if leg.target > 0.0 else 1.0) else along
	return leg.target


static func pose(p: Puppet, app: Node, left: Array, right: Array) -> void:
	for side in ["left", "right"]:
		var g: Array = left if side == "left" else right
		p.move_hand(side, SoarWingMap.hand_for(p.home, 1 if side == "right" else -1, 0.0, app.pilot.body, g), p.time + 0.3)
