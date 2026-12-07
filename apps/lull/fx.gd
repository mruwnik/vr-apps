class_name LullFx
extends Node3D

# Hit effects on the game clock: step(sim_dt) ages and moves them, so they freeze with the world and hang in the air
# in slow motion. CPU particles in a few MultiMesh pools (sparks, ink drops, chunks, flashes, rings, floor splats);
# `hit` sizes each effect by the hit's energy and picks its look: blocked (cool sparks glancing off and a ward ring,
# no ink), hurt (ember flash, ink spray, sparks), kill (all of it bigger, chunks, rising ash).
# `quality` (0 low, 1 medium, 2 high) scales counts and drops lights and chunks at the low end.

const EMBER := Color(1.0, 0.5, 0.16)
const HOT := Color(1.0, 0.85, 0.55)
const WARD := Color(0.6, 0.85, 1.0)
const SHOT := Color(1.0, 0.72, 0.35)
const PLAYER_SHOT := Color(0.55, 0.95, 1.0)
const GRAVITY := Vector3(0, -9.8, 0)
# Effects scale with sqrt(energy / FULL_J).
const FULL_J := LullWorld.ENERGY_FULL
const POOLS := {"spark": 320, "ink": 320, "chunk": 64, "flash": 24, "ring": 16, "splat": 160}
const LIGHTS := 4
# Game seconds an ink splat stays on the floor (also in the splat shader).
const SPLAT_S := 30.0
const COUNT := [0.4, 1.0, 1.6]

static var quality := 1
static var looks := {}

# Per pool: parallel arrays of live particles.
var pools := {}
var meshes := {}
var lights: Array[Dictionary] = []
var now := 0.0
# Pools whose drawing is stale though nothing moved (an effect added, a splat laid or expired).
var dirty := {}
var floor_y := 0.0
var rng := RandomNumberGenerator.new()


func _init() -> void:
	rng.seed = 7
	for name: String in POOLS:
		pools[name] = {"pos": PackedVector3Array(), "vel": PackedVector3Array(), "spin": PackedVector3Array(),
				"basis": [], "age": PackedFloat32Array(), "life": PackedFloat32Array(), "size": PackedFloat32Array(),
				"color": PackedColorArray(), "birth": PackedFloat32Array(), "drag": PackedFloat32Array(), "fall": PackedFloat32Array()}
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.use_custom_data = true
		mm.mesh = pool_mesh(name)
		mm.instance_count = POOLS[name]
		mm.visible_instance_count = 0
		var n := MultiMeshInstance3D.new()
		n.multimesh = mm
		n.material_override = pool_material(name)
		n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# Particles fly far from the node's origin; never cull the pool as a whole.
		n.custom_aabb = AABB(Vector3(-500, -500, -500), Vector3(1000, 1000, 1000))
		add_child(n)
		meshes[name] = n


static func strength(energy: float) -> float:
	return clampf(sqrt(maxf(energy, 0.0) / FULL_J), 0.25, 2.5)


func count(n: float) -> int:
	return maxi(int(round(n * COUNT[quality])), 1)


func live(pool: String) -> int:
	return pools[pool].pos.size()


func add(pool: String, at: Vector3, vel: Vector3, life: float, size: float, color: Color, drag := 0.0, fall := 1.0, basis := Basis.IDENTITY, spin := Vector3.ZERO) -> void:
	var p: Dictionary = pools[pool]
	if p.pos.size() >= POOLS[pool]:
		drop(p, 0)
	p.pos.append(at)
	p.vel.append(vel)
	p.spin.append(spin)
	p.basis.append(basis)
	p.age.append(0.0)
	p.life.append(life)
	p.size.append(size)
	p.color.append(color)
	p.birth.append(now)
	p.drag.append(drag)
	p.fall.append(fall)
	dirty[pool] = true


static func drop(p: Dictionary, i: int) -> void:
	for k: String in p:
		var arr = p[k]
		arr.remove_at(i)
		p[k] = arr


# A random direction within `spread` radians of `dir`.
func cone(dir: Vector3, spread: float) -> Vector3:
	var side := dir.cross(Vector3.UP if absf(dir.y) < 0.9 else Vector3.RIGHT).normalized()
	return (Basis(dir, rng.randf() * TAU) * Basis(side, rng.randf() * spread) * dir).normalized()


# A "hit" event (world.gd): `at`, `normal` (out of the part toward the weapon), `energy`, `blocked`, `killed`.
func hit(e: Dictionary) -> void:
	var s := strength(e.energy)
	var at: Vector3 = e.at
	var n: Vector3 = e.normal.normalized() if e.normal.length() > 0.1 else Vector3.UP
	# Ink leaves the wound outward and on along the blow's sweep; a glancing blow's sparks leave mirrored.
	var v: Vector3 = e.get("vel", -n)
	var sweep := v - n * v.dot(n)
	var through := (sweep.normalized() + n * 0.7).normalized() if sweep.length() > 0.1 else n
	var glance := v.bounce(n).normalized() if v.length() > 0.1 and v.dot(n) < 0.0 else n
	if e.blocked:
		for i in count(10 * s):
			add("spark", at, cone((glance + n).normalized(), 0.8) * rng.randf_range(2.0, 6.0) * s, rng.randf_range(0.15, 0.35), 0.006, WARD.lerp(Color.WHITE, rng.randf() * 0.5), 2.0)
		add("ring", at + n * 0.01, Vector3.ZERO, 0.2, 0.08 + 0.06 * s, WARD, 0.0, 0.0, facing(n))
		add("flash", at, Vector3.ZERO, 0.06, 0.08 + 0.05 * s, WARD)
		light(at + n * 0.1, WARD, 0.6 * s, 0.12)
		return
	var big := 1.8 if e.killed else 1.0
	add("flash", at, Vector3.ZERO, 0.09 * big, (0.12 + 0.12 * s) * big, HOT)
	for i in count(8 * s * big):
		add("spark", at, cone(n, 1.0) * rng.randf_range(3.0, 9.0) * s, rng.randf_range(0.2, 0.5), 0.007, HOT.lerp(EMBER, rng.randf()), 1.5)
	for i in count(14 * s * big):
		var heat := rng.randf_range(0.0, 1.0) * s
		add("ink", at, cone(through, 0.7) * rng.randf_range(1.0, 4.5) * sqrt(s), 3.0, rng.randf_range(0.004, 0.011) * sqrt(big), Color(EMBER, heat), 0.3)
	light(at + n * 0.15, EMBER, 1.5 * s * big, 0.25 * big)
	if not e.killed:
		return
	if quality > 0:
		for i in count(5 * s):
			var size := rng.randf_range(0.015, 0.035)
			add("chunk", at, cone(n, 1.1) * rng.randf_range(1.5, 4.0) * s, 4.0, size, Color(EMBER, rng.randf()), 0.2, 1.0,
					Basis.from_euler(Vector3(rng.randf(), rng.randf(), rng.randf()) * TAU), Vector3(rng.randf(), rng.randf(), rng.randf()) * 12.0)
	for i in count(12):
		add("spark", at + Vector3(rng.randf_range(-0.15, 0.15), 0, rng.randf_range(-0.15, 0.15)), Vector3(rng.randf_range(-0.2, 0.2), rng.randf_range(0.4, 1.2), rng.randf_range(-0.2, 0.2)),
				rng.randf_range(1.0, 2.0), 0.005, EMBER, 1.0, -0.05)


# A cut: ink and embers spray both ways along the cut part's axis from the cut point.
func sever(at: Vector3, axis: Vector3) -> void:
	for dir: Vector3 in [axis, -axis]:
		for i in count(12):
			add("ink", at, cone(dir, 0.5) * rng.randf_range(1.0, 3.5), 3.0, rng.randf_range(0.005, 0.013), Color(EMBER, rng.randf_range(0.3, 1.0)), 0.3)
		for i in count(6):
			add("spark", at, cone(dir, 0.6) * rng.randf_range(2.0, 6.0), rng.randf_range(0.25, 0.5), 0.006, HOT, 1.5)


# A shot meeting something hard (`player` true for the player's): sparks, a small flash.
func spark(at: Vector3, player: bool) -> void:
	var c := PLAYER_SHOT if player else SHOT
	add("flash", at, Vector3.ZERO, 0.06, 0.1, c)
	for i in count(8):
		add("spark", at, cone(Vector3.UP, 1.4) * rng.randf_range(1.5, 5.0), rng.randf_range(0.15, 0.35), 0.005, c, 1.5)


func deflect(at: Vector3) -> void:
	add("ring", at, Vector3.ZERO, 0.2, 0.2, PLAYER_SHOT, 0.0, 0.0, Basis.IDENTITY)
	spark(at, true)
	light(at, PLAYER_SHOT, 1.0, 0.15)


static func facing(n: Vector3) -> Basis:
	return Basis.looking_at(-n, Vector3.UP if absf(n.y) < 0.95 else Vector3.RIGHT)


func light(at: Vector3, color: Color, energy: float, life: float) -> void:
	if quality == 0 or not is_inside_tree():
		return
	if lights.size() >= LIGHTS:
		lights[0].node.queue_free()
		lights.remove_at(0)
	var l := OmniLight3D.new()
	l.light_color = color
	l.omni_range = 2.5
	l.shadow_enabled = false
	l.position = at
	add_child(l)
	lights.append({"node": l, "energy": energy, "age": 0.0, "life": life})


func step(dt: float) -> void:
	now += dt
	for name: String in pools:
		move(name, dt)
		if dirty.has(name) or (dt > 0.0 and not pools[name].pos.is_empty() and name != "splat"):
			draw(name)
	dirty.clear()
	for l in lights:
		l.age += dt
		(l.node as OmniLight3D).light_energy = l.energy * maxf(1.0 - l.age / l.life, 0.0)
	for l in lights.filter(func(l: Dictionary) -> bool: return l.age >= l.life):
		l.node.queue_free()
	lights = lights.filter(func(l: Dictionary) -> bool: return l.age < l.life)
	(pool_material("splat") as ShaderMaterial).set_shader_parameter("now", now)


# Packed arrays copy on write, so each pool is worked on in locals and stored back once.
func move(name: String, dt: float) -> void:
	var p: Dictionary = pools[name]
	if dt <= 0.0 or p.pos.is_empty():
		return
	var pos: PackedVector3Array = p.pos
	var vel: PackedVector3Array = p.vel
	var spin: PackedVector3Array = p.spin
	var basis: Array = p.basis
	var age: PackedFloat32Array = p.age
	var life: PackedFloat32Array = p.life
	var size: PackedFloat32Array = p.size
	var color: PackedColorArray = p.color
	var birth: PackedFloat32Array = p.birth
	var drag: PackedFloat32Array = p.drag
	var fall: PackedFloat32Array = p.fall
	var landed: Array[Array] = []
	var w := 0
	for i in pos.size():
		var a := age[i] + dt
		if a >= life[i]:
			continue
		var v := (vel[i] + GRAVITY * (fall[i] * dt)) * exp(-drag[i] * dt)
		var at := pos[i] + v * dt
		var sp := spin[i]
		if at.y < floor_y + size[i] and v.y < 0.0:
			if name == "ink":
				landed.append([at, size[i], color[i]])
				continue
			at.y = floor_y + size[i]
			v = Vector3(v.x * 0.5, -v.y * 0.3, v.z * 0.5)
			sp *= 0.5
		pos[w] = at
		vel[w] = v
		spin[w] = sp
		basis[w] = basis[i] if sp == Vector3.ZERO else (basis[i] as Basis) * Basis.from_euler(sp * dt)
		age[w] = a
		life[w] = life[i]
		size[w] = size[i]
		color[w] = color[i]
		birth[w] = birth[i]
		drag[w] = drag[i]
		fall[w] = fall[i]
		w += 1
	if w != pos.size():
		dirty[name] = true
	for arr in [pos, vel, spin, age, life, size, color, birth, drag, fall]:
		arr.resize(w)
	basis.resize(w)
	p.merge({"pos": pos, "vel": vel, "spin": spin, "basis": basis, "age": age, "life": life, "size": size,
			"color": color, "birth": birth, "drag": drag, "fall": fall}, true)
	for d: Array in landed:
		var c: Color = d[2]
		add("splat", Vector3(d[0].x, floor_y + 0.002 + rng.randf() * 0.002, d[0].z), Vector3.ZERO, SPLAT_S, d[1] * rng.randf_range(2.5, 4.5),
				Color(c.r * c.a, c.g * c.a, c.b * c.a), 0.0, 0.0, Basis(Vector3.UP, rng.randf() * TAU))


# Instance transforms and colours; custom data x = age / life, y = birth time (splats).
func draw(name: String) -> void:
	var p: Dictionary = pools[name]
	var n: int = p.pos.size()
	var mm: MultiMesh = meshes[name].multimesh
	mm.visible_instance_count = n
	if n == 0:
		return
	var age: PackedFloat32Array = p.age
	var life: PackedFloat32Array = p.life
	var color: PackedColorArray = p.color
	var birth: PackedFloat32Array = p.birth
	var pos: PackedVector3Array = p.pos
	var vel: PackedVector3Array = p.vel
	var size: PackedFloat32Array = p.size
	var basis: Array = p.basis
	var buf := PackedFloat32Array()
	buf.resize(mm.instance_count * 20)
	for i in n:
		var xf := shape(name, pos[i], vel[i], basis[i], size[i], age[i] / life[i])
		var c := color[i]
		var o := i * 20
		var b := xf.basis
		buf[o] = b.x.x; buf[o + 1] = b.y.x; buf[o + 2] = b.z.x; buf[o + 3] = xf.origin.x
		buf[o + 4] = b.x.y; buf[o + 5] = b.y.y; buf[o + 6] = b.z.y; buf[o + 7] = xf.origin.y
		buf[o + 8] = b.x.z; buf[o + 9] = b.y.z; buf[o + 10] = b.z.z; buf[o + 11] = xf.origin.z
		buf[o + 12] = c.r; buf[o + 13] = c.g; buf[o + 14] = c.b; buf[o + 15] = c.a
		buf[o + 16] = age[i] / life[i]; buf[o + 17] = birth[i]
	RenderingServer.multimesh_set_buffer(mm.get_rid(), buf)


func shape(name: String, at: Vector3, v: Vector3, turn: Basis, s: float, u: float) -> Transform3D:
	match name:
		"spark":
			# A streak along the velocity: as long as the path of the last 1/60 s of game time, so it reads at any speed.
			var y := v.normalized() if v.length() > 1e-4 else Vector3.UP
			var x := y.cross(Vector3.FORWARD if absf(y.z) < 0.9 else Vector3.RIGHT).normalized()
			return Transform3D(Basis(x * s, y * maxf(v.length() / 60.0, s), x.cross(y) * s), at)
		"ink":
			var y := v.normalized() if v.length() > 1e-4 else Vector3.UP
			var x := y.cross(Vector3.FORWARD if absf(y.z) < 0.9 else Vector3.RIGHT).normalized()
			return Transform3D(Basis(x * s, y * s * (1.0 + v.length() * 0.15), x.cross(y) * s), at)
		"flash":
			return Transform3D(Basis.from_scale(Vector3.ONE * s * (0.6 + 0.8 * u)), at)
		"ring":
			return Transform3D(turn.scaled_local(Vector3.ONE * s * (0.25 + 0.75 * sqrt(u))), at)
		"chunk":
			return Transform3D(turn.scaled_local(Vector3(s, s * 0.6, s * 0.8) * minf(1.0, (1.0 - u) * 4.0)), at)
		_:
			return Transform3D(turn.scaled_local(Vector3(s, 1.0, s)), at)


# --- looks ---

const ADD := "shader_type spatial;\nrender_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;\n"
const SHADERS := {
	"spark": ADD + "varying vec4 custom;\nvoid vertex() { custom = INSTANCE_CUSTOM; }\nvoid fragment() { ALBEDO = COLOR.rgb * 3.0 * (1.0 - custom.x * custom.x); }",
	# A soft disc facing the camera, bright then gone.
	"flash": ADD + """
varying vec4 custom;
void vertex() {
	custom = INSTANCE_CUSTOM;
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0] * length(MODEL_MATRIX[0].xyz), INV_VIEW_MATRIX[1] * length(MODEL_MATRIX[0].xyz), INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
}
void fragment() {
	float r = length(UV - 0.5) * 2.0;
	float core = pow(max(1.0 - r, 0.0), 2.0);
	ALBEDO = COLOR.rgb * core * 4.0 * pow(1.0 - custom.x, 2.0);
}""",
	# A thin ring that widens and fades: a shockwave, or a ward ring where a hit glanced off.
	"ring": ADD + """
varying vec4 custom;
void vertex() { custom = INSTANCE_CUSTOM; }
void fragment() {
	float r = length(UV - 0.5) * 2.0;
	float u = custom.x;
	float band = smoothstep(0.75, 0.9, r) * (1.0 - smoothstep(0.92, 1.0, r));
	ALBEDO = COLOR.rgb * band * 3.0 * (1.0 - u);
}""",
	# Ink: glossy black, lit from inside by the embers it carries.
	"ink": """shader_type spatial;
uniform vec3 ink : source_color = vec3(0.03, 0.035, 0.06);
void fragment() { ALBEDO = ink; ROUGHNESS = 0.25; SPECULAR = 0.35; EMISSION = COLOR.rgb * COLOR.a * COLOR.a * 2.0; }""",
	"chunk": """shader_type spatial;
uniform vec3 ink : source_color = vec3(0.04, 0.045, 0.075);
varying vec4 custom;
void vertex() { custom = INSTANCE_CUSTOM; }
void fragment() { ALBEDO = ink; ROUGHNESS = 0.5; EMISSION = COLOR.rgb * COLOR.a * (1.0 - custom.x) * 2.0; }""",
	# A blot of ink on the floor, ragged at the edge, its embers cooling over a few game seconds.
	"splat": """shader_type spatial;
render_mode depth_draw_never, shadows_disabled;
uniform vec3 ink : source_color = vec3(0.02, 0.022, 0.04);
uniform float now = 0.0;
const float SPLAT_S = 30.0;
varying vec4 custom;
void vertex() { custom = INSTANCE_CUSTOM; }
void fragment() {
	vec2 d = (UV - 0.5) * 2.0;
	float a = atan(d.y, d.x);
	float seed = custom.y * 13.7;
	float edge = 0.75 + 0.07 * sin(a * 3.0 + seed) + 0.05 * sin(a * 7.0 - seed * 2.0) + 0.03 * sin(a * 13.0 + seed * 3.0);
	float r = length(d);
	if (r > edge) { discard; }
	float cool = exp(-(now - custom.y) / 1.5);
	ALBEDO = ink;
	ROUGHNESS = 0.1;
	SPECULAR = 0.7;
	EMISSION = COLOR.rgb * cool * smoothstep(edge * 0.8, 0.0, r) * 1.2;
	ALPHA = smoothstep(edge, edge - 0.08, r) * (1.0 - smoothstep(SPLAT_S - 5.0, SPLAT_S, now - custom.y));
}""",
}


static func pool_mesh(name: String) -> Mesh:
	match name:
		"spark":
			var b := BoxMesh.new()
			b.size = Vector3.ONE
			return b
		"ink":
			var s := SphereMesh.new()
			s.radius = 1.0
			s.height = 2.0
			s.radial_segments = 8
			s.rings = 4
			return s
		"chunk":
			var b := BoxMesh.new()
			b.size = Vector3.ONE
			return b
		"splat":
			var p := PlaneMesh.new()
			p.size = Vector2(2, 2)
			return p
		_:
			var q := QuadMesh.new()
			q.size = Vector2(2, 2)
			return q


static func pool_material(name: String) -> Material:
	if not looks.has(name):
		var m := ShaderMaterial.new()
		m.shader = Shader.new()
		m.shader.code = SHADERS[name]
		looks[name] = m
	return looks[name]
