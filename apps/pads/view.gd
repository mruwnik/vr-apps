extends Node3D
# Draws PadWorld: a boxing ring in a gym, the coach (a low-poly figure whose arms hold the mitts and swing back),
# the called combo over the coach's head in the fists' colours, a glove for each fist, and feedback in fixed places
# so nothing piles up: the defence cue and its result above the call, one popup beside each mitt, the warm-up's
# instructions below. Purely visual; the world decides every hit.

const MITT_R := 0.11
const FIST_R := 0.055
const UPPER_M := 0.36
const FORE_M := 0.4
const FOLLOW := 14.0
const CALL_AT := Vector3(0, 0.42, PadSim.COACH_Z)
const CUE_AT := Vector3(0, 0.64, PadSim.COACH_Z)
const GUIDE_AT := Vector3(0, -0.62, -0.9)
const IDLE := {"l": Vector3(-0.2, -0.4, -0.8), "r": Vector3(0.2, -0.4, -0.8)}
const POPUP_HOLD_S := 0.7
const POPUP_FADE_S := 0.3
const CUE_HOLD_S := 1.0
const RETURN_S := 0.4
# Hooks wind up this far behind the start of their arc.
const COCK_DEG := 40.0
# Glyph width as a share of the font size, for laying the call's words in a row.
const CHAR_EM := 0.55
const PIXEL := 0.0022
const CALL_SIZE := 56
const CALL_BIG := 72
# The call row is shrunk to this width, about 60° at the coach, so the word to throw is never off to the side.
const CALL_MAX_W := 1.15

const MITT_RIM := Color(0.08, 0.08, 0.09)
const MITT := Color(0.8, 0.12, 0.1)
const LIVE := Color(1.0, 0.85, 0.15)
const GOOD := Color(0.35, 0.95, 0.45)
const WEAK := Color(1.0, 0.55, 0.15)
const HURT := Color(1.0, 0.25, 0.25)
const SWING := Color(0.7, 0.3, 1.0)
const FISTS := {"l": Color(0.5, 0.75, 1.0), "r": Color(0.95, 0.95, 0.95)}
const SHIRT := Color(0.18, 0.2, 0.24)
const SHORTS := Color(0.1, 0.16, 0.38)
const SKIN := Color(0.78, 0.6, 0.48)
const CAP := Color(0.85, 0.3, 0.1)
const DARK := Color(0.06, 0.06, 0.07)

var world: PadWorld
var numbers := false
var coach := Node3D.new()
var mitts := {}
var faces := {}
var arms := {}
var gloves := {}
var swing_glove: MeshInstance3D
var call_row := Node3D.new()
var cue := label(56, SWING)
var guide := label(34, Color(1, 0.95, 0.8))
var popups := {}
var flash := {}
var cue_until := -INF
var mitt_at := {}
# The ring's ropes stand inside the play area's walls when the room is set up, about where they are.
var ring_half := ring_size(Room.boundary(Room.load_config(Room.path())))


func _ready() -> void:
	add_child(ring())
	build_coach()
	add_child(coach)
	for s in ["l", "r"]:
		var m := Node3D.new()
		var pad := mesh(cylinder(MITT_R, 0.07), MITT_RIM)
		pad.position = Vector3(0, -0.035, 0)
		m.add_child(pad)
		var face := mesh(cylinder(MITT_R * 0.72, 0.012), MITT)
		face.position = Vector3(0, 0.002, 0)
		m.add_child(face)
		faces[s] = face
		add_child(m)
		mitts[s] = m
		arms[s] = [mesh(capsule(0.05, UPPER_M), SHIRT), mesh(capsule(0.045, FORE_M), SKIN)]
		for a in arms[s]:
			add_child(a)
		var g := mesh(sphere(FIST_R), FISTS[s])
		g.add_to_group("hands")
		add_child(g)
		gloves[s] = g
	swing_glove = mesh(sphere(PadSim.GLOVE_R), SWING)
	swing_glove.visible = false
	add_child(swing_glove)
	for l: Label3D in [cue, guide]:
		add_child(l)
	add_child(call_row)


# --- building ---

static func mesh(m: Mesh, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = m
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.75
	mi.material_override = mat
	return mi


static func cylinder(r: float, h: float, top := -1.0) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = r if top < 0.0 else top
	c.bottom_radius = r
	c.height = h
	return c


static func capsule(r: float, h: float) -> CapsuleMesh:
	var c := CapsuleMesh.new()
	c.radius = r
	c.height = h + 2.0 * r
	return c


static func sphere(r: float) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = 2.0 * r
	return s


static func box(size: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	return b


static func label(size: int, color: Color) -> Label3D:
	var l := Label3D.new()
	l.font_size = size
	l.pixel_size = PIXEL
	l.outline_size = 14
	l.modulate = color
	l.outline_modulate = Color(0.02, 0.02, 0.04)
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.render_priority = 5
	return l


func put(parent: Node3D, m: Mesh, color: Color, at: Vector3) -> MeshInstance3D:
	var mi := mesh(m, color)
	mi.position = at
	parent.add_child(mi)
	return mi


# The coach at nominal size (shoulders at 1.35 m, facing +z, the player); sync scales it to the player's height.
func build_coach() -> void:
	for x in [-0.12, 0.12]:
		put(coach, box(Vector3(0.11, 0.08, 0.27)), DARK, Vector3(x, 0.04, 0.03))
		put(coach, capsule(0.075, 0.72), SHORTS.darkened(0.3), Vector3(x, 0.47, 0))
	put(coach, cylinder(0.2, 0.24, 0.21), SHORTS, Vector3(0, 0.9, 0))
	put(coach, cylinder(0.17, 0.48, 0.23), SHIRT, Vector3(0, 1.16, 0))
	for x in [-0.2, 0.2]:
		put(coach, sphere(0.075), SHIRT, Vector3(x, 1.35, 0.02))
	put(coach, cylinder(0.055, 0.1), SKIN, Vector3(0, 1.44, 0))
	put(coach, sphere(0.11), SKIN, Vector3(0, 1.56, 0))
	var cap := put(coach, sphere(0.115), CAP, Vector3(0, 1.6, -0.005))
	cap.scale = Vector3(1, 0.6, 1)
	put(coach, box(Vector3(0.17, 0.015, 0.11)), CAP, Vector3(0, 1.62, 0.1))
	for x in [-0.038, 0.038]:
		put(coach, sphere(0.013), DARK, Vector3(x, 1.565, 0.1))
	put(coach, box(Vector3(0.05, 0.012, 0.01)), Color(0.45, 0.25, 0.22), Vector3(0, 1.505, 0.105))


# A ring on the room's centre (5 x 5 m of canvas, posts and three ropes) in a dim gym with a few lamps.
static func ring_size(boundary: Array) -> float:
	return clampf(Room.edge_distance(boundary, Vector2.ZERO), 1.0, 2.5) if boundary.size() >= 3 else 2.5


func ring() -> Node3D:
	var root := Node3D.new()
	put(root, box(Vector3(14, 0.02, 14)), Color(0.3, 0.2, 0.13), Vector3(0, -0.012, 0))
	put(root, box(Vector3(ring_half * 2 + 0.6, 0.02, ring_half * 2 + 0.6)), Color(0.12, 0.14, 0.2), Vector3(0, -0.004, 0))
	put(root, box(Vector3(ring_half * 2, 0.02, ring_half * 2)), Color(0.6, 0.64, 0.7), Vector3(0, 0.0, 0))
	var corners := [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]
	for k in 4:
		var c: Vector2 = corners[k] * ring_half
		put(root, cylinder(0.05, 1.35), Color(0.75, 0.75, 0.78), Vector3(c.x, 0.67, c.y))
		put(root, box(Vector3(0.16, 0.9, 0.16)), [Color(0.75, 0.1, 0.1), Color(0.1, 0.25, 0.75)][k % 2], Vector3(c.x, 0.85, c.y))
		var n: Vector2 = corners[(k + 1) % 4] * ring_half
		for h in [0.5, 0.85, 1.2]:
			var rope := mesh(cylinder(0.018, ring_half * 2), [Color(0.9, 0.9, 0.9), Color(0.8, 0.12, 0.12), Color(0.15, 0.25, 0.8)][int(h * 3) % 3])
			rope.position = Vector3((c.x + n.x) / 2.0, h, (c.y + n.y) / 2.0)
			rope.basis = along(Vector3(n.x - c.x, 0, n.y - c.y).normalized())
			root.add_child(rope)
	for wall in [[Vector3(0, 2, -7), Vector3(14, 4, 0.2)], [Vector3(0, 2, 7), Vector3(14, 4, 0.2)], [Vector3(-7, 2, 0), Vector3(0.2, 4, 14)], [Vector3(7, 2, 0), Vector3(0.2, 4, 14)]]:
		put(root, box(wall[1]), Color(0.32, 0.24, 0.21), wall[0])
	put(root, cylinder(0.18, 1.0), Color(0.45, 0.1, 0.08), Vector3(4.2, 1.2, -4.2))
	put(root, cylinder(0.01, 1.2), DARK, Vector3(4.2, 2.3, -4.2))
	for x in [-1.5, 1.5]:
		var lamp := put(root, box(Vector3(0.9, 0.06, 0.3)), Color(1, 0.95, 0.85), Vector3(x, 3.4, 0))
		var mat: StandardMaterial3D = lamp.material_override
		mat.emission_enabled = true
		mat.emission = Color(1, 0.95, 0.85)
		mat.emission_energy_multiplier = 2.0
		var light := OmniLight3D.new()
		light.position = Vector3(x, 3.2, 0)
		light.omni_range = 7.0
		light.light_energy = 1.3
		root.add_child(light)
	return root


# --- per frame ---

static func tint(mi: MeshInstance3D, color: Color, glow := 0.0) -> void:
	var mat: StandardMaterial3D = mi.material_override
	mat.albedo_color = color
	mat.emission_enabled = glow > 0.0
	mat.emission = color
	mat.emission_energy_multiplier = glow


func on_event(e: Dictionary) -> void:
	var st := world.stance
	match e.kind:
		"land":
			flash[e.want] = {"color": GOOD if e.good else WEAK, "until": world.song_t + 0.3}
			var text: String = "good  %.1f m/s" % e.speed if e.good else "weak\n" + "\n".join(e.faults)
			popup(e.want, text, GOOD if e.good else WEAK)
		"miss":
			popup(e.hand, "missed", Color(0.75, 0.75, 0.75))
		"hurt":
			show_cue("HIT  -%d" % PadWorld.HURT_POINTS, HURT)
		"slip":
			show_cue("slipped  +%d" % PadWorld.SLIP_POINTS, GOOD)
		"guide":
			guide.text = e.text
	cue.position = st + CUE_AT


func show_cue(text: String, color: Color) -> void:
	cue.text = text
	cue.modulate = color
	cue_until = world.clock + CUE_HOLD_S


# One popup per mitt, beside it on its outer side, replaced by the next.
func popup(side: String, text: String, color: Color) -> void:
	if popups.has(side):
		popups[side].label.queue_free()
	var l := label(30, color)
	l.text = text
	var at: Vector3 = mitt_at.get(side, world.stance + IDLE[side])
	l.position = at + Vector3((-0.12 if side == "l" else 0.12), -0.13, 0.0)
	add_child(l)
	popups[side] = {"label": l, "age": 0.0}


# t: song time; fists: {l, r} room positions.
func sync(t: float, fists: Dictionary, delta: float) -> void:
	var st := world.stance
	coach.position = Vector3(st.x, 0.0, st.z + PadSim.COACH_Z)
	coach.scale = Vector3.ONE * clampf((st.y + PadSim.SHOULDER.y) / 1.35, 0.8, 1.25)
	var playing := world.phase in ["round", "guide"]
	var calling := world.call_at(t) if playing else []
	var s_now := world.swing_now() if playing else {}
	if not playing:
		flash.clear()
	var swing_side := "" if s_now.is_empty() else ("l" if s_now.swing == "hook_l" else "r")
	for s: String in mitts:
		var target: Vector3 = st + IDLE[s]
		var face := Vector3(0, 0, 1)
		var live := false
		for p in calling:
			if p.hand == s and world.waiting(p, t):
				target = p.pos
				# Half toward the stance, so a hook's mitt shows its face rather than its edge.
				face = (Vector3.BACK - PadCues.dir(p.punch, p.hand)).normalized()
				live = t >= p.t - PadSim.EARLY_S
				break
		var m: Node3D = mitts[s]
		m.position = m.position.lerp(target, minf(1.0, FOLLOW * delta))
		m.basis = along(face)
		mitt_at[s] = m.position
		var f: Dictionary = flash.get(s, {})
		var lit: bool = not f.is_empty() and t < f.until
		tint(faces[s], f.color if lit else LIVE if live else MITT, 1.5 if live or lit else 0.0)
		var hand: Vector3 = m.position - face * 0.07
		if s == swing_side:
			hand = swing_pos(s_now, t)
		m.visible = s != swing_side
		var shoulder: Vector3 = st + Vector3(PadSim.SHOULDER.x * (-1.0 if s == "l" else 1.0), PadSim.SHOULDER.y, PadSim.SHOULDER.z)
		arm(arms[s], shoulder, hand, s)
		gloves[s].position = fists.get(s, Vector3.ZERO)
	swing_glove.visible = swing_side != ""
	if swing_side != "":
		swing_glove.position = swing_pos(s_now, t)
		var k := clampf(1.0 - (s_now.t - t) / (s_now.tele * world.beat_s), 0.0, 1.0)
		tint(swing_glove, SWING, 0.4 + 2.5 * k)
		if world.clock > cue_until:
			cue.text = "DUCK!" if s_now.swing != "straight" else "SLIP!"
			cue.modulate = SWING
	elif world.clock > cue_until or not playing:
		cue.text = ""
	cue.position = st + CUE_AT
	guide.visible = world.phase == "guide"
	guide.position = st + GUIDE_AT
	show_call(calling, t)
	for side in popups.keys():
		var p: Dictionary = popups[side]
		p.age += delta
		p.label.modulate.a = clampf(1.0 - (p.age - POPUP_HOLD_S) / POPUP_FADE_S, 0.0, 1.0)
		if p.age > POPUP_HOLD_S + POPUP_FADE_S:
			p.label.queue_free()
			popups.erase(side)


# The called combo as a row of words in the order thrown, each in its fist's colour; the next one to throw is
# larger, the thrown ones dim.
func show_call(calling: Array, t: float) -> void:
	for c in call_row.get_children():
		c.queue_free()
	if calling.is_empty():
		return
	var words := calling.map(func(p: Dictionary) -> String:
		var w := PadSim.say(p.punch, p.hand)
		return "%d %s" % [PadSim.NUMBERS[p.punch], w] if numbers else w)
	var next := -1
	for i in calling.size():
		if world.waiting(calling[i], t):
			next = i
			break
	var sizes := range(calling.size()).map(func(i: int) -> int: return CALL_BIG if i == next else CALL_SIZE)
	var widths := range(calling.size()).map(func(i: int) -> float: return (words[i].length() + 2) * CHAR_EM * sizes[i] * PIXEL)
	var total: float = widths.reduce(func(a: float, b: float) -> float: return a + b, 0.0)
	var k := minf(1.0, CALL_MAX_W / total)
	var x := -total * k / 2.0
	for i in calling.size():
		var p: Dictionary = calling[i]
		var l := label(sizes[i], FISTS[p.hand])
		l.text = words[i]
		l.pixel_size *= k
		var w: float = widths[i] * k
		if p.state != "pending":
			l.modulate.a = 0.45
		l.billboard = BaseMaterial3D.BILLBOARD_DISABLED
		l.position = world.stance + CALL_AT + Vector3(x + w / 2.0, 0, 0)
		call_row.add_child(l)
		x += w


# The swinging glove: it draws back from its mitt to cock over the wind-up, then follows PadSim.glove, then
# returns to the mitt.
func swing_pos(s: Dictionary, t: float) -> Vector3:
	var st := world.stance
	var side := "l" if s.swing == "hook_l" else "r"
	var home: Vector3 = mitt_at.get(side, st + IDLE[side]) - st
	var hook: bool = s.swing != "straight"
	var start: Vector3 = PadSim.glove(s.swing, -PadSim.SWING_S / 2.0) if hook else PadSim.swing_shoulder(s.swing)
	var cocked: Vector3 = PadSim.hook_at(s.swing, -deg_to_rad(PadSim.HOOK_SWEEP_DEG / 2.0 + COCK_DEG)) if hook \
			else PadSim.swing_shoulder(s.swing) + Vector3(0, 0.04, -0.12)
	var begin: float = s.t - (PadSim.SWING_S / 2.0 if hook else PadSim.SWING_S)
	var g: Variant = PadSim.glove(s.swing, t - s.t)
	if g != null:
		return st + g
	if t > s.t:
		var end: Vector3 = PadSim.glove(s.swing, PadSim.SWING_S / 2.0) if hook else PadSim.STRAIGHT_TO
		return st + end.lerp(home, smoothstep(0.0, RETURN_S, t - s.t - (PadSim.SWING_S / 2.0 if hook else 0.0)))
	var windup: float = s.tele * world.beat_s
	var k := clampf(1.0 - (begin - t) / maxf(windup - PadSim.SWING_S, 0.1), 0.0, 1.0)
	if k < 0.8:
		return st + home.lerp(cocked, smoothstep(0.0, 0.8, k))
	return st + cocked.lerp(start, smoothstep(0.8, 1.0, k))


# Upper arm and forearm from the shoulder to the hand, the elbow bent down and out (two-bone IK).
func arm(parts: Array, shoulder: Vector3, hand: Vector3, side: String) -> void:
	var d := hand - shoulder
	var reach := clampf(d.length(), 0.05, UPPER_M + FORE_M - 1e-3)
	var dir := d.normalized() if d.length() > 1e-4 else Vector3.FORWARD
	var a := (UPPER_M * UPPER_M - FORE_M * FORE_M + reach * reach) / (2.0 * reach)
	var h := sqrt(maxf(UPPER_M * UPPER_M - a * a, 0.0))
	var pole := (Vector3.DOWN + Vector3(-0.6 if side == "l" else 0.6, 0, 0)).normalized()
	pole = (pole - dir * pole.dot(dir)).normalized()
	var elbow := shoulder + dir * a + pole * h
	var wrist := hand if d.length() <= UPPER_M + FORE_M else elbow + (hand - elbow).normalized() * FORE_M
	limb(parts[0], shoulder, elbow)
	limb(parts[1], elbow, wrist)


# A basis whose y (a cylinder's axis) is along y.
static func along(y: Vector3) -> Basis:
	var x := y.cross(Vector3.FORWARD if absf(y.z) < 0.9 else Vector3.RIGHT).normalized()
	return Basis(x, y, x.cross(y))


# A capsule of its own length placed from a to b.
static func limb(mi: MeshInstance3D, a: Vector3, b: Vector3) -> void:
	var d := b - a
	mi.position = (a + b) / 2.0
	mi.basis = along(d.normalized() if d.length() > 1e-4 else Vector3.UP)
