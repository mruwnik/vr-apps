extends Node3D

const GROUND := Color(0.1, 0.13, 0.12)
const STONE := Color(0.32, 0.33, 0.36)
const IRON := Color(0.12, 0.12, 0.14)
const GHOST := Color(0.75, 0.88, 1.0)
const CORE := Color(1.0, 0.55, 0.15)
const WISP := Color(0.7, 0.4, 1.0)
const REFLECTED := Color(0.3, 1.0, 0.9)
const HAND := Color(0.9, 0.95, 1.0)
const FLASH := Color(1.0, 0.05, 0.05)
const LIT_ALPHA := 0.75
const DARK_ALPHA := 0.16
const LIT_EDGE_M := 1.0
const FLASH_S := 0.35
const GRAVES := 28

var world: GhostWorld
var lantern: Node3D
var ghosts := {}
var missiles := {}
var flash_mat := glow(Color(FLASH, 0.0))
var core_mat := glow(CORE)
var core_dim := glow(Color(CORE, 0.3))
var missile_mat := glow(WISP)
var reflected_mat := glow(REFLECTED)


static func flat(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	return m


static func glow(color: Color) -> StandardMaterial3D:
	var m := flat(color)
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA if color.a < 1.0 else BaseMaterial3D.TRANSPARENCY_DISABLED
	return m


static func sphere(radius: float, mat: Material) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = 2.0 * radius
	mesh.material = mat
	var n := MeshInstance3D.new()
	n.mesh = mesh
	return n


func _ready() -> void:
	var ground := PlaneMesh.new()
	ground.size = Vector2(200.0, 200.0)
	ground.material = flat(GROUND)
	var g := MeshInstance3D.new()
	g.mesh = ground
	add_child(g)
	build_graves()


# The hit flash is a red film in front of the eyes.
func attach_flash(camera: Node3D) -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(3.0, 3.0)
	flash_mat.render_priority = 10
	flash_mat.no_depth_test = true
	quad.material = flash_mat
	var f := MeshInstance3D.new()
	f.mesh = quad
	f.position = Vector3(0.0, 0.0, -0.3)
	camera.add_child(f)


func build_graves() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in GRAVES:
		var a := rng.randf() * TAU
		var d := rng.randf_range(4.0, 22.0)
		var size := Vector3(rng.randf_range(0.4, 0.7), rng.randf_range(0.6, 1.4), 0.12)
		var mesh := BoxMesh.new()
		mesh.size = size
		mesh.material = flat(STONE if i % 5 else IRON)
		var n := MeshInstance3D.new()
		n.mesh = mesh
		n.position = Vector3(sin(a) * d, size.y / 2.0, -cos(a) * d)
		n.rotation.y = rng.randf_range(-0.4, 0.4)
		add_child(n)


func play(events: Array) -> void:
	for e: Dictionary in events:
		if e.kind == "hurt":
			flash()


func flash() -> void:
	var t := create_tween()
	t.tween_property(flash_mat, "albedo_color:a", 0.5, 0.03)
	t.tween_property(flash_mat, "albedo_color:a", 0.0, FLASH_S)


func ghost_node() -> Dictionary:
	var root := Node3D.new()
	var mat := glow(Color(GHOST, DARK_ALPHA))
	var body := CapsuleMesh.new()
	body.radius = GhostSim.BODY_R
	body.height = 1.8
	body.material = mat
	var b := MeshInstance3D.new()
	b.mesh = body
	b.position = Vector3(0.0, 0.9, 0.0)
	root.add_child(b)
	var core := sphere(GhostSim.CORE_R, core_dim)
	core.position = Vector3(0.0, GhostSim.CORE_Y, 0.0)
	root.add_child(core)
	var hand := sphere(0.07, glow(HAND))
	root.add_child(hand)
	add_child(root)
	return {"root": root, "mat": mat, "core": core, "hand": hand}


func lit(p: Vector3) -> float:
	return clampf(1.0 - (p.distance_to(lantern.global_position) - GhostSim.LANTERN_M) / LIT_EDGE_M, 0.0, 1.0)


func _process(_delta: float) -> void:
	sync_ghosts()
	sync_missiles()


func sync_ghosts() -> void:
	var live := {}
	for g: Dictionary in world.ghosts:
		live[g.id] = true
		if not ghosts.has(g.id):
			ghosts[g.id] = ghost_node()
		var n: Dictionary = ghosts[g.id]
		var facing := Vector3(world.player.x - g.pos.x, 0.0, world.player.z - g.pos.z)
		n.root.position = g.pos
		n.root.rotation.y = atan2(-facing.x, -facing.z)
		n.mat.albedo_color.a = lerpf(DARK_ALPHA, LIT_ALPHA, lit(g.pos + Vector3(0.0, 1.0, 0.0)))
		n.core.material_override = core_mat if g.phase == "reel" else core_dim
		n.hand.visible = g.phase in ["telegraph", "swing"]
		if n.hand.visible:
			var f := 0.0 if g.phase == "telegraph" else clampf(g.t / GhostWorld.SWING_S, 0.0, 1.0)
			n.hand.global_position = g.strike[0].lerp(g.strike[1], f)
	prune(ghosts, live)


func sync_missiles() -> void:
	var live := {}
	for m: Dictionary in world.missiles:
		live[m.id] = true
		if not missiles.has(m.id):
			missiles[m.id] = sphere(GhostSim.MISSILE_R, missile_mat)
			add_child(missiles[m.id])
		missiles[m.id].position = m.pos
		missiles[m.id].material_override = reflected_mat if m.reflected else missile_mat
	prune(missiles, live)


func prune(nodes: Dictionary, live: Dictionary) -> void:
	for id in nodes.keys():
		if live.has(id):
			continue
		var n: Variant = nodes[id]
		(n.root if n is Dictionary else n).queue_free()
		nodes.erase(id)
