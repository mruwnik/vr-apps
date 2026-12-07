extends Node3D

# Ember (left) and tide (right): warm and cold, apart in hue and in lightness.
const LEFT := Color(1.0, 0.38, 0.06)
const RIGHT := Color(0.06, 0.78, 1.0)
const SLAB := Color(0.75, 0.25, 1.0)
const POP_IN_M := 4.0
const MISS := Color(1.0, 0.35, 0.3)

var world: SlashWorld
var spawn_m := 30.0
var nodes := {}
var stage := SlashStage.new()
var fx := SlashFx.new()
var cube := BoxMesh.new()
var ball := SphereMesh.new()
var block_mats := {"l": block_material(LEFT), "r": block_material(RIGHT)}
var bomb_mat := SlashStage.shader("bomb")
var slab_mat := SlashStage.shader("slab")
var showcase_root := Node3D.new()


func _ready() -> void:
	cube.size = Vector3.ONE * SlashSim.BOX_HALF * 2.0
	ball.radius = SlashSim.BOMB_HALF
	ball.height = SlashSim.BOMB_HALF * 2.0
	ball.radial_segments = 24
	ball.rings = 12
	slab_mat.set_shader_parameter("col", SLAB)
	add_child(stage)
	add_child(fx)
	var env: Environment = get_node("../WorldEnvironment").environment
	stage.dress(env, get_node("../Sun"))
	add_child(showcase_root)
	get_node("../Http").route("/showcase", showcase)
	prewarm.call_deferred()


static func block_material(color: Color) -> ShaderMaterial:
	var m := SlashStage.shader("block")
	m.set_shader_parameter("tint", color)
	m.set_shader_parameter("half_size", SlashSim.BOX_HALF)
	return m


func hand_color(hand: String) -> Color:
	return LEFT if hand == "l" else RIGHT


func effects(full: bool) -> void:
	stage.effects(full, get_node("../WorldEnvironment").environment)
	fx.full = full


# Builds one of everything out of sight at load, so no shader or pipeline compiles mid-song (a first cut hitched ~200 ms).
func prewarm() -> void:
	var out := Vector3(0.0, -20.0, -5.0)
	var items: Array[Node3D] = [make_note({"hand": "l", "dir": 0}), make_note({"hand": "r", "dir": -1}), make_bomb({}),
			make_slab({"kind": "wall", "col": 0, "width": 1, "t": 0.0, "beats": 1})]
	for n in items:
		showcase_root.add_child(n)
		n.position = out
	for hand: String in block_mats:
		fx.split(items[0 if hand == "l" else 1], block_mats[hand], hand_color(hand), {}, true, 0.0)
	items.pop_front()
	items.pop_front()
	await get_tree().create_timer(1.0).timeout
	for n in items:
		n.queue_free()


func hit_z() -> float:
	return world.stand_z + SlashSim.HIT_Z


static func arrow(dir: int) -> Vector2:
	return Vector2.ZERO if dir < 0 else SlashSim.DIRS[dir]


func make_note(n: Dictionary) -> Node3D:
	var m := MeshInstance3D.new()
	m.mesh = cube
	m.material_override = block_mats[n.hand]
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.set_instance_shader_parameter("arrow", arrow(n.dir))
	m.set_meta("item", n)
	return m


func make_bomb(_b: Dictionary) -> Node3D:
	var m := MeshInstance3D.new()
	m.mesh = ball
	m.material_override = bomb_mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return m


func slab_size(o: Dictionary) -> Vector3:
	var xs := SlashSim.slab_x_range(o)
	var low := 0.0 if o.kind == "wall" else SlashSim.CEILING_FROM
	var high := world.wall_top if o.kind == "wall" else SlashSim.CEILING_TOP
	return Vector3(xs.y - xs.x, high - low, world.depth(o))


func make_slab(o: Dictionary) -> Node3D:
	var m := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = slab_size(o)
	m.mesh = b
	m.material_override = slab_mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.set_instance_shader_parameter("size", b.size)
	return m


func slab_center(o: Dictionary, now: float) -> Vector3:
	var xs := SlashSim.slab_x_range(o)
	var low := 0.0 if o.kind == "wall" else SlashSim.CEILING_FROM
	var high := world.wall_top if o.kind == "wall" else SlashSim.CEILING_TOP
	return Vector3((xs.x + xs.y) / 2.0, (low + high) / 2.0, world.slab_front_z(o, now) - world.depth(o) / 2.0)


# One pooled node per live item: created as it comes into range, freed once cut or passed.
func refresh(now: float, phase: float, beat_s: float) -> void:
	stage.beat(phase, beat_s, world.block_m, hit_z())
	var seen := {}
	show_items("n", world.notes, world.next_note, seen, make_note, func(n: Dictionary) -> Vector3: return world.note_center(n, now))
	show_items("b", world.bombs, world.next_bomb, seen, make_bomb, func(b: Dictionary) -> Vector3: return world.note_center(b, now))
	show_items("o", world.obstacles, world.next_obstacle, seen, make_slab, func(o: Dictionary) -> Vector3: return slab_center(o, now))
	for key: String in nodes.keys():
		if seen.has(key):
			continue
		nodes[key].queue_free()
		nodes.erase(key)


func show_items(kind: String, items: Array[Dictionary], first: int, seen: Dictionary, make: Callable, place: Callable) -> void:
	var i := first
	while i < items.size():
		var item := items[i]
		var at: Vector3 = place.call(item)
		if at.z < -spawn_m - (world.depth(item) if item.has("beats") else 0.0):
			break
		i += 1
		if item.done:
			continue
		var key := "%s%d" % [kind, i]
		seen[key] = true
		if not nodes.has(key):
			nodes[key] = make.call(item)
			add_child(nodes[key])
		nodes[key].position = at
		nodes[key].scale = Vector3.ONE * clampf((spawn_m + at.z) / POP_IN_M, 0.01, 1.0) if kind != "o" else Vector3.ONE


# A judged block leaves its slot for the effects: split along the swing for a cut, a dull break for a bad hit.
# Anything that breaks the combo also flushes the causeway's edges red.
func react(e: Dictionary, motion: Dictionary) -> void:
	if e.kind != "cut":
		stage.hurt()
	if e.has("col"):
		var at := Vector3(SlashSim.cell_x(e.col), SlashSim.ROW_Y[e.row] + SlashSim.BOX_HALF + 0.1, hit_z())
		fx.pop(at, str(e.score) if e.kind == "cut" else e.why, hand_color(e.hand).lightened(0.4) if e.kind == "cut" else MISS)
	if not e.kind in ["cut", "bad"]:
		return
	var key := block_key(e)
	if key == "":
		return
	var block: MeshInstance3D = nodes[key]
	nodes.erase(key)
	fx.split(block, block_mats[block.get_meta("item").hand], hand_color(block.get_meta("item").hand), motion, e.kind == "cut", world.spd)


# The live block an event names: same hand (when given), cell, nearest the hit plane.
func block_key(e: Dictionary) -> String:
	var best := ""
	for key: String in nodes:
		if not key.begins_with("n"):
			continue
		var item: Dictionary = nodes[key].get_meta("item")
		if item.col != e.col or item.row != e.row or (e.has("hand") and item.hand != e.hand):
			continue
		if best == "" or absf(nodes[key].position.z - hit_z()) < absf(nodes[best].position.z - hit_z()):
			best = key
	return best


func clear() -> void:
	for n: Node3D in nodes.values():
		n.queue_free()
	nodes.clear()
	fx.clear()


# /showcase?z=-4[&cut=1&age=0.1][&off=1]: every arrow in both hands, a bomb and a wall at distance z, for snapshots.
# cut splits one more block and freezes the effects `age` seconds later.
func showcase(q: Dictionary) -> Dictionary:
	get_parent().stop()
	for c in showcase_root.get_children():
		c.queue_free()
	fx.clear()
	fx.process_mode = Node.PROCESS_MODE_INHERIT
	if q.has("off"):
		return {}
	var z := float(q.get("z", -4.0))
	for row in 2:
		var hand: String = ["l", "r"][row]
		for i in 9:
			var b := make_note({"hand": hand, "dir": i - 1 if i > 0 else -1})
			b.position = Vector3((i - 4) * 0.6, 1.9 - row * 0.6, z)
			showcase_root.add_child(b)
	var bomb := make_bomb({})
	bomb.position = Vector3(-0.6, 0.7, z)
	showcase_root.add_child(bomb)
	var wall := make_slab({"kind": "wall", "col": 3, "width": 1, "t": 0.0, "beats": 1})
	wall.position = Vector3(2.4, world.wall_top / 2.0, z - 1.0)
	showcase_root.add_child(wall)
	if not q.has("cut"):
		return {}
	var hand := str(q.get("hand", "r"))
	var cut := make_note({"hand": hand, "dir": 7})
	cut.position = Vector3(0.6, 0.7, z)
	showcase_root.add_child(cut)
	var at := cut.position
	fx.split(cut, block_mats[hand], hand_color(hand), {"vel": Vector3(5.0, -5.0, 0.0), "ring1": at + Vector3(0, 0, 0.9), "tip1": at}, true, 0.0)
	await get_tree().create_timer(float(q.get("age", 0.1))).timeout
	fx.process_mode = Node.PROCESS_MODE_DISABLED
	return {}
