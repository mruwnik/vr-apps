class_name PadCues
# What a steady player does: each fist waits at guard, draws back along its punch's line, then drives through the
# mitt so that it meets it on the beat at speed (a minimum-jerk stroke from rest to rest over twice PULL_M, whose
# middle is where the fist first touches the mitt); the head ducks under hooks and slips straights, once it has seen the wind-up.

const THROW_S := 0.25
const PULL_M := 0.25
const DIRS := {"straight": Vector3(0, 0, -1), "hook": Vector3(1, 0, -0.35), "upper": Vector3(0, 1, -0.4)}
const GUARD := {"l": Vector3(-0.1, -0.12, -0.18), "r": Vector3(0.1, -0.12, -0.18)}
const SIDE := {"l": "left", "r": "right"}
const DUCK := Vector3(0, -0.32, 0)
const SLIP := Vector3(0.28, -0.04, 0)
# Get under or out of the way this long before the glove arrives, and stay until it has gone.
const DODGE_EARLY_S := 0.25
const DODGE_HOLD_S := 0.3


static func run(p: Puppet, w: PadWorld, t: float) -> void:
	for hand: String in SIDE:
		fist(p, w, hand, t)
	head(p, w, t)


# The direction a punch's fist travels through its mitt.
static func dir(punch: String, hand: String) -> Vector3:
	var d: Vector3 = DIRS[PadSim.PUNCHES[punch][1]]
	if hand == "r":
		d.x = -d.x
	return d.normalized()


static func fist(p: Puppet, w: PadWorld, hand: String, t: float) -> void:
	var lead := PadSim.CALL_BEATS * w.beat_s
	var next := {}
	for q in w.punches:
		if q.hand == hand and q.t + THROW_S / 2.0 > t and t >= first_of(w, q.combo) - lead:
			next = q
			break
	var at: Vector3 = w.stance + GUARD[hand]
	var arrive := 0.3
	if not next.is_empty():
		var d := dir(next.punch, next.hand)
		var touch: Vector3 = next.pos - d * PadSim.CONTACT_M
		if t < next.t - THROW_S / 2.0:
			at = touch - d * PULL_M
			arrive = next.t - THROW_S / 2.0 - t
		else:
			at = touch + d * PULL_M
			arrive = next.t + THROW_S / 2.0 - t
	p.move_hand(SIDE[hand], Transform3D(Basis.IDENTITY, at - PadSim.FIST), p.time + arrive)


static func first_of(w: PadWorld, combo: int) -> float:
	for q in w.punches:
		if q.combo == combo:
			return q.t
	return INF


static func head(p: Puppet, w: PadWorld, t: float) -> void:
	var off := Vector3.ZERO
	var arrive := 0.3
	for s in w.swings:
		if s.state == "pending" or t > s.t + DODGE_HOLD_S or not p.noticed("swing%s" % s.t):
			continue
		if s.swing == "straight":
			off = SLIP * (1.0 if int(s.t / w.beat_s) % 2 == 0 else -1.0)
		else:
			off = DUCK
		arrive = maxf(s.t - PadSim.SWING_S - DODGE_EARLY_S - t, 0.05)
		break
	p.move_head(w.stance + off - p.home, p.time + arrive)
