extends Node3D
# Draws SiegeWorld: scenery, the parapet segments (whole or rubble), mangonels, barrels and bombs, and turns the
# world's events into effects. Purely visual; the world's own boxes and spheres decide every hit.

const SCORCH_MAX := 12
const SCORCH_S := 25.0
const WRECK_S := 3.5
const TELL_S := 2.5

var world: SiegeWorld
var scenery: SiegeScenery
var segments: Array[Node3D] = []
var ruins: Array[Node3D] = []
var mangonels := {}
var since_lob := {}
var barrels: Array[MeshInstance3D] = []
var bombs := {}
var scorches: Array[Decal] = []
var scorch_tex: Texture2D


func build(w: SiegeWorld) -> void:
	world = w
	scenery = SiegeScenery.new(world.field_y)
	add_child(scenery)
	for i in SiegeWorld.WALL_SEGMENTS:
		var at := Vector3(SiegeWorld.segment_x(i), 0.0, SiegeWorld.WALL_Z)
		segments.append(SiegeScenery.parapet(at))
		ruins.append(SiegeScenery.rubble(at, i))
		add_child(segments[i])
		add_child(ruins[i])
	scorch_tex = scorch()
	warm_up()


# Every effect once, in view but under the field, so their shaders compile at load rather than at the first blast.
func warm_up() -> void:
	var hidden := Vector3(0.0, world.field_y - 12.0, -40.0)
	SiegeFx.explosion(self, hidden, 1.0)
	SiegeFx.smack(self, hidden, Vector3.UP)
	SiegeFx.crumble(self, hidden)
	SiegeFx.splash(self, hidden)
	var fire := SiegeFx.blaze()
	fire.position = hidden
	add_child(fire)
	var bomb := SiegeBomb.new()
	bomb.position = hidden
	add_child(bomb)
	bomb.arm()
	get_tree().create_timer(1.0).timeout.connect(func() -> void:
		fire.queue_free()
		bomb.queue_free())


func play(events: Array) -> void:
	for e: Dictionary in events:
		match e.kind:
			"explode": blast(e.pos)
			"lob": since_lob[e.cat] = 0.0
			"hit": SiegeFx.smack(self, e.pos, e.out)
			"wall": SiegeFx.crumble(self, segments[e.index].position)
			"catapult_dead": wreck(e.cat)
			"near_miss": tell(e.pos, e.words)


# A powder barrel going up makes a bigger blast than a bomb. Blasts on land leave a scorch mark, on the moat a splash.
func blast(pos: Vector3) -> void:
	var ground := SiegeWorld.ground_y(pos.x, pos.z, world.field_y)
	var on_land := pos.y < ground + 0.6 and (SiegeWorld.on_walk(pos.x, pos.z) or ground <= SiegeWorld.terrain_y(pos.x, pos.z, world.field_y))
	var keg := world.barrels.any(func(b: Dictionary) -> bool: return b.pos.is_equal_approx(pos))
	SiegeFx.explosion(self, pos, 1.6 if keg else 1.0, clampf(pos.distance_to(world.player) / 8.0, 0.3, 1.0))
	if on_land:
		mark(Vector3(pos.x, ground, pos.z))
	elif pos.y < ground + 0.6:
		SiegeFx.splash(self, Vector3(pos.x, ground, pos.z))


# A ghost of the bomb where the swing came closest, with the gap in words, fading.
func tell(pos: Vector3, words: String) -> void:
	var n := Node3D.new()
	n.position = pos
	var ghost := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2.ONE * 4.0 * SiegeSim.BOMB_R
	ghost.mesh = q
	ghost.material_override = SiegeLook.puff(Color(0.6, 0.85, 1.0), true, BaseMaterial3D.BILLBOARD_ENABLED)
	n.add_child(ghost)
	var label := Label3D.new()
	label.text = words
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.font_size = 64
	label.outline_size = 12
	label.pixel_size = 0.001
	label.position.y = 0.16
	label.modulate = Color(0.75, 0.9, 1.0)
	n.add_child(label)
	add_child(n)
	var t := n.create_tween()
	t.tween_interval(TELL_S * 0.6)
	t.tween_property(label, "modulate:a", 0.0, TELL_S * 0.4)
	t.parallel().tween_property(ghost, "transparency", 1.0, TELL_S * 0.4)
	t.tween_callback(n.queue_free)


func wreck(cat: int) -> void:
	if not mangonels.has(cat):
		return
	mangonels[cat].wrecked(true)
	SiegeFx.explosion(self, mangonels[cat].position + Vector3(0, 1.0, 0), 1.6)


# A burnt patch where a bomb went off on the field, fading over SCORCH_S.
func mark(pos: Vector3) -> void:
	var d := Decal.new()
	d.texture_albedo = scorch_tex
	d.size = Vector3(2.6, 1.0, 2.6)
	d.position = pos
	d.rotation.y = randf() * TAU
	d.cull_mask = 1
	add_child(d)
	scorches.append(d)
	if scorches.size() > SCORCH_MAX:
		scorches.pop_front().queue_free()
	var t := d.create_tween()
	t.tween_interval(SCORCH_S * 0.6)
	t.tween_property(d, "modulate:a", 0.0, SCORCH_S * 0.4)


static func scorch() -> Texture2D:
	var g := Gradient.new()
	g.set_color(0, Color(0.04, 0.03, 0.02, 0.95))
	g.set_color(1, Color(0.1, 0.08, 0.05, 0.0))
	g.add_point(0.45, Color(0.06, 0.05, 0.03, 0.8))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = 128
	t.height = 128
	return t


func _process(delta: float) -> void:
	if not world:
		return
	for cat in since_lob:
		since_lob[cat] += delta
	for i in SiegeWorld.WALL_SEGMENTS:
		segments[i].visible = world.wall[i]
		ruins[i].visible = not world.wall[i]
	sync_mangonels()
	sync_barrels()
	sync_bombs(delta)


# A wreck lies burning for WRECK_S, then the field is empty until the catapult is redeployed elsewhere.
func sync_mangonels() -> void:
	var wind := clampf(world.period - Mangonel.SETTLE_S - Mangonel.SWING_S - 0.4, 0.3, Mangonel.WIND_MAX_S)
	for c: Dictionary in world.catapults:
		if not mangonels.has(c.id):
			mangonels[c.id] = Mangonel.new()
			add_child(mangonels[c.id])
		var m: Mangonel = mangonels[c.id]
		if c.hp > 0 and m.wreck > 0.0:
			m.wrecked(false)
		m.visible = c.hp > 0 or c.respawn_in > SiegeWorld.RESPAWN_S - WRECK_S
		if m.wreck > 0.0:
			continue
		m.position = c.pos
		m.rotation.y = -c.bearing
		m.animate(c.lob_in if world.auto else INF, since_lob.get(c.id, INF), wind)


func sync_barrels() -> void:
	while barrels.size() < world.barrels.size():
		var n := MeshInstance3D.new()
		n.mesh = barrel_mesh()
		n.material_override = SiegeLook.barrel()
		add_child(n)
		barrels.append(n)
	for i in barrels.size():
		barrels[i].visible = i < world.barrels.size() and (world.barrels[i].alive or world.barrels[i].boom_in > 0.0)
		if i < world.barrels.size():
			barrels[i].position = world.barrels[i].pos - Vector3(0, SiegeWorld.BARREL_H / 2.0, 0)
			barrels[i].rotation.y = i * 1.7


static var barrel_shape: ArrayMesh


static func barrel_mesh() -> ArrayMesh:
	if barrel_shape:
		return barrel_shape
	var r := SiegeWorld.BARREL_R
	var h := SiegeWorld.BARREL_H
	var profile := PackedVector2Array([Vector2(0.01, 0.0), Vector2(r * 0.86, 0.0)])
	for i in 9:
		var f := i / 8.0
		profile.append(Vector2(r * (0.86 + 0.14 * sin(PI * f)), h * f))
	profile.append(Vector2(0.01, h))
	barrel_shape = SiegeLook.lathe(profile, 18)
	return barrel_shape


func sync_bombs(delta: float) -> void:
	var live := {}
	for b: Dictionary in world.bombs:
		live[b.id] = true
		if not bombs.has(b.id):
			bombs[b.id] = SiegeBomb.new()
			add_child(bombs[b.id])
		bombs[b.id].show_bomb(b, delta)
	for id in bombs.keys():
		if live.has(id):
			continue
		bombs[id].queue_free()
		bombs.erase(id)
