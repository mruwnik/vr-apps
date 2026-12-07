class_name BeatshotStage
extends Node3D
# The stage: a round sandstone disc under the player (it rides the rail with them), a sand avenue with beat beacons and
# blocks down both sides and dunes rising beyond, terracotta mesas far off under a turquoise sky. The rail carries the
# level toward the player: everything on the ground is one periodic tile TILE_M long, repeated, and slid along +Z by
# the world's `travel` (the mesas and clouds are far enough to stay put). The beat lights the disc inlays and beacon
# slots and sends a ring out over the sand. Nothing here casts shadows.

const DAIS_R := 1.6
const DAIS_H := 0.06
const TILE_M := 96.0
const ROW_M := 4.0
const TILES_AHEAD := 5
const AVENUE_M := 24.0
const BEACON_X := 26.0
const MESAS := 18
const RING_S := 0.45
const RING_M := 24.0
const SUN_TOWARD := Vector3(0.45, 0.75, 0.48)

var inlay := BeatshotLook.live(BeatshotLook.CREAM, BeatshotLook.SUN, 0.3)
var bands := BeatshotLook.live(BeatshotLook.CREAM, BeatshotLook.SUN, 0.5)
var ring := MeshInstance3D.new()
var ring_mat := BeatshotLook.unshaded(Color(BeatshotLook.SUN, 0.0), true)
var ring_age := INF
var rng := RandomNumberGenerator.new()
var scroll := Node3D.new()


func _ready() -> void:
	rng.seed = 7
	build_dais()
	add_child(scroll)
	var tile: Array[Mesh] = [ground(), props(), beacons(false), beacons(true)]
	var mats: Array[Material] = [BeatshotLook.mat(BeatshotLook.SAND, Color.BLACK, 0.0, 0.1), BeatshotLook.mat(BeatshotLook.SAND.lerp(BeatshotLook.CLAY, 0.45)),
			BeatshotLook.mat(BeatshotLook.CLAY), bands]
	for k in range(-1, TILES_AHEAD):
		for i in tile.size():
			var n := BeatshotLook.part(tile[i], mats[i], Vector3(0, 0, -k * TILE_M))
			n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			scroll.add_child(n)
	build_mesas()
	build_clouds()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.96
	torus.outer_radius = 1.0
	torus.rings = 48
	torus.ring_segments = 3
	ring.mesh = torus
	ring.material_override = ring_mat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.scale = Vector3(1, 0.02, 1)
	ring.visible = false
	add_child(ring)


func dress(env: Environment, sun: DirectionalLight3D) -> void:
	var sky := ShaderMaterial.new()
	sky.shader = preload("res://beatshot/sky.gdshader")
	sky.set_shader_parameter("sun_dir", SUN_TOWARD.normalized())
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	env.sky.sky_material = sky
	env.sky.radiance_size = Sky.RADIANCE_SIZE_64
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = BeatshotLook.SHADE.lerp(BeatshotLook.SAND, 0.35)
	env.ambient_light_energy = 0.9
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_white = 4.0
	# The headset runs at brightness 0.36, which turns the sunlit sand brown-grey; this lifts it back towards midday.
	env.tonemap_exposure = 1.35
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_light_color = Color(1.0, 0.82, 0.66)
	env.fog_density = 0.0016
	env.fog_sky_affect = 0.0
	sun.transform = Transform3D(Basis.looking_at(-SUN_TOWARD.normalized(), Vector3.UP), Vector3(0, 10, 0))
	sun.light_color = Color(1.0, 0.94, 0.82)
	sun.light_energy = 1.25


func build_dais() -> void:
	var stone := BeatshotLook.mat(BeatshotLook.SAND.lerp(BeatshotLook.CREAM, 0.4))
	add_child(BeatshotLook.part(BeatshotLook.prism(16, DAIS_R + 0.12, DAIS_R, DAIS_H), stone, Vector3(0, DAIS_H / 2.0 - 0.005, 0)))
	var trim := TorusMesh.new()
	trim.inner_radius = DAIS_R - 0.05
	trim.outer_radius = DAIS_R + 0.0
	trim.rings = 16
	trim.ring_segments = 4
	add_child(BeatshotLook.part(trim, inlay, Vector3(0, DAIS_H, 0), Basis.from_scale(Vector3(1, 0.3, 1))))
	for i in 8:
		var a := i * TAU / 8.0
		var spoke := BeatshotLook.box(Vector3(0.04, 0.01, DAIS_R * 0.55), inlay, Vector3(sin(a), 0, -cos(a)) * DAIS_R * 0.62 + Vector3(0, DAIS_H, 0), Basis(Vector3.UP, -a))
		add_child(spoke)
	for n: Node in get_children():
		(n as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


# Column edges across the avenue: fine near the player, wider toward the dunes.
static func columns() -> Array[float]:
	var half: Array[float] = [0.0]
	var w := 4.0
	while half[-1] < 260.0:
		half.append(half[-1] + w)
		if half[-1] >= AVENUE_M + 4.0:
			w *= 1.3
	var out: Array[float] = []
	for x in half.slice(1):
		out.push_front(-x)
	return out + half


# Ground height: flat along the avenue, faceted dunes beyond, periodic in z with TILE_M so tiles join.
static func height(x: float, z: float) -> float:
	var rise := smoothstep(AVENUE_M + 4.0, AVENUE_M * 3.0, absf(x)) * minf(absf(x) / 60.0, 2.5)
	var k := TAU / TILE_M
	return rise * (4.0 + 3.0 * sin(k * z + x * 0.07) + 2.0 * sin(2.0 * k * z + x * 0.19 + 1.0) + 1.5 * sin(3.0 * k * z - x * 0.11)) - 0.02


# One tile of ground from z = 0 back to -TILE_M, every triangle its own shade of sand.
func ground() -> ArrayMesh:
	var xs := columns()
	var rows := int(TILE_M / ROW_M)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var point := func(i: int, r: int) -> Vector3:
		var z := -r * ROW_M
		return Vector3(xs[i], height(xs[i], z), z)
	for r in rows:
		for i in xs.size() - 1:
			var a: Vector3 = point.call(i, r)
			var b: Vector3 = point.call(i + 1, r)
			var c: Vector3 = point.call(i, r + 1)
			var d: Vector3 = point.call(i + 1, r + 1)
			for tri in [[a, c, b], [b, c, d]]:
				st.set_color(Color.WHITE.darkened(rng.randf_range(0.0, 0.09)))
				for v: Vector3 in tri:
					st.add_vertex(v)
	st.generate_normals()
	return st.commit()


# Broken sandstone blocks lining the avenue and rocks scattered on it, one tile's worth.
func props() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side in [-1.0, 1.0]:
		var z := 0.0
		while z > -TILE_M + 3.0:
			var w := rng.randf_range(1.2, 3.2)
			var tall := rng.randf_range(0.5, 1.6)
			var box := BoxMesh.new()
			box.size = Vector3(rng.randf_range(0.8, 1.4), tall, w)
			var tilt := Basis.from_euler(Vector3(rng.randf_range(-0.12, 0.12), rng.randf_range(-0.1, 0.1), rng.randf_range(-0.12, 0.12)))
			st.append_from(box, 0, Transform3D(tilt, Vector3(side * (AVENUE_M + rng.randf_range(-0.6, 0.6)), tall / 2.0 - 0.15, z - w / 2.0)))
			z -= w + rng.randf_range(0.6, 4.0)
	for i in 40:
		var size := rng.randf_range(0.15, 0.4)
		var at := Vector3(rng.randf_range(-AVENUE_M, AVENUE_M), size * 0.3, rng.randf_range(-TILE_M, 0.0))
		if absf(at.x) < DAIS_R + 1.0:
			continue
		st.append_from(BeatshotLook.gem(size, 5, 2), 0, Transform3D(Basis.from_euler(Vector3(rng.randf(), rng.randf() * TAU, 0)).scaled(Vector3(1.4, 0.7, 1.1)), at))
	return st.commit()


# Stepped beacons either side of the avenue, staggered every half tile: their stone, or (lit) the slots and lamps
# the beat lights.
func beacons(lit: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in 4:
		var at := Vector3(BEACON_X * (1 if k % 2 else -1), 0, -k * TILE_M / 4.0 - TILE_M / 8.0)
		var y := 0.0
		for step in 3:
			var w: float = [2.6, 2.0, 1.4][step]
			var h: float = [2.2, 2.6, 2.0][step]
			var box := BoxMesh.new()
			box.size = Vector3(w, h, w) if not lit else Vector3(w * 0.8, 0.28, w * 0.8)
			if lit:
				st.append_from(box, 0, Transform3D(Basis.IDENTITY, at + Vector3(0, y + h + 0.14, 0)))
			else:
				st.append_from(box, 0, Transform3D(Basis(Vector3.UP, step * PI / 12.0), at + Vector3(0, y + h / 2.0, 0)))
			y += h + 0.28
		if lit:
			var lamp := BoxMesh.new()
			lamp.size = Vector3.ONE * 0.9
			st.append_from(lamp, 0, Transform3D(Basis(Vector3.UP, PI / 4.0), at + Vector3(0, y + 0.45, 0)))
	return st.commit()


# Flat-topped terracotta buttes in strata, merged into one mesh per colour.
func build_mesas() -> void:
	var layers := [SurfaceTool.new(), SurfaceTool.new()]
	for st: SurfaceTool in layers:
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in MESAS:
		var a := (i + rng.randf_range(-0.3, 0.3)) * TAU / MESAS
		var dist := rng.randf_range(380.0, 650.0)
		var base := Vector3(sin(a), 0, -cos(a)) * dist
		var r := rng.randf_range(30.0, 70.0)
		var y := -2.0
		var tiers := rng.randi_range(2, 4)
		for k in tiers:
			var tall := rng.randf_range(16.0, 44.0) * (1.0 if k < tiers - 1 else 0.7)
			var top := r * rng.randf_range(0.8, 0.95)
			var mesh := BeatshotLook.prism(rng.randi_range(6, 8), r, top, tall)
			var xf := Transform3D(Basis(Vector3.UP, rng.randf() * TAU), base + Vector3(0, y + tall / 2.0, 0))
			layers[k % 2].append_from(mesh, 0, xf)
			y += tall
			r = top * rng.randf_range(0.55, 0.85)
	add_child(BeatshotLook.part(layers[0].commit(), BeatshotLook.mat(BeatshotLook.CLAY, Color.BLACK, 0.0, 0.05)))
	add_child(BeatshotLook.part(layers[1].commit(), BeatshotLook.mat(BeatshotLook.ROCK.lerp(BeatshotLook.SAND, 0.35), Color.BLACK, 0.0, 0.05)))
	for n in get_children().slice(-2):
		(n as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func build_clouds() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 14:
		var a := rng.randf() * TAU
		var centre := Vector3(sin(a), 0, -cos(a)) * rng.randf_range(120.0, 260.0) + Vector3(0, rng.randf_range(60.0, 110.0), 0)
		for k in rng.randi_range(3, 5):
			var r := rng.randf_range(7.0, 14.0)
			var at := centre + Vector3(rng.randf_range(-14, 14), rng.randf_range(-2, 4), rng.randf_range(-6, 6))
			st.append_from(BeatshotLook.gem(r, 7, 4), 0, Transform3D(Basis.from_scale(Vector3(1.3, 0.7, 1.0)), at))
	var clouds := BeatshotLook.part(st.commit(), BeatshotLook.mat(Color(1.0, 0.97, 0.93), Color(1.0, 0.9, 0.85), 0.35, 0.0))
	clouds.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(clouds)


func beat() -> void:
	ring_age = 0.0


func sync(pulse: float, travel: float, delta: float) -> void:
	scroll.position.z = fposmod(travel, TILE_M)
	inlay.set_shader_parameter("energy", 0.3 + 2.5 * pulse)
	bands.set_shader_parameter("energy", 0.5 + 3.0 * pulse)
	ring_age += delta
	ring.visible = ring_age < RING_S
	if not ring.visible:
		return
	var f := ring_age / RING_S
	var r := lerpf(DAIS_R, RING_M, 1.0 - pow(1.0 - f, 2.0))
	ring.scale = Vector3(r, 0.02 * r, r)
	ring.position.y = 0.02
	ring_mat.albedo_color.a = 0.55 * (1.0 - f)
