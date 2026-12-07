class_name RifleView
extends Node3D
# Draws the world, visuals only: scenery, targets where world.target_at puts them, bullets as short tracers where
# world.bullet_at puts them, and the news (hits, near misses, impacts) as effects and floating words. Feedback is
# timed to the bullet: a clay bursts when the bullet reaches it, not at the shot.

const TRACER_S := 0.012
const TRACER_R := 0.01
const WORD_S := 1.6
const NEAR_WORD_M := 2.5

var world: RifleWorld
var tracers := true
var nodes := {}
# A circuit's break or end card (GameFlow.quiet): the START gong is put away.
var quiet := false
var tracer_pool: Array[MeshInstance3D] = []
var tracer_mat: StandardMaterial3D
var spin := 0.0
var sound := RifleSound.new()


func build(w: RifleWorld) -> void:
	world = w
	add_child(RifleScenery.new())
	add_child(sound)
	tracer_mat = RifleLook.glow(Color(1.0, 0.75, 0.35), 2.0)
	tracer_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	tracer_mat.albedo_color.a = 0.8


# Compiles every effect's shaders at load, out of sight, so the first clay of the round does not hitch.
func warm_up() -> void:
	var hidden := Vector3(0, -30, 0)
	RifleFx.clay_burst(self, hidden, Vector3.RIGHT)
	RifleFx.dust(self, hidden)
	RifleFx.splash(self, hidden)
	RifleFx.ping(self, hidden, Vector3.BACK)
	RifleFx.smoke(self, hidden, Vector3.FORWARD)
	word(hidden, "+0", Color.WHITE)
	near({"d": 0.0, "pos": hidden, "target_pos": hidden, "moving": false, "lead": 0.0, "side": 0.0, "rise": 0.0})
	var spares: Array[Node3D] = [RifleLook.cylinder(TRACER_R, TRACER_R, 1.0, tracer_mat, hidden),
			RifleLook.cylinder(0.0035, 0.0035, 0.016, RifleLook.brass(), hidden), RifleLook.box(Vector3.ONE * 0.1, RifleLook.paint(Color(0.03, 0.03, 0.03)), hidden)]
	for n in spares:
		add_child(n)
		get_tree().create_timer(1.0).timeout.connect(n.queue_free)
	for kind in [RifleWorld.clay(hidden, Vector3.ZERO, 0.0, "trap"), RifleWorld.runner(hidden, 1.0, 0.0), RifleWorld.plate(hidden, 0.0)]:
		var n := make(kind)
		n.position = hidden
		add_child(n)
		get_tree().create_timer(1.0).timeout.connect(n.queue_free)


func _process(delta: float) -> void:
	spin += delta
	var alive := {}
	for t: Dictionary in world.targets:
		if not t.alive or t.t0 > world.time:
			continue
		alive[t.id] = true
		if not nodes.has(t.id):
			nodes[t.id] = make(t)
			add_child(nodes[t.id])
		place(nodes[t.id], t)
	for id in nodes.keys():
		if not alive.has(id):
			var n: Node3D = nodes[id]
			nodes.erase(id)
			if n.get_meta("keep", false):
				continue
			n.queue_free()
	draw_tracers()


func place(n: Node3D, t: Dictionary) -> void:
	n.position = world.target_at(t, world.time)
	n.visible = not (quiet and t.kind == "start")
	if t.path == "clay":
		var v := world.target_vel(t, world.time)
		n.basis = Basis(Vector3.UP, spin * 14.0) if v.length() < 0.1 else Basis.looking_at(Vector3(v.x, 0, v.z).normalized() if Vector2(v.x, v.z).length() > 0.1 else Vector3.FORWARD) * Basis(Vector3.RIGHT, clampf(v.y * 0.03, -0.4, 0.4)) * Basis(Vector3.UP, spin * 14.0)
	elif t.path == "static":
		n.basis = Basis.looking_at(-world.normal_of(t))


func make(t: Dictionary) -> Node3D:
	match t.kind:
		"clay":
			return clay_node()
		"runner":
			return runner_node()
		"start":
			return gong_node(t)
	return plate_node(t)


# A standard clay: orange dome, black rim. A touch of glow keeps it readable at low headset brightness.
func clay_node() -> Node3D:
	var root := Node3D.new()
	var dome := RifleLook.plain(RifleLook.CLAY, 0.5)
	dome.emission_enabled = true
	dome.emission = RifleLook.CLAY * 0.35
	var r := RifleWorld.CLAY_R
	root.add_child(RifleLook.cylinder(r * 0.75, r, 0.022, dome, Vector3.ZERO, Basis.IDENTITY, 14))
	root.add_child(RifleLook.cylinder(r * 1.01, r * 1.01, 0.006, RifleLook.paint(Color(0.05, 0.05, 0.05)), Vector3(0, -0.012, 0), Basis.IDENTITY, 14))
	return root


# Steel plate on a post: white paint, red centre, a hinge it swings back on when knocked.
func plate_node(t: Dictionary) -> Node3D:
	var root := Node3D.new()
	var face := Node3D.new()
	face.name = "Face"
	root.add_child(face)
	var r: float = t.r
	var along := Basis(Vector3.RIGHT, PI / 2.0)
	face.add_child(RifleLook.cylinder(r, r, 0.02, RifleLook.paint(RifleLook.PAINT), Vector3.ZERO, along, 24))
	face.add_child(RifleLook.cylinder(r * 0.35, r * 0.35, 0.022, RifleLook.paint(RifleLook.BULL), Vector3.ZERO, along, 16))
	root.add_child(RifleLook.box(Vector3(0.08, t.p0.y - r, 0.08), RifleLook.steel_post(), Vector3(0, -(t.p0.y + r) / 2.0, -0.06)))
	return root


func gong_node(t: Dictionary) -> Node3D:
	var root := plate_node(t)
	var label := Label3D.new()
	label.text = "START"
	label.font_size = 64
	label.pixel_size = 0.004
	label.modulate = Color(0.1, 0.1, 0.1)
	label.outline_size = 0
	label.position = Vector3(0, 0, 0.02)
	root.get_node("Face").add_child(label)
	return root


# The running target: an oval board with a scoring ring towards its leading end, on a carriage.
func runner_node() -> Node3D:
	var root := Node3D.new()
	var s := RifleWorld.RUNNER_SIZE
	var along := Basis(Vector3.RIGHT, PI / 2.0)
	var board := RifleLook.cylinder(1.0, 1.0, 0.03, RifleLook.paint(RifleLook.RUNNER), Vector3.ZERO, along * Basis.from_scale(Vector3(s.x, 1.0, s.y)), 28)
	board.name = "Board"
	root.add_child(board)
	var ring := RifleLook.cylinder(RifleWorld.BULL_R, RifleWorld.BULL_R, 0.034, RifleLook.paint(RifleLook.PAINT), Vector3(0, RifleWorld.BULL.y, 0), along, 20)
	ring.name = "Bull"
	root.add_child(ring)
	root.add_child(RifleLook.cylinder(RifleWorld.BULL_R * 0.4, RifleWorld.BULL_R * 0.4, 0.036, RifleLook.paint(RifleLook.BULL), Vector3(0, RifleWorld.BULL.y, 0), along, 12))
	root.add_child(RifleLook.box(Vector3(0.05, RifleWorld.RUNNER_Y - 0.1, 0.05), RifleLook.steel_post(), Vector3(0, -RifleWorld.RUNNER_Y / 2.0 - 0.05, 0)))
	root.add_child(RifleLook.box(Vector3(0.5, 0.12, 0.2), RifleLook.blued(), Vector3(0, -RifleWorld.RUNNER_Y + 0.15, 0)))
	return root


func draw_tracers() -> void:
	var live := world.bullets if tracers else []
	while tracer_pool.size() < live.size():
		var n := RifleLook.cylinder(TRACER_R, TRACER_R, 1.0, tracer_mat, Vector3.ZERO, Basis.IDENTITY, 6)
		n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(n)
		tracer_pool.append(n)
	for i in tracer_pool.size():
		var n := tracer_pool[i]
		n.visible = i < live.size()
		if not n.visible:
			continue
		var b: Dictionary = live[i]
		var head := world.bullet_at(b, world.time)
		var tail := world.bullet_at(b, maxf(world.time - TRACER_S, b.t0 + 0.01))
		var span := head - tail
		if span.length() < 0.01:
			n.visible = false
			continue
		n.transform = Transform3D(RifleLook.along(span) * Basis.from_scale(Vector3(1, span.length(), 1)), (head + tail) / 2.0)


func play(events: Array) -> void:
	for e: Dictionary in events:
		match e.kind:
			"hit":
				hit(e)
			"near":
				near(e)
			"impact":
				match e.on:
					"water":
						RifleFx.splash(self, e.pos)
						sound.play("splash", e.pos, true)
					_:
						RifleFx.dust(self, e.pos, 1.6 if e.on == "berm" else 1.0)
						sound.play("dust", e.pos, true)
			"lost":
				if e.target == "clay" and e.pos.y < 0.5:
					RifleFx.dust(self, e.pos, 0.6)
			"shot":
				RifleFx.smoke(self, e.pos, e.dir)
				sound.play("shot", e.pos)


const HIT_SOUNDS := {"clay": "clay", "runner": "runner", "start": "gong", "plate": "steel"}


func hit(e: Dictionary) -> void:
	sound.play(HIT_SOUNDS[e.target], e.pos, true)
	var n: Node3D = nodes.get(e.id)
	match e.target:
		"clay":
			RifleFx.clay_burst(self, e.pos, e.vel)
			if n:
				n.visible = false
		"runner":
			if n:
				n.set_meta("keep", true)
				hole(n, e.pos)
				var t := n.create_tween()
				t.tween_interval(0.6)
				t.tween_property(n, "scale", Vector3(1, 0.01, 1), 0.25)
				t.tween_callback(n.queue_free)
		_:
			RifleFx.ping(self, e.pos, -e.dir)
			if n:
				n.set_meta("keep", true)
				knock(n)
	if e.target != "start":
		word(above(e.pos), "+%d%s" % [e.points, "  BULL" if e.get("bull", false) else ""], Color(1.0, 0.9, 0.4))


# A plate swings back on its hinge and drops behind its post, then is gone.
func knock(n: Node3D) -> void:
	var face: Node3D = n.get_node("Face")
	var t := face.create_tween()
	t.tween_property(face, "rotation:x", -PI / 2.0, 0.35).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	t.tween_interval(1.0)
	t.tween_callback(n.queue_free)


func hole(n: Node3D, at: Vector3) -> void:
	var dot := RifleLook.cylinder(0.02, 0.02, 0.04, RifleLook.paint(Color(0.03, 0.03, 0.03)), n.to_local(at), Basis(Vector3.RIGHT, PI / 2.0), 8)
	n.add_child(dot)


# Where the bullet went past: a small white ring at its closest pass, and how far it was off.
func near(e: Dictionary) -> void:
	if e.d > NEAR_WORD_M:
		return
	var ring := RifleLook.cylinder(0.08, 0.08, 0.01, RifleLook.glow(Color(1, 1, 1), 1.0), e.pos, Basis(Vector3.RIGHT, PI / 2.0), 12)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ring)
	get_tree().create_timer(WORD_S).timeout.connect(ring.queue_free)
	word(above(e.target_pos), RifleWorld.miss_words(e), Color(0.85, 0.92, 1.0))


# Words float clear of the sight picture: about 2.5 degrees over the target, seen from the stand.
func above(at: Vector3) -> Vector3:
	return at + Vector3(0, 0.3 + 0.045 * Vector2(at.x, at.z).length(), 0)


# A word that floats up and fades, the same size wherever it is.
func word(at: Vector3, text: String, colour: Color) -> void:
	var l := Label3D.new()
	l.text = text
	l.fixed_size = true
	l.pixel_size = 0.0016
	l.font_size = 40
	l.outline_size = 12
	l.outline_modulate = Color(0, 0, 0, 0.9)
	l.modulate = colour
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.layers = RifleGun.HUD_LAYER
	l.position = at
	add_child(l)
	var t := l.create_tween().set_parallel()
	t.tween_property(l, "position:y", at.y + 0.8, WORD_S)
	t.tween_property(l, "modulate:a", 0.0, WORD_S).set_delay(WORD_S * 0.5)
	t.chain().tween_callback(l.queue_free)


# A spent case flicked out of the ejection port, tumbling away to the trigger hand's side.
func eject(gun: RifleGun, left: bool) -> void:
	var at := gun.body.global_transform * Vector3(0, RifleFrame.BORE_Y + 0.01, -0.04)
	var side := gun.global_basis.x * (-1.0 if left else 1.0)
	var c := RifleLook.cylinder(0.0035, 0.0035, 0.016, RifleLook.brass(), at, Basis.IDENTITY, 6)
	c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(c)
	var vel := side * 2.0 + Vector3.UP * 1.5
	var t := c.create_tween().set_parallel()
	t.tween_method(func(s: float) -> void:
		c.position = at + vel * s + 0.5 * RifleSim.GRAVITY * s * s
		c.rotation = Vector3(s * 25.0, s * 9.0, 0), 0.0, 0.8, 0.8)
	t.chain().tween_callback(c.queue_free)
