class_name GhostView
extends Node3D

const GROUND := Color(0.1, 0.13, 0.12)
const STONE := Color(0.32, 0.33, 0.36)
const IRON := Color(0.12, 0.12, 0.14)
const GHOST := Color(0.75, 0.88, 1.0)
const CORE := Color(1.0, 0.55, 0.15)
const WISP := Color(0.7, 0.4, 1.0)
const REFLECTED := Color(0.3, 1.0, 0.9)
const HAND := Color(0.9, 0.95, 1.0)
const WARN := Color(1.0, 0.45, 0.05)
const STRIKE := Color(1.0, 0.95, 0.3)
const HURT := Color(1.0, 0.15, 0.1)
const EYE := Color(0.25, 0.3, 0.45)
const FLASH := Color(1.0, 0.05, 0.05)
const LIT_ALPHA := 0.75
const DARK_ALPHA := 0.16
const LIT_EDGE_M := 1.0
const FLASH_S := 0.35
const GRAVES := 28
const SHOULDER_Y := 1.4
const SHOULDER_W := 0.3
const ARM_LEN := 0.65
const ARM_R := 0.06
const FIST_R := 0.11
# The wind-up hand sits this far back and up from where the strike starts, so the swing reads as coming from it.
const WINDUP_BACK := 0.1
const WINDUP_UP := 0.12
# Share of the telegraph the arm takes to rise; it then holds, heating up, until the swing.
const RAISE_SHARE := 0.6
const TRAIL_R := 0.025
const BURST_S := 0.3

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


static func capsule(radius: float, height: float, mat: Material) -> MeshInstance3D:
	var mesh := CapsuleMesh.new()
	mesh.radius = radius
	mesh.height = height
	mesh.material = mat
	var n := MeshInstance3D.new()
	n.mesh = mesh
	return n


# Where a ghost's striking arm is: shoulder, hand and heat (0 at rest, 1 while the strike can be parried).
static func arm_pose(g: Dictionary, telegraph_s: float) -> Dictionary:
	var side: Vector3 = g.strike[0] - g.strike[1]
	side.y = 0.0
	side = side.normalized()
	var shoulder: Vector3 = g.pos + Vector3(0.0, SHOULDER_Y, 0.0) + side * SHOULDER_W
	var rest := shoulder + Vector3.DOWN * ARM_LEN
	var windup: Vector3 = g.strike[0] + side * WINDUP_BACK + Vector3.UP * WINDUP_UP
	match g.phase:
		"telegraph":
			var f := clampf(g.t / telegraph_s, 0.0, 1.0)
			return {"shoulder": shoulder, "hand": rest.lerp(windup, smoothstep(0.0, RAISE_SHARE, f)), "heat": 0.2 + 0.6 * f}
		"swing":
			var f := clampf(g.t / GhostWorld.SWING_S, 0.0, 1.0)
			return {"shoulder": shoulder, "hand": windup.lerp(g.strike[1], f), "heat": 1.0}
	return {"shoulder": shoulder, "hand": rest, "heat": 0.0}


static func strike_outcome(was: String, now: String) -> String:
	if was != "swing" or now == "swing":
		return ""
	return "parry" if now == "reel" else "hit"


static func place_between(n: Node3D, a: Vector3, b: Vector3) -> void:
	var d := b - a
	var up := d.normalized() if d.length() > 1e-4 else Vector3.UP
	var x := up.cross(Vector3.FORWARD if absf(up.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT).normalized()
	n.global_transform = Transform3D(Basis(x, up, x.cross(up)).scaled(Vector3(1.0, maxf(d.length(), 1e-3), 1.0)), (a + b) / 2.0)


func ghost_node() -> Dictionary:
	var root := Node3D.new()
	var mat := glow(Color(GHOST, DARK_ALPHA))
	var b := capsule(GhostSim.BODY_R, 1.8, mat)
	b.position = Vector3(0.0, 0.9, 0.0)
	root.add_child(b)
	var core := sphere(GhostSim.CORE_R, core_dim)
	core.position = Vector3(0.0, GhostSim.CORE_Y, 0.0)
	root.add_child(core)
	var eye_mat := glow(EYE)
	for x in [-0.1, 0.1]:
		var eye := sphere(0.05, eye_mat)
		eye.position = Vector3(x, 1.6, -GhostSim.BODY_R + 0.04)
		eye.scale = Vector3(1.0, 1.4, 0.6)
		root.add_child(eye)
	var arm_mat := glow(Color(GHOST, LIT_ALPHA))
	var other := capsule(ARM_R, 1.0, mat)
	root.add_child(other)
	# Arm and trail are unit-long along Y and stretched between their ends each frame.
	var arm := capsule(ARM_R, 1.0, arm_mat)
	add_child(arm)
	var fist_mat := glow(HAND)
	var fist := sphere(FIST_R, fist_mat)
	add_child(fist)
	var trail_mat := glow(Color(WARN, 0.0))
	var trail := capsule(TRAIL_R, 1.0, trail_mat)
	add_child(trail)
	add_child(root)
	return {"root": root, "mat": mat, "core": core, "eye_mat": eye_mat, "other": other, "arm": arm, "arm_mat": arm_mat,
			"fist": fist, "fist_mat": fist_mat, "trail": trail, "trail_mat": trail_mat, "phase": "drift"}


# A ball of light that swells and fades where a strike was parried (cyan) or landed (red).
func burst(at: Vector3, color: Color) -> void:
	var mat := glow(Color(color, 0.9))
	var b := sphere(0.15, mat)
	add_child(b)
	b.global_position = at
	var t := create_tween().set_parallel()
	t.tween_property(b, "scale", Vector3.ONE * 4.0, BURST_S)
	t.tween_property(mat, "albedo_color:a", 0.0, BURST_S)
	t.chain().tween_callback(b.queue_free)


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
		sync_arm(g, n)
	prune(ghosts, live)


func sync_arm(g: Dictionary, n: Dictionary) -> void:
	var outcome := strike_outcome(n.phase, g.phase)
	if outcome != "":
		burst(n.fist.global_position, REFLECTED if outcome == "parry" else HURT)
	n.phase = g.phase
	var tele := GhostSim.telegraph_s(world.telegraph_base, world.wave)
	var pose := arm_pose(g, tele)
	place_between(n.arm, pose.shoulder, pose.hand)
	n.fist.global_position = pose.hand
	var other_shoulder: Vector3 = 2.0 * Vector3(g.pos.x, pose.shoulder.y, g.pos.z) - pose.shoulder
	place_between(n.other, other_shoulder, other_shoulder + Vector3.DOWN * ARM_LEN)
	var heat: float = pose.heat
	var hot := STRIKE if g.phase == "swing" else HAND.lerp(WARN, heat)
	n.fist_mat.albedo_color = hot
	n.arm_mat.albedo_color = Color(GHOST.lerp(hot, heat), lerpf(n.mat.albedo_color.a, 0.9, heat))
	n.eye_mat.albedo_color = EYE.lerp(HURT, heat)
	var striking: bool = g.phase in ["telegraph", "swing"]
	n.trail.visible = striking
	if striking:
		place_between(n.trail, g.strike[0], g.strike[1])
		n.trail_mat.albedo_color = Color(hot, 0.15 + 0.45 * heat)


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
		var parts: Array = [n.root, n.arm, n.fist, n.trail] if n is Dictionary else [n]
		for p: Node in parts:
			p.queue_free()
		nodes.erase(id)
