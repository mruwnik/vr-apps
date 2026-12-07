extends Node3D
# Draws BeatshotWorld in the Mesa look: the stage around world.centre scrolled by the rail's travel, targets with
# their telegraphs and cover, obstacles, enemy bolts, and turns world.happened into effects timed by song time (a bullet lands at its `arrive`,
# a kill shatters then). Purely visual; the world's shapes decide every hit.

const QUALITIES := ["low", "medium", "high"]
const BAR_W := 4.0
const BAR_T := 0.3
const WALL_W := 2.2
const WALL_H := 2.6
const BOLT_R := 0.11
const NEAR_MISS_M := 2.5
const KILL_BUZZ_S := 0.08

var world: BeatshotWorld
var stage := BeatshotStage.new()
var fx := BeatshotFx.new()
var enemies := {}
var dying: Array[Dictionary] = []
var obstacles := {}
var bolts := {}
var covers := {}
var bolt_mesh := BeatshotLook.gem(BOLT_R, 4, 2)
var bolt_core := BeatshotLook.gem(BOLT_R * 0.55, 4, 2)
var bolt_mat := BeatshotLook.mat(BeatshotLook.MAGENTA, BeatshotLook.MAGENTA, 2.5, 0.0)
var hazard := BeatshotLook.live(BeatshotLook.MAGENTA, BeatshotLook.MAGENTA, 1.5)
var last_pulse := 0.0
var now := 0.0
var last_arrive := 0.0
var last_hand := ""
var showcase_root := Node3D.new()


func _ready() -> void:
	add_child(stage)
	add_child(fx)
	add_child(showcase_root)
	stage.dress(get_node("../WorldEnvironment").environment, get_node("../Sun"))
	fx.attach_head(get_node("../Rig").camera)
	get_node("../Http").route("/showcase", showcase)
	warm_up.call_deferred()


static func settings_schema() -> Array:
	return [{"key": "quality", "type": "choice", "label": "graphics", "default": "medium", "group": "look", "options": QUALITIES}]


# Low: no shadows, MSAA or sparks, few shards. Medium: sun shadows on the arena, 2x MSAA. High: 4x, two shadow
# splits, more of all. No glow at any level: on sunlit sand it only hazes everything, and it was most of high's cost.
func apply(values: Dictionary) -> void:
	var i := maxi(QUALITIES.find(values.get("quality", "medium")), 0)
	fx.quality = i
	var sun: DirectionalLight3D = get_node("../Sun")
	sun.shadow_enabled = i > 0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL if i < 2 else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 30.0
	get_viewport().msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][i]
	for p in get_tree().get_nodes_in_group("beatshot_guns"):
		p.lights = i > 0


# One of everything, in view but under the sand, so no shader compiles mid-song.
func warm_up() -> void:
	var out := Vector3(0, -3.2, -12.0)
	var q := fx.quality
	fx.quality = 2
	for kind: String in BeatshotSim.HIT_R:
		var e := BeatshotEnemy.new(kind, BeatshotLook.TEAL)
		showcase_root.add_child(e)
		e.show_at(out, Vector3.ZERO, out, 1.0, 1.0, 0.0)
		fx.shed(e.crack(), out)
	fx.shatter(out, [BeatshotLook.INDIGO, BeatshotLook.MAGENTA, BeatshotLook.TEAL], 10, 0.2, Vector3.ZERO, 3.0)
	fx.sparks(out, Vector3.UP, BeatshotLook.GOLD)
	fx.ring(out, BeatshotLook.GOLD, 1.0, 0.3, Basis.IDENTITY)
	fx.bullet(out, out + Vector3(0, 0, -5), now, now + 0.1, BeatshotLook.TEAL, true)
	fx.burst(out, BeatshotLook.CREAM, 1.0)
	for kind in BeatshotWorld.OBSTACLES:
		var o := make_obstacle({"kind": kind})
		o.position = out
		showcase_root.add_child(o)
	var bolt := make_bolt()
	bolt.position = out
	showcase_root.add_child(bolt)
	fx.quality = q
	get_tree().create_timer(1.0).timeout.connect(clear_showcase)


func clear_showcase() -> void:
	for n in showcase_root.get_children():
		n.queue_free()


func hand_colour(hand: String) -> Color:
	return BeatshotLook.TEAL if hand == "l" else BeatshotLook.GOLD


func head() -> Vector3:
	return get_parent().head()


func sync(pulse: float, t: float, delta: float) -> void:
	# The clock jumps back when a song starts: effects timed on the old clock would never come due.
	if t < now - 0.05:
		dying.clear()
		fx.drop_bullets()
	now = t
	if pulse > last_pulse + 0.5:
		stage.beat()
	last_pulse = pulse
	stage.position = world.centre
	stage.sync(pulse, world.travel, delta)
	sync_targets(pulse, delta)
	sync_obstacles()
	sync_bolts(delta)
	sync_covers()
	step_dying()
	fx.step(t, delta)


func sync_targets(pulse: float, delta: float) -> void:
	var live := {}
	for th in world.targets():
		live[th.id] = true
		if not enemies.has(th.id):
			enemies[th.id] = BeatshotEnemy.new(th.kind, hand_colour(th.hand))
			add_child(enemies[th.id])
		var u := clampf((now - th.appear_t) / maxf(th.t - th.appear_t, 0.001), 0.0, 1.0)
		enemies[th.id].show_at(th.pos, head(), th.land, u, pulse, delta)
	for id in enemies.keys():
		if live.has(id) or dying.any(func(d: Dictionary) -> bool: return d.id == id):
			continue
		enemies[id].queue_free()
		enemies.erase(id)


func sync_obstacles() -> void:
	var live := {}
	for th in world.things:
		if th.kind not in BeatshotWorld.OBSTACLES:
			continue
		live[th.id] = true
		if not obstacles.has(th.id):
			obstacles[th.id] = make_obstacle(th)
			add_child(obstacles[th.id])
		obstacles[th.id].position = th.pos
	for id in obstacles.keys():
		if not live.has(id):
			obstacles[id].queue_free()
			obstacles.erase(id)


# A bar is a slab from its height up, the duck line glowing; a wall covers one half of the way ahead, its inner edge
# (the lean line) glowing. Both come straight down -Z.
func make_obstacle(th: Dictionary) -> Node3D:
	var n := Node3D.new()
	var slab := BeatshotLook.mat(BeatshotLook.INDIGO, Color.BLACK, 0.0, 0.5)
	if th.kind == "bar":
		var y: float = th.get("y", 1.3)
		n.add_child(BeatshotLook.box(Vector3(BAR_W, BAR_T, 0.3), slab, Vector3(0, y + BAR_T / 2.0 + 0.04, 0)))
		n.add_child(BeatshotLook.box(Vector3(BAR_W, 0.06, 0.34), hazard, Vector3(0, y + 0.03, 0)))
		for side in [-1, 1]:
			n.add_child(BeatshotLook.box(Vector3(0.16, y + BAR_T, 0.16), slab, Vector3(side * BAR_W / 2.0, (y + BAR_T) / 2.0, 0)))
		return n
	var side := -1.0 if th.get("side", "l") == "l" else 1.0
	n.add_child(BeatshotLook.box(Vector3(WALL_W, WALL_H, 0.25), slab, Vector3(side * (WALL_W / 2.0 + 0.04), WALL_H / 2.0, 0)))
	n.add_child(BeatshotLook.box(Vector3(0.07, WALL_H, 0.29), hazard, Vector3(side * 0.035, WALL_H / 2.0, 0)))
	for k in 3:
		n.add_child(BeatshotLook.box(Vector3(WALL_W * 0.7, 0.05, 0.27), hazard, Vector3(side * (WALL_W * 0.55), 0.5 + k * 0.8, 0), Basis(Vector3.BACK, side * 0.5)))
	return n


func make_bolt() -> Node3D:
	var n := Node3D.new()
	n.add_child(BeatshotLook.part(bolt_mesh, bolt_mat))
	n.add_child(BeatshotLook.part(bolt_core, BeatshotLook.unshaded(Color(1, 0.9, 0.95))))
	var trail := BeatshotLook.part(BeatshotLook.prism(4, 0.0, BOLT_R * 0.8, 1.0), fx.glow(Color(BeatshotLook.MAGENTA, 0.5)))
	trail.name = "Trail"
	n.add_child(trail)
	for m: MeshInstance3D in n.get_children():
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return n


func sync_bolts(delta: float) -> void:
	var live := {}
	for b in world.bolts:
		live[b.id] = true
		if not bolts.has(b.id):
			bolts[b.id] = make_bolt()
			add_child(bolts[b.id])
		var n: Node3D = bolts[b.id]
		n.position = b.pos
		n.get_child(0).rotate_object_local(Vector3(0.3, 1, 0.2).normalized(), delta * 9.0)
		var v: Vector3 = b.vel
		BeatshotFx.place(n.get_node("Trail"), -v.normalized() * 0.9, -v.normalized() * 0.05, 1.0)
	for id in bolts.keys():
		if not live.has(id):
			bolts[id].queue_free()
			bolts.erase(id)


# A step-move target hides behind a sandstone pillar until it steps out; the pillar rides the rail with the level.
func sync_covers() -> void:
	var live := {}
	for th in world.targets():
		if not th.has("cover"):
			continue
		live[th.id] = true
		if not covers.has(th.id):
			covers[th.id] = make_cover()
			add_child(covers[th.id])
		covers[th.id].position = Vector3(th.cover.x, world.centre.y, th.cover.z)
	for id in covers.keys():
		if not live.has(id):
			covers[id].queue_free()
			covers.erase(id)


func make_cover() -> Node3D:
	var n := Node3D.new()
	var stone := BeatshotLook.mat(BeatshotLook.SAND.lerp(BeatshotLook.CLAY, 0.45))
	n.add_child(BeatshotLook.box(Vector3(1.0, 1.6, 0.7), stone, Vector3(0, 0.8, 0)))
	n.add_child(BeatshotLook.box(Vector3(1.15, 0.2, 0.85), BeatshotLook.mat(BeatshotLook.CREAM), Vector3(0, 1.7, 0)))
	n.add_child(BeatshotLook.box(Vector3(1.1, 0.12, 0.8), BeatshotLook.mat(BeatshotLook.CLAY), Vector3(0, 0.06, 0)))
	return n


func on_event(e: Dictionary) -> void:
	match e.kind:
		"shot":
			var to: Vector3 = e.to
			var ground := false
			var dir: Vector3 = (to - e.from).normalized()
			if not e.hit and dir.y < -0.01:
				var reach: float = (e.from.y - world.centre.y) / -dir.y
				if reach < e.from.distance_to(to):
					to = e.from + dir * reach
					ground = true
			var arrive: float = now + (e.from.distance_to(to) / BeatshotSim.BULLET_SPEED)
			last_arrive = e.arrive
			last_hand = e.hand
			fx.bullet(e.from + dir * BeatshotGun.MUZZLE_M, to, now, e.arrive if e.hit else arrive, hand_colour(e.hand), ground)
			if not e.hit:
				near_miss(e.from, to, e.hand)
		"kill":
			dying.append(e.merged({"at": e.get("at", now), "hand": last_hand}))
		"hit":
			if enemies.has(e.id):
				dying.append({"kind": "crack", "id": e.id, "pos": e.pos, "at": last_arrive})
		"wrong_hand":
			var needs: Color = enemies[e.id].hand_colour if enemies.has(e.id) else BeatshotLook.CREAM
			fx.sparks(e.pos, (head() - e.pos), Color(0.7, 0.7, 0.75), 0.6)
			fx.pop(e.pos + Vector3(0, 0.6, 0), "WRONG GUN", needs, 0.8)
		"fire":
			fx.sparks(e.pos, (head() - e.pos), BeatshotLook.MAGENTA, 0.4)
			fx.ring(e.pos, BeatshotLook.MAGENTA, 0.5, 0.2, Basis.looking_at((head() - e.pos).normalized()) * Basis(Vector3.RIGHT, PI / 2.0))
		"escape":
			if enemies.has(e.id):
				fx.shatter(e.pos, [BeatshotLook.INDIGO], 4, 0.12, Vector3(0, 3.0, 0), 1.0)
		"hurt":
			fx.hurt()
		"spawn":
			if e.target.get("move", "") == "rise":
				var ground := Vector3(e.target.land.x, world.centre.y + 0.05, e.target.land.z)
				fx.sparks(ground, Vector3.UP, BeatshotLook.SAND, 1.0)
				fx.ring(ground, BeatshotLook.SAND.lightened(0.3), 1.2, 0.4, Basis.IDENTITY)


# The kill lands in the hand that shot it as a second, stronger kick than the trigger's.
func buzz(hand: String) -> void:
	var rig: Node = get_node("../Rig")
	if hand in ["l", "r"]:
		rig.pulse(rig.left if hand == "l" else rig.right, 1.0, KILL_BUZZ_S)


# A miss shows where it went: where the bullet passed the target it came closest to, a ring and MISS, so you can see
# how far off and which way. Far from every target it shows nothing more than the bullet (and sand if it hit the floor).
func near_miss(from: Vector3, to: Vector3, hand: String) -> void:
	var best := NEAR_MISS_M
	var at := Vector3.ZERO
	for th in world.targets():
		var p := Geometry3D.get_closest_point_to_segment(th.pos, from, to)
		var d: float = p.distance_to(th.pos) - BeatshotSim.HIT_R[th.kind]
		if d < best:
			best = d
			at = p
	if best >= NEAR_MISS_M:
		return
	var facing := Basis.looking_at((head() - at).normalized()) * Basis(Vector3.RIGHT, PI / 2.0)
	fx.ring(at, hand_colour(hand), 0.6, 0.6, facing)
	fx.pop(at + Vector3(0, 0.3, 0), "MISS", BeatshotLook.CREAM, 0.8)


# Kills and cracks wait for their bullet; then the target breaks on the beat it was shot.
func step_dying() -> void:
	var due := dying.filter(func(d: Dictionary) -> bool: return now >= d.at)
	dying = dying.filter(func(d: Dictionary) -> bool: return now < d.at)
	for d in due:
		var en: BeatshotEnemy = enemies.get(d.id)
		var at: Vector3 = en.global_position if en else d.pos
		if d.kind == "crack":
			if en:
				fx.shed(en.crack(), at)
			fx.sparks(at, head() - at, BeatshotLook.CREAM, 0.8)
			continue
		var colour := en.hand_colour if en else BeatshotLook.CREAM
		var size: float = BeatshotSim.HIT_R.get(en.kind if en else "drone", 0.35)
		buzz(d.get("hand", ""))
		fx.burst(at, colour.lightened(0.5), size * 2.2)
		fx.shatter(at, [BeatshotLook.INDIGO, BeatshotLook.MAGENTA, colour], 12, size * 0.5, Vector3(0, 1.5, 0) + (at - head()).normalized() * 2.0, 4.5)
		fx.sparks(at, Vector3.UP, colour)
		fx.ring(at, colour, size * 4.0, 0.35, Basis.looking_at((head() - at).normalized()) * Basis(Vector3.RIGHT, PI / 2.0))
		var timing: String = d.get("timing", "on")
		var text := "%d%s%s" % [d.points, "" if d.mult == 1 else " x%d" % d.mult, "" if timing == "on" else "\n" + timing.to_upper()]
		fx.pop(at + Vector3(0, size + 0.3, 0), text, colour.lightened(0.3) if timing == "on" else BeatshotLook.CREAM)
		if en:
			en.queue_free()
			enemies.erase(d.id)


# /showcase?on=1 stands one of everything in a row 4 m ahead of the stance for snapshots; on=0 clears it.
func showcase(q: Dictionary) -> Dictionary:
	clear_showcase()
	if q.get("on", "1") == "0":
		return {"showcase": false}
	var x := -2.4
	for kind: String in BeatshotSim.HIT_R:
		for hand in ["l", "r"]:
			var e := BeatshotEnemy.new(kind, hand_colour(hand))
			showcase_root.add_child(e)
			var y := 1.5 if kind == "gunner" else 1.3 + (0.6 if kind == "drone" else 0.0)
			var pos := Vector3(x, y, -4.0)
			e.show_at(pos, Vector3(0, 1.6, 0), pos, 1.0 if hand == "l" else 0.4, 0.0, 0.0)
			if kind == "heavy" and hand == "r":
				e.crack()
			x += 0.95
	var bolt := make_bolt()
	bolt.position = Vector3(1.0, 1.5, -2.0)
	showcase_root.add_child(bolt)
	for side in [-1, 1]:
		var gun := BeatshotGun.new(BeatshotLook.TEAL if side < 0 else BeatshotLook.GOLD)
		gun.position = Vector3(side * 0.16, 1.45, -0.55)
		gun.rotation = Vector3(0.05, side * -0.25, 0)
		showcase_root.add_child(gun)
		if side > 0 and q.get("fire", "0") == "1":
			gun.fire()
	return {"showcase": true}
