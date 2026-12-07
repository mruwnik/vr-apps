class_name SignsCues

# The puppet draws the right sign for the nearest enemy with one wand, aiming it at the target throughout, clicks to
# release a ready spell once the wand is back on the target, and leans or ducks out of projectiles that would hit its
# home position. Stroke noise is the puppet's own tremor
# (`cue_noise` setting, metres rms).
const SIGN_FOR := {"bat": "bolt", "wraith": "bolt", "golem": "fire", "target": "bolt"}
const REACH_M := {"bolt": 16.0, "fire": 9.5, "firebolt": 24.0}
const CLICK_S := 0.1
const FIRST_S := 1.0
const REACH_S := 0.5
const DRAW_M := 0.6
const SPEED_MPS := 1.0
const MIN_DRAW_S := 0.8
const MAX_DRAW_S := 2.4
const LOOKAHEAD_S := 0.05
const FINISH_TOL_M := 0.04
const FINISH_LATE_S := 0.4
const FOLLOW_S := 0.35
const GAP_S := 0.3
const CENTRE := Vector3(0.0, 0.05, -0.5)
const QUAKE_GAP_S := 2.5
const DODGE_M := 0.45
const DODGE_MARGIN_M := 0.2
const THREAT_S := 1.5
const DODGE_S := 0.3


static func run(p: Puppet, app: Node) -> void:
	p.pos_noise_mm = app.settings.values.cue_noise * 1000.0
	var m := p.memo
	m.side = app.settings.values.hand if app.settings.values.hand != "both" else "right"
	if app.world.over:
		return
	dodge(p, app.world)
	match m.get("state", "idle"):
		"idle":
			if p.time >= m.get("next", FIRST_S):
				begin(p, app, m)
		"reach":
			if p.settled(m.side):
				p.press(m.side, "trigger_click", p.time, 30.0)
				app.intent[m.side] = m.sign
				m.t0 = p.time
				m.state = "draw"
		"draw":
			draw(p, app, m)
		"aim":
			point(p, app, m)
		"follow":
			if p.time >= m.until:
				p.move_hand(m.side, Transform3D(Basis.IDENTITY, Puppet.REST[m.side]), p.time + 0.5)
				m.next = p.time + GAP_S
				m.state = "idle"


static func choose(p: Puppet, app: Node, m: Dictionary) -> Dictionary:
	var head: Vector3 = p.head.pos
	var best := {}
	var best_d := INF
	for e: Dictionary in app.world.enemies:
		var d := SignsWorld.flat(e.pos - head).length()
		if SignsWorld.KINDS[e.kind].melee and d <= SignsWorld.QUAKE_TRIGGER_M and p.time - m.get("quaked", -QUAKE_GAP_S) >= QUAKE_GAP_S:
			return {"sign": "quake", "id": e.id}
		var sign: String = SIGN_FOR[e.kind]
		if sign == "fire" and d > REACH_M.fire:
			sign = "firebolt"
		if d > REACH_M[sign] or d >= best_d or (sign == "fire" and will_burn(app.world, e)):
			continue
		best = {"sign": sign, "id": e.id}
		best_d = d
	return best


# A golem walking in a straight line to the player: already headed into a flame that is lit along its path.
static func will_burn(world: SignsWorld, e: Dictionary) -> bool:
	return world.flames.any(func(f: Dictionary) -> bool: return SignsWorld.segment_distance(f.a, f.a + (f.b - f.a) * 3.0, SignsWorld.flat(e.pos)) <= 1.2)


static func target(app: Node, id: int) -> Variant:
	for e: Dictionary in app.world.enemies:
		if e.id == id:
			return e
	return null


static func stroke_path(sign: String, centre: Vector3) -> PackedVector3Array:
	var def: PackedVector2Array = SignsSim.defs[sign]
	var box := SignsSim.extent(def)
	var lo := def[0]
	for q in def:
		lo = lo.min(q)
	var mid := lo + box / 2.0
	var k := DRAW_M / maxf(box.x, box.y)
	var out := PackedVector3Array()
	for q in SignsSim.resample(def, 60):
		out.append(centre + Vector3(q.x - mid.x, q.y - mid.y, 0.0) * k)
	return out


static func path_at(path: PackedVector3Array, u: float) -> Vector3:
	var f := u * (path.size() - 1)
	var i := mini(int(f), path.size() - 2)
	return path[i].lerp(path[i + 1], f - i)


static func aim(p: Puppet, app: Node, m: Dictionary) -> Basis:
	var e: Variant = target(app, m.id)
	if e != null:
		var dir: Vector3 = e.pos - p.hands[m.side].pos
		m.aim = Basis.looking_at(dir.normalized(), Vector3.UP)
	return m.get("aim", Basis.IDENTITY)


static func begin(p: Puppet, app: Node, m: Dictionary) -> void:
	var pick := choose(p, app, m)
	if pick.is_empty():
		return
	m.sign = pick.sign
	m.id = pick.id
	m.path = stroke_path(pick.sign, p.shoulder() + CENTRE)
	m.duration = clampf(SignsSim.path_length(PackedVector2Array(Array(m.path).map(func(v: Vector3) -> Vector2: return Vector2(v.x, v.y)))) / SPEED_MPS, MIN_DRAW_S, MAX_DRAW_S)
	if pick.sign == "quake":
		m.quaked = p.time
	p.move_hand(m.side, Transform3D(aim(p, app, m), m.path[0]), p.time + REACH_S)
	m.state = "reach"


static func draw(p: Puppet, app: Node, m: Dictionary) -> void:
	var u := clampf((p.time - m.t0) / m.duration, 0.0, 1.0)
	p.move_hand(m.side, Transform3D(aim(p, app, m), path_at(m.path, u)), p.time + LOOKAHEAD_S)
	var arrived: bool = p.hands[m.side].pos.distance_to(m.path[-1]) < FINISH_TOL_M
	if u < 1.0 or not (arrived or p.time > m.t0 + m.duration + FINISH_LATE_S):
		return
	p.release(m.side, "trigger_click")
	m.until = p.time + FOLLOW_S
	m.state = "follow"
	if SignsWorld.SPELLS[m.sign].ready and app.settings.values.aim_first:
		p.move_hand(m.side, Transform3D(aim(p, app, m), p.hands[m.side].pos), p.time + REACH_S)
		m.until = p.time + REACH_S
		m.state = "aim"


# A ready spell: point the wand at the target where it is, then click.
static func point(p: Puppet, app: Node, m: Dictionary) -> void:
	if not app.world.primed.has(m.side):
		m.state = "follow"
		return
	if p.time < m.until or not p.settled(m.side):
		return
	p.press(m.side, "trigger_click", p.time, CLICK_S)
	m.until = p.time + FOLLOW_S
	m.state = "follow"


static func dodge(p: Puppet, world: SignsWorld) -> void:
	var soonest := THREAT_S
	var away := Vector3.ZERO
	for s: Dictionary in world.shots:
		var t: float = -(s.pos - p.home).dot(s.vel) / s.vel.length_squared()
		if t <= 0.0 or t > soonest or not p.noticed(s.id):
			continue
		var off: Vector3 = p.home - (s.pos + s.vel * t)
		if off.length() > SignsWorld.HEAD_R + DODGE_MARGIN_M:
			continue
		soonest = t
		away = (off.normalized() if off.length() > 0.02 else Vector3.RIGHT) * DODGE_M
	p.move_head(away, p.time + DODGE_S)
