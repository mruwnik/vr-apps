class_name SignsView
extends Node3D

# Everything drawn: the pass, enemies, spell effects, stroke trails, the spell book and score board. Purely visual;
# SignsWorld decides every hit.
const COLORS := {"bolt": Color(0.55, 0.85, 1.0), "shield": Color(0.4, 0.6, 1.0), "fire": Color(1.0, 0.5, 0.15),
		"frost": Color(0.65, 0.95, 1.0), "quake": Color(0.9, 0.65, 0.3), "firebolt": Color(1.0, 0.35, 0.08)}
const HAND_COLORS := {"left": Color(1.0, 0.55, 0.45), "right": Color(0.5, 0.75, 1.0)}
const INK := Color(1.0, 0.93, 0.8)
const REJECT := Color(1.0, 0.3, 0.3)
const TRAIL_FADE_S := 0.6
const GLYPH_S := 0.7
const LABEL_S := 1.2
const LABEL_DISTANCE_M := 2.0
const HURT_S := 0.35
const HIT_S := 0.15
const BOOK_AT := Vector3(-1.7, 1.5, -1.6)
# Low and central like the rhythm games' boards, tilted up to the eye: a glance down, not a turn of the head.
const BOARD_AT := Vector3(0.0, 0.55, -2.0)
const BOARD_TILT_DEG := 30.0
const BOOK_SLOT_M := 0.36
const BOOK_GLYPH_M := 0.3
# Wind-up: the tip ember grows over this much drawn path.
const CHARGE_M := 1.2

var world: SignsWorld
var nodes := {}
var hp := {}
var hit_until := {}
var trails := {}
var previews := {}
var aims := {}
var glyphs: Array[Dictionary] = []
var label := Label3D.new()
var label_age := LABEL_S
var board := Label3D.new()
var flash := MeshInstance3D.new()
var hurt_left := 0.0
var clock := 0.0
var eye := Vector3(0, 1.6, 0)


static func flat(color: Color, glow := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 1.0
	if glow > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = glow
	return m


static func unlit(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if color.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m


static func piece(mesh: Mesh, mat: Material, at := Vector3.ZERO, basis := Basis.IDENTITY) -> MeshInstance3D:
	var n := MeshInstance3D.new()
	n.mesh = mesh
	n.material_override = mat
	n.transform = Transform3D(basis, at)
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return n


static func box(size: Vector3, mat: Material, at := Vector3.ZERO) -> MeshInstance3D:
	var m := BoxMesh.new()
	m.size = size
	return piece(m, mat, at)


static func ball(radius: float, mat: Material, at := Vector3.ZERO) -> MeshInstance3D:
	var m := SphereMesh.new()
	m.radius = radius
	m.height = radius * 2.0
	m.radial_segments = 16
	m.rings = 8
	return piece(m, mat, at)


# A basis whose Y axis points along `axis`.
static func along(axis: Vector3) -> Basis:
	var a := axis.normalized()
	if a.dot(Vector3.UP) < -0.999:
		return Basis(Vector3.RIGHT, PI)
	return Basis(Quaternion(Vector3.UP, a))


# A glyph's 2D points laid into the plane facing `eye` at `centre`, `size` metres across its larger side.
static func glyph_points(def: PackedVector2Array, centre: Vector3, size: float, eye_at: Vector3) -> PackedVector3Array:
	var forward := centre - eye_at
	var f := Vector3(forward.x, 0.0, forward.z)
	var normal := (f if f.length() > 0.1 else Vector3.FORWARD).normalized()
	var right := normal.cross(Vector3.UP).normalized()
	var box_ := SignsSim.extent(def)
	var lo := def[0]
	for q in def:
		lo = lo.min(q)
	var mid := lo + box_ / 2.0
	var k := size / maxf(box_.x, box_.y)
	var out := PackedVector3Array()
	for q in SignsSim.resample(def, 48):
		out.append(centre + (right * (q.x - mid.x) + Vector3.UP * (q.y - mid.y)) * k)
	return out


func _ready() -> void:
	add_child(SignsScenery.new())
	add_book()
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.pixel_size = 0.003
	label.font_size = 96
	label.outline_size = 12
	label.outline_modulate = Color(0, 0, 0, 0.8)
	label.no_depth_test = true
	add_child(label)
	board.pixel_size = 0.003
	board.font_size = 48
	board.outline_size = 10
	board.modulate = Color(0.85, 0.95, 0.8)
	board.transform = Transform3D(Basis(Vector3.RIGHT, -deg_to_rad(BOARD_TILT_DEG)), BOARD_AT)
	add_child(board)
	HowToCard.back(board)
	for side in HAND_COLORS:
		trails[side] = make_trail(side)
		previews[side] = SignsPreview.new()
		add_child(previews[side])
	warm_up()


func attach_flash(camera: Node3D) -> void:
	var q := QuadMesh.new()
	q.size = Vector2(4, 4)
	var m := unlit(Color(1, 0.05, 0.05, 0.0))
	m.no_depth_test = true
	flash.mesh = q
	flash.material_override = m
	flash.position = Vector3(0, 0, -0.3)
	flash.visible = false
	camera.add_child(flash)


# Every effect once, far below the floor but in view, so their shaders compile at load rather than at the first cast.
func warm_up() -> void:
	var hidden := Vector3(0.0, -30.0, -20.0)
	SignsFx.recognised(self, hidden, Vector3.BACK, COLORS.bolt, 0.5)
	SignsFx.rejected(self, hidden, REJECT)
	SignsFx.lightning(self, hidden, hidden + Vector3(0, 0, -5), hidden + Vector3(0, 0, 3), COLORS.bolt, true)
	SignsFx.explosion(self, hidden, 2.0, hidden.y)
	SignsFx.frost(self, hidden, Vector3.FORWARD, 3.0, 0.6, COLORS.frost)
	SignsFx.quake(self, hidden, 4.0, COLORS.quake)
	var keep: Array[Node3D] = [SignsFx.firebolt(), SignsFx.flame_strip(hidden, hidden + Vector3(0, 0, -3), 0.6), SignsFx.shot(),
			make_enemy("golem"), make_enemy("bat"), make_enemy("wraith"), make_enemy("target"), make_shield({"full": true, "pos": hidden}),
			make_shield({"full": false, "pos": hidden, "normal": Vector3.BACK})]
	for k in keep:
		k.position = hidden
		add_child(k)
	get_tree().create_timer(1.0).timeout.connect(func() -> void:
		for k in keep:
			k.queue_free())


# --- book ---

func add_book() -> void:
	var card := box(Vector3(1.0, 2.4, 0.03), flat(Color(0.06, 0.05, 0.09)))
	card.transform = Transform3D(Basis.looking_at(BOOK_AT - Vector3(0, BOOK_AT.y, 0)), BOOK_AT)
	add_child(card)
	var i := 0
	for sign in SignsSim.defs:
		var at := Vector3(-0.2, 0.9 - i * BOOK_SLOT_M, 0.03)
		var mesh := ImmediateMesh.new()
		var pts := glyph_points(SignsSim.defs[sign], Vector3.ZERO, BOOK_GLYPH_M, Vector3(0, 0, 10))
		SignsFx.ribbon(mesh, pts, Vector3(0, 0, 10), 0.03, Color(COLORS[sign], 0.35))
		SignsFx.ribbon(mesh, pts, Vector3(0, 0, 10), 0.01, Color(COLORS[sign].lightened(0.4), 1.0))
		card.add_child(piece(mesh, SignsFx.glow_mat(Color.WHITE, false), at))
		if sign not in SignsSim.CLOSED:
			card.add_child(ball(0.035, unlit(Color.WHITE), at + pts[0] + Vector3(0, 0, 0.01)))
		var name_ := Label3D.new()
		name_.text = sign
		name_.pixel_size = 0.0018
		name_.font_size = 48
		name_.modulate = COLORS[sign]
		name_.position = at + Vector3(0.4, 0.0, 0.0)
		card.add_child(name_)
		i += 1


# --- trails: the sign being drawn ---

func make_trail(side: String) -> Dictionary:
	var mesh := ImmediateMesh.new()
	var mi := piece(mesh, SignsFx.glow_mat(Color.WHITE, false))
	mi.top_level = true
	add_child(mi)
	var ember := SignsFx.halo(Color(HAND_COLORS[side], 1.0), 0.1)
	ember.top_level = true
	ember.visible = false
	add_child(ember)
	var sparks := SignsFx.tip_sparks(HAND_COLORS[side])
	add_child(sparks)
	return {"mesh": mesh, "ember": ember, "sparks": sparks, "points": PackedVector3Array(), "age": TRAIL_FADE_S,
			"live": false, "colour": INK, "length": 0.0}


func draw_trail(side: String, pts: PackedVector3Array) -> void:
	var t: Dictionary = trails[side]
	t.live = true
	t.age = 0.0
	t.colour = HAND_COLORS[side]
	t.points = pts
	if pts.size() >= 2:
		t.length += pts[-1].distance_to(pts[-2])
	if pts.size() <= 1:
		t.length = 0.0
	var tip: Vector3 = pts[-1]
	var charge := clampf(t.length / CHARGE_M, 0.0, 1.0)
	t.ember.visible = true
	t.ember.position = tip
	t.ember.scale = Vector3.ONE * lerpf(0.6, 1.6, charge) * (1.0 + 0.15 * sin(clock * 30.0))
	t.sparks.position = tip
	t.sparks.emitting = true
	t.sparks.amount_ratio = lerpf(0.3, 1.0, charge)


# `sign` is set when the stroke was recognised: the trail flares in the spell's colour and the clean glyph appears
# over it, bursts and shrinks into the wand tip.
func end_trail(side: String, color: Color, sign := "") -> void:
	var t: Dictionary = trails[side]
	t.live = false
	t.colour = color
	t.ember.visible = false
	t.sparks.emitting = false
	t.length = 0.0
	var pts: PackedVector3Array = t.points
	if pts.size() < 2:
		return
	var lo := pts[0]
	var hi := pts[0]
	for p in pts:
		lo = lo.min(p)
		hi = hi.max(p)
	var centre := (lo + hi) / 2.0
	if sign == "":
		SignsFx.rejected(self, centre, color)
		return
	var flat_ := SignsSim.project(pts, centre - eye)
	var size: float = maxf(SignsSim.extent(flat_).x, SignsSim.extent(flat_).y)
	var mesh := ImmediateMesh.new()
	var mi := piece(mesh, SignsFx.glow_mat(Color.WHITE, false))
	add_child(mi)
	glyphs.append({"mesh": mesh, "node": mi, "pts": glyph_points(SignsSim.defs[sign], centre, size, eye), "centre": centre,
			"tip": pts[-1], "colour": color, "age": 0.0})
	SignsFx.recognised(self, centre, eye - centre, color, size)


func show_result(text: String, color: Color, head: Vector3, forward: Vector3) -> void:
	var f := Vector3(forward.x, 0.0, forward.z).normalized()
	label.text = text
	label.modulate = color
	label.position = head + f * LABEL_DISTANCE_M + Vector3(0, 0.45, 0)
	label_age = 0.0


func age_trails(delta: float) -> void:
	for side in trails:
		var t: Dictionary = trails[side]
		var mesh: ImmediateMesh = t.mesh
		mesh.clear_surfaces()
		if not t.live:
			t.age += delta
		var fade := clampf(1.0 - t.age / TRAIL_FADE_S, 0.0, 1.0)
		if fade <= 0.0 or t.points.size() < 2:
			continue
		var pts: PackedVector3Array = t.points
		var alphas := PackedFloat32Array()
		for i in pts.size():
			alphas.append(fade * lerpf(0.35, 1.0, float(i) / (pts.size() - 1)) if t.live else fade)
		var c: Color = t.colour
		SignsFx.ribbon(mesh, pts, eye, 0.045, Color(c, 0.45), alphas)
		SignsFx.ribbon(mesh, pts, eye, 0.012, Color(c.lerp(Color.WHITE, 0.6), 1.0), alphas)


func age_glyphs(delta: float) -> void:
	for g in glyphs.duplicate():
		g.age += delta
		var u: float = g.age / GLYPH_S
		var mesh: ImmediateMesh = g.mesh
		mesh.clear_surfaces()
		if u >= 1.0:
			g.node.queue_free()
			glyphs.erase(g)
			continue
		var pull := smoothstep(0.45, 1.0, u)
		var pts := PackedVector3Array()
		for p: Vector3 in g.pts:
			pts.append((p.lerp(g.centre, pull)).lerp(g.tip, pull))
		var alpha := 1.0 - smoothstep(0.7, 1.0, u)
		SignsFx.ribbon(mesh, pts, eye, 0.07 * (1.0 - pull * 0.7), Color(g.colour, 0.5 * alpha))
		SignsFx.ribbon(mesh, pts, eye, 0.02, Color(g.colour.lerp(Color.WHITE, 0.7), alpha))


# --- effects from world events ---

func react(events: Array[Dictionary]) -> void:
	for e in events:
		match e.kind:
			"cast": cast_fx(e)
			"impact": impact_fx(e)
			"fizzle": fizzle_fx(e)
			"kill": kill_fx(e.enemy, e.pos)
			"block": block_fx(e.pos)
			"throw": SignsFx.glint(self, e.pos, Color(1, 0.3, 0.75), 0.6, 0.25)
			"hurt": hurt_left = HURT_S


# The spell leaves the wand: a flash and a ring of its colour at the tip.
func cast_fx(e: Dictionary) -> void:
	var c: Color = COLORS[e.spell]
	if SignsWorld.SPELLS[e.spell].from != "hand":
		return
	SignsFx.wave(self, e.origin, e.dir, c, 0.05, 0.5, 0.25)
	SignsFx.glint(self, e.origin, c, 0.35, 0.15)


func impact_fx(e: Dictionary) -> void:
	var c: Color = COLORS[e.spell]
	match e.spell:
		"bolt": SignsFx.lightning(self, e.from, e.to, eye, c, true)
		"firebolt": SignsFx.explosion(self, e.pos, e.radius, 0.0)
		"frost": SignsFx.frost(self, e.origin, e.dir, SignsWorld.SPELLS.frost.range, e.half_angle, c)
		"quake": SignsFx.quake(self, e.pos, e.radius, c)
		"fire":
			SignsFx.flash(self, e.pos + Vector3(0, 0.5, 0), c, 5.0, 8.0, 0.5)
			SignsFx.wave(self, e.a + Vector3(0, 0.05, 0), Vector3.UP, c, 0.2, 1.5, 0.4)


# A spell that did nothing still shows where it ended: a spent bolt, a firebolt guttering out at its range, a quake
# that only raises dust, a ready spell going out in the hand.
func fizzle_fx(e: Dictionary) -> void:
	var c: Color = COLORS[e.spell].lerp(Color(0.6, 0.6, 0.65), 0.4)
	match [e.spell, e.reason]:
		["bolt", _]: SignsFx.lightning(self, e.from, e.to, eye, COLORS.bolt, false)
		["quake", _]: SignsFx.wave(self, e.pos + Vector3(0, 0.04, 0), Vector3.UP, c, 0.3, 2.0, 0.4)
		[_, "timeout"]: SignsFx.rejected(self, e.pos, c)
		_:
			SignsFx.glint(self, e.pos, c, 0.8, 0.3)
			SignsFx.rejected(self, e.pos, c)


# What `side` would cast now (signs.gd update_aim: SignsWorld.aim() plus "state" ready/drawing); no sign hides it.
func aim(side: String, a: Dictionary) -> void:
	if a.get("sign", "") != "" and a.has("shape"):
		aims[side] = a
	else:
		aims.erase(side)


func kill_fx(kind: String, pos: Vector3) -> void:
	match kind:
		"golem":
			SignsFx.burst(self, pos, SignsFx.n([12, 20, 30]), 1.2, SignsFx.smoke_mat(Color(0.35, 0.32, 0.3)), 0.18,
					SignsFx.process(Vector2(2.0, 5.0), 70.0, 9.8, 0.3, SignsFx.fade([[0.0, Color(0.5, 0.45, 0.4, 1)], [1.0, Color(0.4, 0.35, 0.3, 0)]])))
			SignsFx.impact(self, pos, Color(1.0, 0.55, 0.15), 1.2)
		"bat":
			SignsFx.impact(self, pos, Color(0.85, 0.4, 1.0), 0.7)
		"target":
			SignsFx.burst(self, pos, SignsFx.n([10, 18, 26]), 1.0, SignsFx.smoke_mat(Color(0.7, 0.55, 0.3)), 0.07,
					SignsFx.process(Vector2(2.0, 5.0), 180.0, 9.8, 0.3, SignsFx.fade([[0.0, Color(0.8, 0.65, 0.4, 1)], [1.0, Color(0.6, 0.45, 0.25, 0)]])))
			SignsFx.impact(self, pos, Color(1.0, 0.85, 0.5), 0.6)
		_:
			SignsFx.impact(self, pos, Color(0.75, 0.9, 1.0), 1.0)
			SignsFx.wave(self, pos, eye - pos, Color(0.7, 0.85, 1.0), 0.3, 2.0, 0.5)


func block_fx(pos: Vector3) -> void:
	SignsFx.impact(self, pos, COLORS.shield, 0.6)
	for s in world.shields:
		if not nodes.has(s.id):
			continue
		var mat: ShaderMaterial = nodes[s.id].material_override
		mat.set_shader_parameter("hit", nodes[s.id].global_transform.affine_inverse() * pos)
		mat.set_shader_parameter("hit_age", 0.0)


# --- per frame ---

func refresh(delta: float, head: Vector3) -> void:
	clock += delta
	eye = head
	var seen := {}
	for e in world.enemies:
		seen[e.id] = true
		place_enemy(e, head)
	for s in world.shots:
		seen[s.id] = true
		node_for(s.id, SignsFx.shot).position = s.pos
	for m in world.missiles:
		seen[m.id] = true
		var bolt := node_for(m.id, SignsFx.firebolt)
		bolt.position = m.pos
		SignsFx.streak(bolt, m.vel, m.travelled, head)
	for f in world.flames:
		seen[f.id] = true
		node_for(f.id, SignsFx.flame_strip.bind(f.a, f.b, SignsWorld.FLAME_HALF_WIDTH))
	for s in world.shields:
		seen[s.id] = true
		place_shield(s, delta)
	for id in nodes.keys():
		if not seen.has(id):
			linger(nodes[id])
			nodes[id].queue_free()
			nodes.erase(id)
			hp.erase(id)
			hit_until.erase(id)
	for side in previews:
		var a: Dictionary = aims.get(side, {})
		previews[side].show_aim(a, world, head, COLORS.get(a.get("sign", ""), Color.WHITE), delta)
	age_trails(delta)
	age_glyphs(delta)
	label_age += delta
	label.modulate.a = clampf(1.0 - (label_age - LABEL_S * 0.5) / (LABEL_S * 0.5), 0.0, 1.0)
	label.outline_modulate.a = label.modulate.a * 0.8
	hurt_left = maxf(0.0, hurt_left - delta)
	flash.visible = hurt_left > 0.0
	flash.material_override.albedo_color.a = 0.45 * hurt_left / HURT_S


# Trails already in the air stay to fade when what left them is gone.
func linger(n: Node3D) -> void:
	for p: GPUParticles3D in n.find_children("*", "GPUParticles3D", true, false):
		if p.local_coords:
			continue
		var at := p.global_transform
		p.get_parent().remove_child(p)
		add_child(p)
		p.global_transform = at
		p.emitting = false
		get_tree().create_timer(p.lifetime + 0.1).timeout.connect(p.queue_free)


func node_for(id: int, maker: Callable) -> Node3D:
	if not nodes.has(id):
		nodes[id] = maker.call()
		add_child(nodes[id])
	return nodes[id]


func make_shield(s: Dictionary) -> MeshInstance3D:
	if s.full:
		var sphere := SphereMesh.new()
		sphere.radius = SignsWorld.BODY_R
		sphere.height = SignsWorld.BODY_R * 2.0
		return piece(sphere, SignsFx.shield_mat(COLORS.shield, 0.7), s.pos)
	var disc := CylinderMesh.new()
	disc.top_radius = SignsWorld.DISC_R
	disc.bottom_radius = SignsWorld.DISC_R
	disc.height = 0.02
	disc.radial_segments = 48
	var mat := SignsFx.shield_mat(COLORS.shield, 1.0)
	mat.set_shader_parameter("disc_r", SignsWorld.DISC_R)
	return piece(disc, mat, s.pos, along(s.normal))


func place_shield(s: Dictionary, delta: float) -> void:
	var fresh := not nodes.has(s.id)
	var n := node_for(s.id, make_shield.bind(s))
	if fresh:
		SignsFx.wave(self, s.pos, s.get("normal", Vector3.UP), COLORS.shield, 0.2, SignsWorld.DISC_R * 2.4, 0.3, false)
	if s.full:
		n.position = s.pos
	var mat: ShaderMaterial = n.material_override
	mat.set_shader_parameter("hit_age", float(mat.get_shader_parameter("hit_age")) + delta)
	var left: float = s.until - world.time
	mat.set_shader_parameter("strength", (0.7 if s.full else 1.0) * clampf(left / 0.4, 0.0, 1.0) * (1.0 if left > 0.6 else 0.6 + 0.4 * sin(clock * 40.0)))


# --- enemies ---

static var STONE: StandardMaterial3D
static var FROZEN: StandardMaterial3D
static var STRUCK: StandardMaterial3D


static func enemy_mats() -> void:
	if STONE:
		return
	STONE = SignsScenery.rock_material().duplicate()
	STONE.albedo_color = Color(0.75, 0.66, 0.58)
	FROZEN = unlit(Color(0.6, 0.9, 1.0, 0.55))
	FROZEN.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	STRUCK = unlit(Color(1, 1, 1, 0.8))
	STRUCK.blend_mode = BaseMaterial3D.BLEND_MODE_ADD


func make_enemy(kind: String) -> Node3D:
	enemy_mats()
	var n := Node3D.new()
	match kind:
		"golem":
			var magma := SignsFx.glow_mat(Color(1.0, 0.5, 0.12), false, null, 3.0)
			n.add_child(SignsScenery.rock(Vector3(0.5, 0.7, 0.35), 11, STONE))
			n.get_child(0).position.y = -0.3
			var head := SignsScenery.rock(Vector3(0.26, 0.24, 0.24), 12, STONE)
			head.position.y = 0.55
			n.add_child(head)
			for side in [-1, 1]:
				var arm := SignsScenery.rock(Vector3(0.16, 0.5, 0.17), 13 + side, STONE)
				arm.position = Vector3(side * 0.6, -0.15, 0)
				n.add_child(arm)
				n.add_child(box(Vector3(0.08, 0.05, 0.04), magma, Vector3(side * 0.09, 0.58, -0.22)))
			n.add_child(box(Vector3(0.05, 0.5, 0.04), magma, Vector3(0.05, -0.2, -0.33)))
			n.add_child(SignsFx.halo(Color(1, 0.45, 0.1, 0.3), 0.35))
			n.get_child(-1).position = Vector3(0, 0.58, -0.3)
		"bat":
			var skin := flat(Color(0.22, 0.12, 0.3))
			var wingskin := flat(Color(0.5, 0.25, 0.6), 0.6)
			n.add_child(ball(0.16, skin))
			for side in [-1, 1]:
				var wing := Node3D.new()
				wing.name = "Wing%d" % side
				var w := PrismMesh.new()
				w.size = Vector3(0.7, 0.32, 0.02)
				w.left_to_right = 0.0 if side > 0 else 1.0
				wing.add_child(piece(w, wingskin, Vector3(side * 0.38, 0.0, 0.0), Basis(Vector3.RIGHT, PI / 2.0)))
				n.add_child(wing)
				n.add_child(ball(0.035, SignsFx.glow_mat(Color(1.0, 0.25, 0.2), false, null, 3.0), Vector3(side * 0.06, 0.04, -0.14)))
			n.add_child(SignsFx.halo(Color(1, 0.2, 0.2, 0.3), 0.4))
		"target":
			var straw := flat(Color(0.75, 0.62, 0.38))
			var face := CylinderMesh.new()
			face.top_radius = SignsWorld.KINDS.target.radius
			face.bottom_radius = SignsWorld.KINDS.target.radius
			face.height = 0.12
			n.add_child(piece(face, straw, Vector3.ZERO, Basis(Vector3.RIGHT, PI / 2.0)))
			for k in 3:
				var band := CylinderMesh.new()
				band.top_radius = SignsWorld.KINDS.target.radius * (0.75 - k * 0.25)
				band.bottom_radius = band.top_radius
				band.height = 0.01
				var c: Color = [Color(0.85, 0.2, 0.15), Color(0.95, 0.9, 0.8), Color(1.0, 0.75, 0.1)][k]
				n.add_child(piece(band, flat(c, 0.4), Vector3(0, 0, -0.062 - k * 0.002), Basis(Vector3.RIGHT, PI / 2.0)))
			var post := box(Vector3(0.08, 1.0, 0.08), flat(Color(0.35, 0.26, 0.18)))
			post.name = "Post"
			n.add_child(post)
		"wraith":
			var cone := CylinderMesh.new()
			cone.top_radius = 0.0
			cone.bottom_radius = 0.45
			cone.height = 1.5
			var veil := SignsFx.glow_mat(Color(0.45, 0.65, 1.0, 0.22), false, null, 1.0)
			n.add_child(piece(cone, veil, Vector3(0, -0.2, 0)))
			n.add_child(ball(0.17, SignsFx.glow_mat(Color(0.85, 0.95, 1.0, 0.8), false, null, 1.5), Vector3(0, 0.7, 0)))
			n.add_child(SignsFx.halo(Color(0.5, 0.7, 1.0, 0.3), 1.6))
			for side in [-1, 1]:
				n.add_child(ball(0.03, unlit(Color(0.1, 0.2, 0.6)), Vector3(side * 0.06, 0.72, -0.15)))
	return n


func place_enemy(e: Dictionary, head: Vector3) -> void:
	var n := node_for(e.id, make_enemy.bind(e.kind))
	if hp.has(e.id) and e.hp < hp[e.id]:
		hit_until[e.id] = clock + HIT_S
	hp[e.id] = e.hp
	var bob := 0.12 * sin(clock * 2.0 + e.id) if e.kind == "wraith" else 0.0
	var stomp := 0.04 * absf(sin(clock * 3.0 + e.id)) if e.kind == "golem" and e.frozen_until <= world.time else 0.0
	n.position = e.pos + Vector3(0, bob + stomp, 0)
	var to := Vector3(head.x - e.pos.x, 0.0, head.z - e.pos.z)
	n.rotation.y = atan2(-to.x, -to.z)
	if e.kind == "target":
		var post: Node3D = n.get_node("Post")
		post.scale.y = e.pos.y
		post.position = Vector3(0, -e.pos.y / 2.0, 0.1)
	if e.kind == "bat" and e.frozen_until <= world.time:
		var flap := sin(clock * 22.0 + e.id) * 0.7
		n.get_node("Wing-1").rotation.z = -flap
		n.get_node("Wing1").rotation.z = flap
	var overlay: Material = STRUCK if hit_until.get(e.id, 0.0) > clock else (FROZEN if e.frozen_until > world.time else null)
	for m in n.find_children("*", "MeshInstance3D", true, false):
		m.material_overlay = overlay
