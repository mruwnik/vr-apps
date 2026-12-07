class_name LullView
extends Node3D

# Draws the world; visuals only. Rebuilt on every level load, synced every physics frame.
# Dusk: a low sun ahead behind ink-wash ridges backlights the enemies, ink figures (figure.gd) with a hot rim and
# ember cracks that spread as they are hurt. Hits (fx.gd) play on the game clock. As time stops the world drains to
# cool grey (`lull_slow`, a global shader uniform) while enemies, shots, weapons and hits keep their heat, and the
# dust in the air stops with it.

const ENEMY_SHOT := Color(1.0, 0.72, 0.35)
const PLAYER_SHOT := Color(0.55, 0.95, 1.0)
const LOOKS := {
	"wood": {"color": Color(0.55, 0.36, 0.2), "rough": 0.8},
	"steel": {"color": Color(0.8, 0.83, 0.88), "rough": 0.25, "metal": 0.9},
	"grip": {"color": Color(0.12, 0.11, 0.12), "rough": 0.9},
	"metal": {"color": Color(0.27, 0.29, 0.33), "rough": 0.4, "metal": 0.7},
	"clay": {"color": Color(0.69, 0.35, 0.23), "rough": 0.95},
}
const SLAT_GAP := 0.14
const TRAIL_S := 0.05
const QUALITIES := ["low", "medium", "high"]
const MOTES := [150, 400, 800]
# The sun: azimuth from ahead (counter-clockwise, degrees) and elevation, low so figures walking in are backlit.
const SUN_AZ := 35.0
const SUN_EL := 11.0
const SUN := Color(1.0, 0.72, 0.5)
const SUN_STILL := Color(0.8, 0.84, 0.95)
const FOG := Color(0.72, 0.48, 0.44)
const FOG_STILL := Color(0.42, 0.46, 0.55)
# Hit flares on the figures: a damaging hit heats the body, a blocked one flashes its ward.
const FLARE := 1.5
const WARD := 1.0

var obstacle_nodes: Array[Node3D] = []
var enemy_nodes := {}
var item_nodes := {}
var shot_nodes: Array[Node3D] = []
var shard_mesh := MultiMeshInstance3D.new()
var level_root: Node3D
var materials := {}
var fx: LullFx
var motes := MultiMeshInstance3D.new()
var game_time := 0.0
var slow := 0.0
var drain := true
var world: LullWorld
var sun: DirectionalLight3D


func _ready() -> void:
	atmosphere()
	add_motes()
	var http := get_node_or_null("../Http")
	if http:
		http.route("/lull/look", lineup)


func environment() -> Environment:
	return (get_node("../WorldEnvironment") as WorldEnvironment).environment


func atmosphere() -> void:
	var env := environment()
	var sky := ShaderMaterial.new()
	sky.shader = preload("res://lull/sky.gdshader")
	env.sky.sky_material = sky
	env.sky.radiance_size = Sky.RADIANCE_SIZE_128
	env.adjustment_saturation = 1.0
	env.fog_light_color = FOG
	env.fog_density = 0.012
	env.fog_sky_affect = 0.0
	env.fog_sun_scatter = 0.25
	env.ambient_light_energy = 1.1
	env.glow_intensity = 0.6
	env.glow_bloom = 0.05
	sun = get_node_or_null("../Sun") as DirectionalLight3D
	if sun:
		var toward := Basis(Vector3.UP, deg_to_rad(SUN_AZ)) * Basis(Vector3.RIGHT, deg_to_rad(SUN_EL)) * Vector3.FORWARD
		sun.transform = Transform3D(Basis.looking_at(-toward, Vector3.UP), Vector3(0, 10, 0))
		sun.light_color = SUN
		sun.light_energy = 1.6


static func quality_setting() -> Dictionary:
	return {"key": "quality", "type": "choice", "label": "effects", "default": "medium", "group": "look", "options": QUALITIES}


# Particle counts, lights, crack shading, dust, MSAA and shadow splits. Takes effect on the next level load for the
# figures' materials; everything else at once.
func set_quality(name: String) -> void:
	var q := maxi(QUALITIES.find(name), 0)
	LullFx.quality = q
	if is_inside_tree():
		get_viewport().msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][q]
	if sun:
		sun.directional_shadow_mode = [DirectionalLight3D.SHADOW_ORTHOGONAL, DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS, DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS][q]
	if motes.multimesh:
		motes.multimesh.visible_instance_count = MOTES[q]


func build(w: LullWorld) -> void:
	world = w
	if level_root:
		level_root.free()
	level_root = Node3D.new()
	add_child(level_root)
	obstacle_nodes.clear()
	enemy_nodes.clear()
	item_nodes.clear()
	shot_nodes.clear()
	if world.level.is_empty():
		return
	add_floor(world.level.floor.size)
	for o in world.obstacles:
		var n := obstacle(o)
		obstacle_nodes.append(n)
		level_root.add_child(n)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = BoxMesh.new()
	mm.instance_count = LullWorld.SHARD_LIMIT
	mm.visible_instance_count = 0
	shard_mesh = MultiMeshInstance3D.new()
	shard_mesh.multimesh = mm
	shard_mesh.material_override = mat(Color.WHITE, 0.7, 0.0, true)
	level_root.add_child(shard_mesh)
	fx = LullFx.new()
	level_root.add_child(fx)
	warm_up()


# Every effect and a cut figure once, under the floor but in view, so their shaders compile at load rather than at
# the first hit.
func warm_up() -> void:
	var hidden := Vector3(0, -3.0, -6.0)
	for e in [{"blocked": true, "killed": false}, {"blocked": false, "killed": true}]:
		fx.hit(e.merged({"at": hidden, "normal": Vector3.UP, "energy": LullWorld.ENERGY_FULL, "vel": Vector3.FORWARD}))
	fx.sever(hidden, Vector3.UP)
	fx.spark(hidden, true)
	fx.step(0.05)
	var b := LullBody.new(LullCatalog.shared().bodies.values()[0])
	b.pose(Transform3D(Basis.IDENTITY, hidden), 0.0, 0.0, null, 0.0)
	var fig := LullFigure.new(b)
	fig.pose({"yaw": 0.0, "dead": false}, 0.0)
	var cut := b.parts.find_custom(func(p: Dictionary) -> bool: return p.sever)
	if cut >= 0:
		b.sever(cut)
		fig.pose({"yaw": 0.0, "dead": true}, 0.0)
	level_root.add_child(fig)
	get_tree().create_timer(1.0).timeout.connect(fig.queue_free)


func sync(world: LullWorld, events: Array[Dictionary], sim_dt: float, real_dt: float, scale: float) -> void:
	if level_root == null:
		return
	game_time += sim_dt
	for i in world.obstacles.size():
		obstacle_nodes[i].visible = not world.obstacles[i].broken
	for e in events:
		play(e)
	for e in world.enemies:
		if not enemy_nodes.has(e.id):
			enemy_nodes[e.id] = enemy(e)
			level_root.add_child(enemy_nodes[e.id])
		enemy_nodes[e.id].pose(e, sim_dt)
	for it in world.items:
		if not item_nodes.has(it.id):
			item_nodes[it.id] = item(it)
			level_root.add_child(item_nodes[it.id])
		item_nodes[it.id].global_transform = it.xf
	sync_shots(world)
	sync_shards(world)
	fx.step(sim_dt)
	time_look(scale, real_dt)


func play(e: Dictionary) -> void:
	match e.kind:
		"hit":
			fx.hit(e)
			var fig: LullFigure = enemy_nodes.get(e.id)
			if fig == null:
				return
			var s := LullFx.strength(e.energy)
			if e.blocked:
				fig.ward(WARD * s)
			else:
				fig.flare(1.0 + FLARE * s * (2.0 if e.killed else 1.0))
		"sever":
			fx.sever(e.at, e.normal)
		"spark":
			fx.spark(e.at, false)
		"deflect":
			fx.deflect(e.at)
		"crack":
			fx.spark(e.at, true)


# 0 running .. 1 stopped, eased so the drain only sets in toward a real stop and lifts as soon as you move.
func time_look(scale: float, real_dt: float) -> void:
	var want := 0.0 if not drain else 1.0 - smoothstep(0.08, 0.6, scale)
	slow = lerpf(slow, want, 1.0 - exp(-real_dt / 0.15))
	RenderingServer.global_shader_parameter_set("lull_slow", slow)
	RenderingServer.global_shader_parameter_set("lull_now", game_time)
	environment().fog_light_color = FOG.lerp(FOG_STILL, slow * 0.8)
	if sun:
		sun.light_color = SUN.lerp(SUN_STILL, slow * 0.75)


# Dust hanging in the air round the player, drifting on game time: it stops when time does.
func add_motes() -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var q := QuadMesh.new()
	q.size = Vector2(1, 1)
	mm.mesh = q
	mm.instance_count = MOTES[-1]
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for i in mm.instance_count:
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(rng.randf_range(-8, 8), rng.randf_range(0, 4), rng.randf_range(-8, 8))))
	mm.visible_instance_count = MOTES[1]
	motes.multimesh = mm
	var m := ShaderMaterial.new()
	m.shader = preload("res://lull/motes.gdshader")
	motes.material_override = m
	motes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	motes.custom_aabb = AABB(Vector3(-10, -1, -10), Vector3(20, 7, 20))
	add_child(motes)


# --- floor and obstacles ---

func add_floor(size: Array) -> void:
	var m := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(size[0], size[1])
	m.mesh = plane
	var sm := ShaderMaterial.new()
	sm.shader = preload("res://lull/floor.gdshader")
	sm.set_shader_parameter("half_size", Vector2(size[0], size[1]) / 2.0)
	m.material_override = sm
	level_root.add_child(m)


func obstacle(o: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.transform = o.xf
	var look: Dictionary = o.def.get("look", {})
	var color := Color(look.get("color", "#cccccc"))
	var size: Vector3 = o.half * 2.0
	match look.get("style", "block"):
		"slats":
			var n := maxi(int(size.x / SLAT_GAP), 1)
			for i in n + 1:
				root.add_child(box(Vector3(0.05, size.y, size.z), Vector3(-size.x / 2 + i * size.x / n, 0, 0), stone(color, 0.85)))
			for y in [-0.3, 0.3]:
				root.add_child(box(Vector3(size.x, 0.06, size.z * 0.6), Vector3(0, y * size.y, 0), stone(color.darkened(0.2), 0.85)))
		"foliage":
			var rng := RandomNumberGenerator.new()
			rng.seed = hash(o.xf.origin)
			for i in int(size.x * size.z * 12) + 6:
				var s := MeshInstance3D.new()
				var sphere := SphereMesh.new()
				var r := rng.randf_range(0.25, 0.45) * minf(size.y, maxf(size.z, 0.6))
				sphere.radius = r
				sphere.height = r * 2.0
				s.mesh = sphere
				s.material_override = stone(color.lightened(rng.randi_range(-3, 3) * 0.05), 0.95)
				s.position = Vector3(rng.randf_range(-0.5, 0.5) * size.x, rng.randf_range(-0.4, 0.3) * size.y, rng.randf_range(-0.4, 0.4) * size.z)
				root.add_child(s)
		"field":
			var m := mat(color, 0.2, 0.0, false, 0.18)
			m.emission_enabled = true
			m.emission = color
			m.emission_energy_multiplier = 0.6
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
			root.add_child(box(size, Vector3.ZERO, m))
			for x in [-0.5, 0.5]:
				root.add_child(box(Vector3(0.06, size.y, 0.06), Vector3(x * size.x, 0, 0), stone(Color(0.25, 0.25, 0.3), 0.4, 0.6)))
		"crate":
			root.add_child(box(size * 0.98, Vector3.ZERO, stone(color, 0.85)))
			var edge := stone(color.darkened(0.45), 0.85)
			for a in 3:
				for s1 in [-0.5, 0.5]:
					for s2 in [-0.5, 0.5]:
						var bar := size * 0.08
						bar[a] = size[a]
						var at := Vector3.ZERO
						at[(a + 1) % 3] = s1 * size[(a + 1) % 3]
						at[(a + 2) % 3] = s2 * size[(a + 2) % 3]
						root.add_child(box(bar, at, edge))
		"glass":
			var g := mat(color, 0.05, 0.0, false, 0.22)
			g.metallic_specular = 1.0
			root.add_child(box(size, Vector3.ZERO, g))
			for x in [-0.5, 0.5]:
				root.add_child(box(Vector3(0.05, size.y, maxf(size.z, 0.05)), Vector3(x * size.x, 0, 0), stone(Color(0.2, 0.2, 0.24), 0.4, 0.6)))
		_:
			root.add_child(box(size, Vector3.ZERO, stone(color, 0.9)))
	return root


# --- enemies ---

func enemy(e: Dictionary) -> LullFigure:
	return LullFigure.new(e.body)


# A capsule (along its local Y) stretched between a and b.
static func orient(m: Node3D, a: Vector3, b: Vector3) -> void:
	var y := b - a
	if y.length() < 1e-5:
		m.position = a
		return
	y = y.normalized()
	var x := y.cross(Vector3.FORWARD if absf(y.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT).normalized()
	m.transform = Transform3D(Basis(x, y, x.cross(y)), (a + b) / 2.0)


# --- items, shots, shards ---

func item(it: Dictionary) -> Node3D:
	var root := Node3D.new()
	for v in it.def.volumes:
		var m := MeshInstance3D.new()
		var cap := CapsuleMesh.new()
		cap.radius = v.r
		var a := LullGeom.vec3(v.a)
		var b := LullGeom.vec3(v.b)
		cap.height = a.distance_to(b) + 2.0 * v.r
		m.mesh = cap
		var look: Dictionary = LOOKS.get(v.get("look", "metal"), LOOKS.metal)
		m.material_override = mat(look.color, look.rough, look.get("metal", 0.0))
		orient(m, a, b)
		root.add_child(m)
	return root


func sync_shots(world: LullWorld) -> void:
	while shot_nodes.size() < world.projectiles.size():
		var n := MeshInstance3D.new()
		var cap := CapsuleMesh.new()
		cap.radius = 1.0
		cap.height = 2.0
		cap.radial_segments = 8
		cap.rings = 2
		n.mesh = cap
		level_root.add_child(n)
		shot_nodes.append(n)
	for i in shot_nodes.size():
		var n: MeshInstance3D = shot_nodes[i]
		n.visible = i < world.projectiles.size()
		if not n.visible:
			continue
		var p: Dictionary = world.projectiles[i]
		var player: bool = p.owner is String and p.owner == "player"
		var key := "shot_player" if player else "shot_enemy"
		if not materials.has(key):
			var m := mat(PLAYER_SHOT if player else ENEMY_SHOT, 0.2)
			m.emission_enabled = true
			m.emission = m.albedo_color
			m.emission_energy_multiplier = 4.0
			materials[key] = m
		n.material_override = materials[key]
		var tail: Vector3 = p.pos - p.vel * TRAIL_S
		orient(n, tail, p.pos)
		n.transform.basis = n.transform.basis.orthonormalized() * Basis.from_scale(Vector3(p.r, maxf(p.pos.distance_to(tail) / 2.0, p.r), p.r))


func sync_shards(world: LullWorld) -> void:
	var mm := shard_mesh.multimesh
	mm.visible_instance_count = world.shards.size()
	for i in world.shards.size():
		var s: Dictionary = world.shards[i]
		mm.set_instance_transform(i, Transform3D(s.basis.orthonormalized() * Basis.from_scale(s.size), s.pos))
		var look: Dictionary = world.cat.kinds[s.kind].get("look", {})
		mm.set_instance_color(i, Color(look.get("color", "#cccccc")))


func box(size: Vector3, at: Vector3, m: Material) -> MeshInstance3D:
	var n := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	n.mesh = b
	n.material_override = m
	n.position = at
	return n


func stone(color: Color, rough: float, metal := 0.0) -> ShaderMaterial:
	var key := "stone %s %s %s" % [color.to_html(), rough, metal]
	if not materials.has(key):
		var m := ShaderMaterial.new()
		m.shader = preload("res://lull/world.gdshader")
		m.set_shader_parameter("color", color)
		m.set_shader_parameter("rough", rough)
		m.set_shader_parameter("metal", metal)
		materials[key] = m
	return materials[key]


static func mat(color: Color, rough: float, metal := 0.0, vertex_color := false, alpha := 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(color, alpha)
	m.roughness = rough
	m.metallic = metal
	m.vertex_color_use_as_albedo = vertex_color
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m


# --- look review ---

# /lull/look?t=0.25&drain=1: a lineup facing the player 3 m out, struck once each then played on for t game seconds,
# frozen there for /snap (with time_min 0): a blocked hit, a hurt, a cut-off head, a cut-off arm, a shot kill.
# drain=0 shows the running-time colours; clean=1 hides the board, the rig's status label and
# chaperone and renders snaps at 960x540 (for screenshot.jpg).
func lineup(q: Dictionary) -> Dictionary:
	drain = q.get("drain", "1") == "1"
	var rig := get_node_or_null("../Rig")
	if rig and q.has("clean"):
		rig.status.visible = false
		rig.chaperone.visible = false
		rig.view.size = Vector2i(960, 540)
		get_parent().board.visible = false
	var hits := [["chest", "blunt", 1.5, 1.0], ["belly", "blunt", 4.0, 1.0], ["head", "edge", 8.0, 0.9],
			["upper_arm_l", "edge", 8.0, 0.9], ["chest", "bullet", 18.0, 0.05]]
	var spawns := []
	for i in hits.size():
		spawns.append({"body": "human", "ai": "brawler", "weapon": "club", "at": [(i - 2) * 1.1, -3.0], "yaw": 180, "walk": 0.0, "aim_s": 999.0})
	world.load_level({"name": "lineup", "floor": {"size": [20, 20]}, "player": {"at": [0, 0], "yaw": 0}, "obstacles": [], "items": [],
			"waves": [{"id": "look", "trigger": {"on": "start"}, "spawns": spawns}]})
	build(world)
	world.step(0.0, 1.0 / 90.0)
	for i in hits.size():
		var e: Dictionary = world.enemies[i]
		var part: int = e.body.part(hits[i][0])
		var p: Dictionary = e.body.parts[part]
		var n := Vector3(0.3, 0.2, 1.0).normalized()
		var at: Vector3 = (e.body.pos[p.a] + e.body.pos[p.b]) / 2.0 + n * p.r
		var v: Vector3 = Vector3(-1.0, -0.3, -0.4).normalized() * hits[i][2]
		world.hit(e, part, hits[i][1], v, hits[i][3], 1.0, {"at": at, "normal": n}, {"by": "player", "side": "right", "thrown": false})
	var dt := 1.0 / 90.0
	for k in int(float(q.get("t", 0.25)) / dt):
		world.step(dt, dt)
		sync(world, world.events, dt, dt, 0.0)
		world.events.clear()
	return {"enemies": world.enemies.map(func(e: Dictionary) -> String: return "%s %.1f/%.1f" % [e.state, e.health, e.max_health])}
