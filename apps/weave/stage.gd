class_name WeaveStage
extends Node3D
# The gorge: a causeway of hexagonal basalt column tops under the player, columns stepping up on both sides into
# cliffs, a low teal glow along the causeway's edges, and lanterns on the side columns that flash on the beat. The
# rail carries the level toward the player: everything is one TILE_M tile, repeated ahead, slid along +Z by the
# world's `travel`. Nothing here casts shadows; the moon is the scene's DirectionalLight3D.

const TILE_M := 36.0
const TILES_AHEAD := 3
const HEX_R := 0.5
const CAUSEWAY_X := 3.2
const NEAR_X := 7.0
const SIDE_X := 15.0
const CLIFF_X := 34.0
const LANTERN_EVERY := 6
const MOON_TOWARD := Vector3(-0.35, 0.3, -0.9)

var scroll := Node3D.new()
var edge_mat := WeaveLook.live(WeaveLook.TEAL, WeaveLook.TEAL, 0.6)
var lantern_mat := WeaveLook.live(WeaveLook.TEAL, WeaveLook.TEAL.lightened(0.3), 1.0)
var rng := RandomNumberGenerator.new()
var flash := 0.0


func _ready() -> void:
	rng.seed = 11
	add_child(scroll)
	var hex := WeaveLook.prism(6, HEX_R * 0.97, HEX_R * 0.97, 1.0)
	var col := WeaveLook.mat(Color.WHITE, Color.BLACK, 0.0, 0.25)
	var tile := [columns(hex), lanterns()]
	for k in range(-1, TILES_AHEAD):
		var at := Vector3(0, 0, -k * TILE_M)
		var mm := MultiMeshInstance3D.new()
		mm.multimesh = tile[0]
		mm.material_override = col
		mm.position = at
		mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		scroll.add_child(mm)
		var lit := MultiMeshInstance3D.new()
		lit.multimesh = tile[1]
		lit.material_override = lantern_mat
		lit.position = at
		lit.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		scroll.add_child(lit)
		for side in [-1, 1]:
			scroll.add_child(WeaveLook.box(Vector3(0.05, 0.03, TILE_M), edge_mat, at + Vector3(side * (CAUSEWAY_X + 0.3), 0.02, -TILE_M / 2.0)))
	var floor_mesh := PlaneMesh.new()
	floor_mesh.size = Vector2(200, 400)
	add_child(WeaveLook.part(floor_mesh, WeaveLook.mat(WeaveLook.SHADE.lerp(WeaveLook.BASALT, 0.3)), Vector3(0, -0.6, -150)))


func dress(env: Environment, moon: DirectionalLight3D) -> void:
	var sky := ShaderMaterial.new()
	sky.shader = preload("res://weave/sky.gdshader")
	sky.set_shader_parameter("moon_dir", MOON_TOWARD.normalized())
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	env.sky.sky_material = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.22, 0.27, 0.42)
	env.ambient_light_energy = 0.4
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_light_color = Color(0.04, 0.1, 0.15)
	env.fog_density = 0.012
	env.fog_sky_affect = 0.0
	moon.basis = Basis.looking_at(-MOON_TOWARD.normalized())
	moon.light_color = WeaveLook.MOON
	moon.light_energy = 0.8


# Heights stepping up away from the causeway, with noise, so the gorge reads as stairs of columns.
func height(x: float) -> float:
	var ax := absf(x)
	if ax < CAUSEWAY_X:
		return -rng.randf_range(0.0, 0.05)
	if ax < SIDE_X:
		var u := (ax - CAUSEWAY_X) / (SIDE_X - CAUSEWAY_X)
		return 0.25 + 6.0 * u * u + rng.randf_range(-0.2, 0.9) * (0.3 + u)
	return 7.0 + rng.randf_range(0.0, 9.0)


# One tile of columns on hex grids: small ones on the causeway and up the near sides, twice as big further up, big
# ones in the cliffs. Counts matter: every column is edges for MSAA to resolve.
func columns(hex: Mesh) -> MultiMesh:
	var xfs: Array[Transform3D] = []
	var colours: Array[Color] = []
	for zone in [[1.0, 0.0, NEAR_X], [2.0, NEAR_X, SIDE_X]]:
		var r: float = HEX_R * zone[0]
		var dx := r * 1.5
		var dz := r * sqrt(3.0)
		for i in range(-int(zone[2] / dx), int(zone[2] / dx) + 1):
			var x := i * dx
			if absf(x) < zone[1] or absf(x) >= zone[2]:
				continue
			for j in int(TILE_M / dz):
				var z := -(j + (0.5 if i % 2 else 0.0)) * dz
				var h := height(x)
				var depth := 3.0
				xfs.append(Transform3D(Basis.from_scale(Vector3(zone[0], h + depth, zone[0])), Vector3(x, (h - depth) / 2.0, z)))
				var tone := rng.randf_range(0.0, 1.0)
				colours.append((WeaveLook.BASALT.lerp(WeaveLook.BASALT_TOP, tone * 0.6) if absf(x) < CAUSEWAY_X else WeaveLook.BASALT.lerp(WeaveLook.SLATE, tone * 0.35)))
	for side in [-1, 1]:
		for j in int(TILE_M / 4.0):
			var r := rng.randf_range(1.5, 2.5)
			var h := height(CLIFF_X) * 1.4
			var x: float = side * (SIDE_X + 2.0 + rng.randf_range(0.0, CLIFF_X - SIDE_X))
			xfs.append(Transform3D(Basis.from_scale(Vector3(r / HEX_R, h + 3.0, r / HEX_R)), Vector3(x, (h - 3.0) / 2.0, -j * 4.0 - rng.randf() * 4.0)))
			colours.append(WeaveLook.BASALT.lerp(WeaveLook.SHADE, rng.randf_range(0.1, 0.4)))
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = hex
	mm.instance_count = xfs.size()
	for k in xfs.size():
		mm.set_instance_transform(k, xfs[k])
		mm.set_instance_color(k, colours[k])
	return mm


# Small teal crystals on top of every LANTERN_EVERY-th row of the first side columns; they flash on the beat.
func lanterns() -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = WeaveLook.gem(0.12, 4, 2)
	var spots: Array[Transform3D] = []
	var dz := HEX_R * sqrt(3.0)
	for side in [-1, 1]:
		for j in range(0, int(TILE_M / dz), LANTERN_EVERY):
			spots.append(Transform3D(Basis.from_scale(Vector3(1, 1.8, 1)), Vector3(side * (CAUSEWAY_X + 1.5), 1.0, -j * dz)))
	mm.instance_count = spots.size()
	for k in spots.size():
		mm.set_instance_transform(k, spots[k])
	return mm


func beat() -> void:
	flash = 1.0


func sync(travel: float, delta: float) -> void:
	scroll.position.z = fposmod(travel, TILE_M)
	flash *= exp(-6.0 * delta)
	lantern_mat.set_shader_parameter("energy", 0.6 + 3.0 * flash)
	edge_mat.set_shader_parameter("energy", 0.4 + 1.2 * flash)
