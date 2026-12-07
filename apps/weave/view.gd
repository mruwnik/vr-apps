extends Node3D
# Draws WeaveWorld in the basalt-night look and turns world.happened into effects timed by song time (a kill shows
# when the player's bullet arrives). Purely visual; the world's shapes decide every hit.

const QUALITIES := ["low", "medium", "high"]
const BAR_W := 5.0
const BAR_T := 0.35
const WALL_W := 3.0
const WALL_H := 3.2
const NEAR_MISS_M := 2.0
const KILL_BUZZ_S := 0.07
const HURT_BUZZ_S := 0.25
const CLOSE_BUZZ_S := 0.03
# Bullets brighten as they come: from FAR_GLOW at their enemy to full at the head plane.
const FAR_GLOW := 0.55
const HALO_M := 0.45

var world: WeaveWorld
var stage := WeaveStage.new()
var fx := WeaveFx.new()
var enemies := {}
var dying: Array[Dictionary] = []
var obstacles := {}
var bullets := {}
var bullet_core := WeaveLook.gem(WeaveSim.BULLET_R * 0.7, 6, 3)
var bullet_shell := WeaveLook.gem(WeaveSim.BULLET_R * 1.6, 6, 3)
var bullet_halo := QuadMesh.new()
var bullet_trail := WeaveLook.prism(6, 0.0, 1.0, 1.0)
var core_mat := WeaveLook.unshaded(WeaveLook.HOT, false, 1.8)
var shell_mat := WeaveLook.unshaded(Color(WeaveLook.EMBER, 0.8), true, 1.4)
var trail_mat := WeaveLook.unshaded(Color(WeaveLook.EMBER, 0.4), true, 1.3)
var halo_mat := halo_material()
var hazard := WeaveLook.live(WeaveLook.EMBER, WeaveLook.EMBER, 2.0)
var slab := WeaveLook.mat(WeaveLook.SLATE, Color.BLACK, 0.0, 0.5, WeaveLook.EMBER * 0.7)
var last_pulse := 0.0
var now := 0.0
var showcase_root := Node3D.new()


func _ready() -> void:
	add_child(stage)
	add_child(fx)
	add_child(showcase_root)
	stage.dress(get_node("../WorldEnvironment").environment, get_node("../Moon"))
	fx.attach_head(rig().camera)
	get_node("../Http").route("/showcase", showcase)
	warm_up.call_deferred()


func rig() -> Node:
	return get_node("../Rig")


static func settings_schema() -> Array:
	return [{"key": "quality", "type": "choice", "label": "graphics", "default": "medium", "group": "look", "options": QUALITIES}]


# Low: no MSAA, no sparks. Medium: 2x MSAA. High: 4x MSAA, more of all, and glow (2-3 ms at 2448x2448, so not
# below high: the bullets' halos already make them burn).
func apply(values: Dictionary) -> void:
	var i := maxi(QUALITIES.find(values.get("quality", "medium")), 0)
	fx.quality = i
	var env: Environment = get_node("../WorldEnvironment").environment
	env.glow_enabled = i > 1
	RenderingServer.environment_glow_set_use_bicubic_upscale(false)
	env.glow_intensity = 0.5
	env.glow_bloom = 0.0
	env.glow_hdr_threshold = 1.2
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	for k in 7:
		env.set_glow_level(k, k in [2, 3, 4])
	get_viewport().msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][i]


# One of everything, under the causeway, so no shader compiles mid-song.
func warm_up() -> void:
	var out := Vector3(0, -2.0, -10.0)
	var q := fx.quality
	fx.quality = 2
	for kind: String in WeaveSim.HIT_R:
		var e := WeaveEnemy.new(kind)
		showcase_root.add_child(e)
		e.show_at(out, Vector3.ZERO, null, 1.0, 1.0, 0.0)
		fx.shed(e.crack(), out)
	fx.shatter(out, [WeaveLook.OBSIDIAN, WeaveLook.EMBER, WeaveLook.LILAC], 10, 0.2, Vector3.ZERO, 3.0)
	fx.sparks(out, Vector3.UP, WeaveLook.EMBER)
	fx.ring(out, WeaveLook.MINT, 1.0, 0.3, Basis.IDENTITY)
	fx.burst(out, WeaveLook.MINT, 1.0)
	fx.tracer(out, out + Vector3(0, 0, -5), now, now + 0.1, WeaveLook.MINT)
	fx.pop(out, "50", WeaveLook.CREAM)
	for kind in WeaveWorld.OBSTACLES:
		var o := make_obstacle({"kind": kind, "y": 0.0, "side": "l", "x": 0.0}, out)
		showcase_root.add_child(o)
	var b := make_bullet()
	b.position = out
	showcase_root.add_child(b)
	fx.quality = q
	get_tree().create_timer(1.0).timeout.connect(clear_showcase)


func clear_showcase() -> void:
	for n in showcase_root.get_children():
		n.queue_free()


func hand_colour(hand: String) -> Color:
	return WeaveLook.MINT if hand == "l" else WeaveLook.ICE


func head() -> Vector3:
	return get_parent().head()


func sync(pulse: float, t: float, delta: float) -> void:
	# The clock jumps back when a song starts: effects timed on the old clock would never come due.
	if t < now - 0.05:
		dying.clear()
		fx.drop_tracers()
	now = t
	if pulse > last_pulse + 0.5:
		stage.beat()
	last_pulse = pulse
	stage.position = Vector3(world.stance.x, 0, world.stance.z)
	stage.sync(world.travel, delta)
	sync_enemies(delta)
	sync_obstacles()
	sync_bullets()
	step_dying()
	fx.step(t, delta)


# The visor charges over the beat before each bullet, and the gun arm points where that bullet will go.
func sync_enemies(delta: float) -> void:
	var live := {}
	for th in world.enemies():
		live[th.id] = true
		if not enemies.has(th.id):
			enemies[th.id] = WeaveEnemy.new(th.kind)
			add_child(enemies[th.id])
		var shots: Array = th.get("shots", [])
		var charge := 0.0
		var aim: Variant = null
		if th.fired < shots.size():
			var s: Dictionary = shots[th.fired]
			charge = clampf(1.0 - (s.t - now) / world.beat_s, 0.0, 1.0)
			aim = world.stance + WeaveSim.bullet_to(s)
		var u := clampf((now - th.appear_t) / maxf(th.t - th.appear_t, 0.001), 0.0, 1.0)
		enemies[th.id].show_at(th.pos, head(), aim, u, charge, delta)
	for id in enemies.keys():
		if live.has(id) or dying.any(func(d: Dictionary) -> bool: return d.id == id):
			continue
		enemies[id].queue_free()
		enemies.erase(id)


func sync_obstacles() -> void:
	var live := {}
	for th in world.obstacles():
		live[th.id] = true
		if not obstacles.has(th.id):
			obstacles[th.id] = make_obstacle(th, Vector3.ZERO)
			add_child(obstacles[th.id])
		obstacles[th.id].position = th.pos
	for id in obstacles.keys():
		if not live.has(id):
			obstacles[id].queue_free()
			obstacles.erase(id)


# A bar is a basalt beam whose underside (the duck line) burns ember; a wall is a slab over one half of the way
# with its inner edge (the lean line) burning. Both sit at the stance's height and side, as the world judges them.
func make_obstacle(th: Dictionary, at: Vector3) -> Node3D:
	var n := Node3D.new()
	n.position = at
	if th.kind == "bar":
		var y: float = world.stance.y + th.y
		n.add_child(WeaveLook.box(Vector3(BAR_W, BAR_T, 0.4), slab, Vector3(0, y + BAR_T / 2.0 + 0.03, 0)))
		n.add_child(WeaveLook.box(Vector3(BAR_W, 0.05, 0.44), hazard, Vector3(0, y + 0.025, 0)))
		for side in [-1, 1]:
			n.add_child(WeaveLook.part(WeaveLook.prism(6, 0.22, 0.22, y + BAR_T), slab, Vector3(side * BAR_W / 2.0, (y + BAR_T) / 2.0, 0)))
		return n
	var side := -1.0 if th.side == "l" else 1.0
	var edge: float = th.x
	n.add_child(WeaveLook.box(Vector3(WALL_W, WALL_H, 0.3), slab, Vector3(edge + side * (WALL_W / 2.0 + 0.03), WALL_H / 2.0, 0)))
	n.add_child(WeaveLook.box(Vector3(0.06, WALL_H, 0.34), hazard, Vector3(edge + side * 0.03, WALL_H / 2.0, 0)))
	for k in 3:
		n.add_child(WeaveLook.box(Vector3(WALL_W * 0.8, 0.04, 0.32), hazard, Vector3(edge + side * WALL_W * 0.5, 0.6 + k * 0.9, 0), Basis(Vector3.BACK, side * 0.45)))
	return n


# A soft round glow that always faces the eye, so a bullet reads as a burning ball even far off and with glow off.
static func halo_material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = preload("res://weave/halo.gdshader")
	m.set_shader_parameter("tint", WeaveLook.EMBER)
	return m


func make_bullet() -> Node3D:
	var n := Node3D.new()
	n.add_child(WeaveLook.part(bullet_core, core_mat))
	n.add_child(WeaveLook.part(bullet_shell, shell_mat))
	bullet_halo.size = Vector2.ONE * HALO_M
	n.add_child(WeaveLook.part(bullet_halo, halo_mat))
	var trail := WeaveLook.part(bullet_trail, trail_mat)
	trail.name = "Trail"
	n.add_child(trail)
	return n


func sync_bullets() -> void:
	var live := {}
	for b in world.bullets:
		live[b.id] = true
		if not bullets.has(b.id):
			bullets[b.id] = make_bullet()
			add_child(bullets[b.id])
		var n: Node3D = bullets[b.id]
		n.position = b.pos
		var dir: Vector3 = (b.to - b.from).normalized()
		var f := clampf((now - b.fire_t) / (b.at - b.fire_t), 0.0, 1.0)
		var s := lerpf(FAR_GLOW, 1.0, f) * (1.0 + 0.15 * sin(now * 40.0))
		n.get_child(1).scale = Vector3.ONE * s
		WeaveFx.place(n.get_node("Trail"), -dir * minf(1.2, b.pos.distance_to(b.from)), -dir * 0.02, WeaveSim.BULLET_R * 0.9)
	for id in bullets.keys():
		if not live.has(id):
			bullets[id].queue_free()
			bullets.erase(id)


func buzz(hand: String, seconds: float, amplitude := 1.0) -> void:
	var r: Node = rig()
	for h in ["l", "r"]:
		if hand == h or hand == "both":
			r.pulse(r.left if h == "l" else r.right, amplitude, seconds)


func facing(at: Vector3) -> Basis:
	return Basis.looking_at((head() - at).normalized()) * Basis(Vector3.RIGHT, PI / 2.0)


func on_event(e: Dictionary) -> void:
	match e.kind:
		"shot":
			var from: Vector3 = e.from + (e.to - e.from).normalized() * WeaveGun.MUZZLE_M
			fx.tracer(from, e.to, now, e.arrive, hand_colour(e.hand))
			if not e.hit:
				near_miss(e.from, e.to)
		"kill":
			dying.append(e.merged({"hand": e.get("hand", "")}))
		"crack":
			dying.append(e)
		"downed":
			dying.append(e)
		"fire":
			if enemies.has(e.id):
				enemies[e.id].fired()
			fx.sparks(e.pos, e.to - e.pos, WeaveLook.EMBER, 0.4)
			fx.ring(e.pos, WeaveLook.EMBER, 0.45, 0.2, Basis.looking_at((e.to - e.pos).normalized()) * Basis(Vector3.RIGHT, PI / 2.0))
		"hurt":
			var off: Vector3 = rig().camera.global_basis.inverse() * (e.pos - head())
			fx.hurt(signf(off.x) * minf(absf(off.x) * 8.0, 1.0))
			fx.sparks(e.pos, e.pos - head(), WeaveLook.EMBER, 1.0)
			buzz("both", HURT_BUZZ_S)
		"dodge":
			if e.close:
				fx.pop(e.pos + (e.pos - head()).normalized() * 0.4 + Vector3(0, 0.15, 0), "close", WeaveLook.HOT, 0.45)
				buzz("both", CLOSE_BUZZ_S, 0.4)
		"escape":
			if enemies.has(e.id):
				fx.shatter(e.pos, [WeaveLook.OBSIDIAN], 4, 0.1, Vector3(0, 3.0, 0), 1.0)
		"spawn":
			var land: Vector3 = e.enemy.land
			fx.ring(land, WeaveLook.LILAC if e.enemy.kind == "wisp" else WeaveLook.EMBER, 0.8, 0.5, facing(land))


# A miss shows where it went: a ring where the bullet passed the enemy it came closest to, and MISS.
func near_miss(from: Vector3, to: Vector3) -> void:
	var best := NEAR_MISS_M
	var at := Vector3.ZERO
	for th in world.enemies():
		var p := Geometry3D.get_closest_point_to_segment(th.pos, from, to)
		var d: float = p.distance_to(th.pos) - WeaveSim.HIT_R[th.kind]
		if d < best:
			best = d
			at = p
	if best >= NEAR_MISS_M:
		return
	fx.ring(at, WeaveLook.CREAM, 0.5, 0.5, facing(at))
	fx.pop(at + Vector3(0, 0.3, 0), "MISS", WeaveLook.SLATE.lightened(0.4), 0.7)


# Kills, cracks and downed bullets wait for the player's bullet to arrive, then break on the beat it was fired.
func step_dying() -> void:
	var due := dying.filter(func(d: Dictionary) -> bool: return now >= d.get("at", now))
	dying = dying.filter(func(d: Dictionary) -> bool: return now < d.get("at", now))
	for d in due:
		var en: WeaveEnemy = enemies.get(d.id)
		var at: Vector3 = en.global_position if en else d.pos
		match d.kind:
			"crack":
				if en:
					fx.shed(en.crack(), at)
				fx.sparks(at, head() - at, WeaveLook.CREAM, 0.8)
			"downed":
				fx.burst(d.pos, WeaveLook.MINT, 0.5)
				fx.sparks(d.pos, Vector3.UP, WeaveLook.HOT, 0.6)
				fx.pop(d.pos + Vector3(0, 0.2, 0), "+%d" % (d.points * d.mult), WeaveLook.MINT, 0.6)
			"kill":
				var colour := WeaveLook.LILAC if d.enemy == "wisp" else WeaveLook.EMBER
				var size: float = WeaveSim.HIT_R[d.enemy]
				buzz(d.get("hand", "both"), KILL_BUZZ_S)
				fx.burst(at, colour.lightened(0.4), size * 2.2)
				fx.shatter(at, [WeaveLook.OBSIDIAN, colour, WeaveLook.BASALT_TOP], 12, size * 0.45, (at - head()).normalized() * 2.0 + Vector3(0, 1.5, 0), 4.5)
				fx.sparks(at, Vector3.UP, colour)
				fx.ring(at, WeaveLook.MINT, size * 4.0, 0.35, facing(at))
				var timing: String = d.get("timing", "on")
				var text := "%d%s%s" % [d.points, "" if d.mult == 1 else " x%d" % d.mult, "" if timing == "on" else "\n" + timing.to_upper()]
				fx.pop(at + Vector3(0, size + 0.3, 0), text, WeaveLook.MINT.lightened(0.3) if timing == "on" else WeaveLook.CREAM)
				if en:
					en.queue_free()
					enemies.erase(d.id)


# /showcase?on=1 stages a moment of play in front of the stance for snapshots: a wisp, two sentries and a brute up
# on their slabs, bullets on their way in, a bar coming down the rail and both guns raised. on=0 clears it.
func showcase(q: Dictionary) -> Dictionary:
	clear_showcase()
	if q.get("on", "1") == "0":
		return {"showcase": false}
	var s := world.stance
	var cast := [["wisp", -38.0, 14.0, 9.0], ["sentry", -16.0, 4.0, 8.0], ["brute", 12.0, 2.0, 10.0], ["sentry", 34.0, 8.0, 7.5]]
	for c in cast:
		var e := WeaveEnemy.new(c[0])
		showcase_root.add_child(e)
		var pos: Vector3 = s + WeaveSim.polar(c[1], c[2], c[3])
		e.show_at(pos, s, s, 1.0, 0.7, 0.0)
		if c[0] == "wisp":
			continue
		for k in 2:
			var b := make_bullet()
			var to := s + Vector3(0.45 - 0.9 * k, -0.25 + 0.2 * k, 0)
			var along: float = 0.45 + 0.3 * k + 0.05 * c[1] / 30.0
			b.position = pos.lerp(to, along)
			var dir := (to - pos).normalized()
			WeaveFx.place(b.get_node("Trail"), -dir * 1.2, -dir * 0.02, WeaveSim.BULLET_R * 0.9)
			showcase_root.add_child(b)
	var bar := make_obstacle({"kind": "bar", "y": -0.2}, Vector3(s.x, 0, s.z - 6.0))
	showcase_root.add_child(bar)
	for side in [-1, 1]:
		var g := WeaveGun.new(WeaveLook.MINT if side < 0 else WeaveLook.ICE)
		g.position = s + Vector3(side * 0.24, -0.3, -0.5)
		g.rotation = Vector3(0.1, side * 0.2, 0)
		showcase_root.add_child(g)
		if side > 0 and q.get("fire", "0") == "1":
			g.fire()
	return {"showcase": true}
