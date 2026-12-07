class_name SoarScenery
extends Node3D

# What the condor sees: terrain (scenery_ground.gd), sky, haze, the launch ledge (scenery_ledge.gd) and the signs of
# thermals (scenery_thermals.gd). The sun stands in the same place under every sky, front left of the ledge's view
# out over the valley, so the ridge face is lit from the side and its relief reads.

const Ground := preload("res://soar/scenery_ground.gd")
const Thermals := preload("res://soar/scenery_thermals.gd")
const Ledge := preload("res://soar/scenery_ledge.gd")
const SKY := preload("res://soar/scenery_sky.gdshader")
const SCANS := "res://soar/textures.json"
const PROCEDURAL := "procedural"
# Photos usable as a sky, with how high (sine of elevation) their own hills reach and haze must cover. The others
# (valleys, forests, the desert's kopje) put mountainsides and trees far above the terrain's horizon.
const OPEN := {"qwantani_sunset": 0.18, "rogland_clear_night": 0.4}
const QUALITIES := ["low", "medium", "high"]
const SUN_TOWARDS := Vector3(-0.45, 0.0, -0.89)
const SUN_ELEVATION := 38.0
const FOG := 0.00011
const GROUND_EVERY_S := 0.25

var ground := Ground.new()
var thermals := Thermals.new()
var ledge := Ledge.new()
var sky := ShaderMaterial.new()
var showing := ""
var pending := ""
var since_ground := INF
var sun: DirectionalLight3D


static func settings() -> Array:
	return [
		{"key": "sky", "type": "choice", "label": "sky", "default": PROCEDURAL, "group": "look", "tab": "world",
				"options": [PROCEDURAL] + photos().map(func(e: Dictionary) -> String: return e.title)},
		{"key": "quality", "type": "choice", "label": "scenery detail", "default": "medium", "group": "look", "tab": "world",
				"options": QUALITIES},
		{"key": "haze", "type": "float", "label": "haze", "default": 1.0, "min": 0.0, "max": 3.0, "step": 0.1, "group": "look",
				"tab": "world"},
		{"key": "thermal_dust", "type": "float", "label": "thermal dust", "default": 1.0, "min": 0.0, "max": 1.0, "step": 0.1,
				"group": "look", "tab": "world"},
	]


static func photos() -> Array:
	return Backgrounds.entries().filter(func(e: Dictionary) -> bool: return e.id in OPEN)


static func scans() -> Dictionary:
	var out := {}
	for e: Dictionary in JSON.parse_string(FileAccess.get_file_as_string(SCANS)):
		out[e.id] = {"size": e.size_m[0], "albedo": Materials.compressed(Materials.scan_path(e, "albedo"), false),
				"normal": Materials.compressed(Materials.scan_path(e, "normal"), true)}
	return out


func build(terrain: SoarTerrain, air: SoarAir) -> void:
	var s := scans()
	var roles := {"rock": "cliff_side", "crag": "aerial_rocks_02", "grass": "withered_grass", "field": "aerial_grass_rock",
			"snow": "snow_field_aerial"}
	var textures := {}
	for role: String in roles:
		var scan: Dictionary = s[roles[role]]
		textures[role + "_albedo"] = scan.albedo
		textures[role + "_normal"] = scan.normal
		textures[role + "_size"] = scan.size
	sky.shader = SKY
	add_child(ground)
	ground.build(terrain, textures)
	add_child(thermals)
	thermals.build(air)
	add_child(ledge)
	ledge.build(terrain, air, rock_material(s.cliff_side))


func rock_material(scan: Dictionary) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = scan.albedo
	m.normal_enabled = scan.normal != null
	m.normal_texture = scan.normal
	m.albedo_color = Color(0.85, 0.82, 0.78)
	m.roughness = 0.9
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_triplanar_sharpness = 4.0
	m.uv1_scale = Vector3.ONE / scan.size
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m


func update(delta: float, viewer: Vector3) -> void:
	var real := get_process_delta_time()
	since_ground += real
	if since_ground >= GROUND_EVERY_S:
		since_ground = 0.0
		ground.update(viewer)
	thermals.update(delta, viewer, delta / real if real > 0.0 else 1.0)
	ledge.update(delta)


func apply(values: Dictionary, env: Environment, p_sun: DirectionalLight3D) -> void:
	sun = p_sun
	if env.sky == null:
		env.sky = Sky.new()
	env.sky.sky_material = sky
	env.background_mode = Environment.BG_SKY
	env.sky_rotation = Vector3.ZERO
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_density = FOG * float(values.get("haze", 1.0))
	env.fog_aerial_perspective = 1.0
	env.fog_sky_affect = 0.0
	thermals.haze = float(values.get("thermal_dust", 1.0))
	set_quality(maxi(QUALITIES.find(values.get("quality", "medium")), 0))
	select(values.get("sky", PROCEDURAL))


func set_quality(i: int) -> void:
	ground.range_scale = [0.6, 1.0, 1.5][i]
	ground.material.set_shader_parameter("near_m", [160.0, 260.0, 400.0][i])
	thermals.set_quality(i)
	sun.shadow_enabled = true
	sun.directional_shadow_mode = [DirectionalLight3D.SHADOW_ORTHOGONAL, DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS,
			DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS][i]
	sun.directional_shadow_max_distance = [150.0, 400.0, 1000.0][i]
	ground.shadow_m = sun.directional_shadow_max_distance
	sun.shadow_blur = 1.0


func select(title: String) -> void:
	if title == showing or title == pending:
		return
	if title == PROCEDURAL:
		pending = ""
		show_procedural()
		return
	var found := photos().filter(func(x: Dictionary) -> bool: return x.title == title)
	if found.is_empty() or not FileAccess.file_exists(Backgrounds.path_for(found[0])):
		show_procedural()
		return
	var e: Dictionary = found[0]
	pending = title
	WorkerThreadPool.add_task(func() -> void:
		var tex := Backgrounds.load_texture(e)
		(func() -> void:
			if pending == title:
				show_photo(e, tex)).call_deferred())


func show_procedural() -> void:
	showing = PROCEDURAL
	sky.set_shader_parameter("photo", false)
	var up := deg_to_rad(SUN_ELEVATION)
	light(SUN_TOWARDS * cos(up) + Vector3.UP * sin(up), Color("fff2e0"), 1.3)


func show_photo(e: Dictionary, tex: Texture2D) -> void:
	showing = e.title
	pending = ""
	var exposure: float = e.get("exposure", 1.0)
	var has_sun := e.has("sun")
	var from := Backgrounds.direction_of(Vector2(e.sun[0], e.sun[1])) if has_sun else SUN_TOWARDS
	# Turns the photo so its sun lands at SUN_TOWARDS's bearing.
	var yaw := atan2(SUN_TOWARDS.x, SUN_TOWARDS.z) - atan2(from.x, from.z)
	sky.set_shader_parameter("photo", true)
	sky.set_shader_parameter("panorama", tex)
	sky.set_shader_parameter("energy", exposure)
	sky.set_shader_parameter("yaw", yaw)
	sky.set_shader_parameter("band", OPEN[e.id])
	light(Basis(Vector3.UP, yaw) * from if has_sun else Vector3.UP, Color(e.get("sun_color", "fff2e0")),
			e.get("sun_energy", 1.0) * 1.1 if has_sun else 0.0)


func light(towards: Vector3, colour: Color, energy: float) -> void:
	sun.transform = Transform3D(Basis.looking_at(-towards, Vector3.UP if absf(towards.y) < 0.99 else Vector3.BACK), sun.position)
	sun.light_color = colour
	sun.light_energy = energy
	# Without a sun (night) clouds are lit by the sky alone.
	thermals.set_sun(towards, energy if energy > 0.0 else 0.12)


func status() -> Dictionary:
	return {"sky": showing, "sky_loading": pending}.merged(ground.status()).merged(thermals.status())
