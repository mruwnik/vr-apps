class_name RifleAtmosphere
extends Node
# Sky, sun, fog and render quality. The sky is one of common/backgrounds.json's photographs (or the procedural sky),
# its sun sets the light, and the ground shader fades the field into the photo's own ground far out.

const PROCEDURAL := "procedural"
# Photos whose view down -Z is open country.
const YAWS := {"alps_field": 290.0, "immenstadter_horn": 40.0, "goegap": 0.0, "snowy_field": 0.0, "qwantani_sunset": 160.0}
const QUALITIES := ["low", "medium", "high"]

var environment: Environment
var sun: DirectionalLight3D
var procedural_sky: Material
var showing := ""
var pending := ""


func _init(env: Environment, p_sun: DirectionalLight3D) -> void:
	environment = env
	sun = p_sun
	procedural_sky = env.sky.sky_material
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_density = 0.0009
	env.fog_aerial_perspective = 0.8
	env.fog_sky_affect = 0.0
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_white = 6.0
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.ambient_light_energy = 1.0


static func setting() -> Dictionary:
	return {"key": "sky", "type": "choice", "label": "sky", "default": "alpine meadow", "group": "look",
			"options": [PROCEDURAL] + Backgrounds.entries().map(func(e: Dictionary) -> String: return e.title)}


static func quality_setting() -> Dictionary:
	return {"key": "quality", "type": "choice", "label": "graphics", "default": "medium", "group": "look", "options": QUALITIES}


func select(title: String) -> void:
	if title == showing or title == pending:
		return
	if title == PROCEDURAL:
		pending = ""
		showing = title
		environment.sky.sky_material = procedural_sky
		environment.sky_rotation = Vector3.ZERO
		RifleLook.ground().set_shader_parameter("photo", false)
		return
	var found := Backgrounds.entries().filter(func(x: Dictionary) -> bool: return x.title == title)
	if found.is_empty() or not FileAccess.file_exists(Backgrounds.path_for(found[0])):
		return
	var e: Dictionary = found[0]
	pending = title
	WorkerThreadPool.add_task(func() -> void:
		var tex := Backgrounds.load_texture(e)
		(func() -> void:
			if pending == title:
				show_photo(e, tex)).call_deferred())


func show_photo(e: Dictionary, tex: Texture2D) -> void:
	showing = e.title
	pending = ""
	var yaw := deg_to_rad(YAWS.get(e.id, e.get("yaw", 0.0)))
	var sky := PanoramaSkyMaterial.new()
	sky.panorama = tex
	sky.energy_multiplier = e.get("exposure", 1.0)
	environment.sky.sky_material = sky
	environment.sky_rotation = Vector3(0, yaw, 0)
	var ground: ShaderMaterial = RifleLook.ground()
	ground.set_shader_parameter("photo", true)
	ground.set_shader_parameter("panorama", tex)
	ground.set_shader_parameter("yaw", yaw)
	ground.set_shader_parameter("energy", sky.energy_multiplier)
	if not e.has("sun"):
		sun.light_energy = 0.0
		return
	var towards := Basis(Vector3.UP, yaw) * Backgrounds.direction_of(Vector2(e.sun[0], e.sun[1]))
	sun.transform = Transform3D(Basis.looking_at(-towards, Vector3.UP if absf(towards.y) < 0.99 else Vector3.BACK), sun.position)
	sun.light_color = Color(e.get("sun_color", "fff2e0"))
	sun.light_energy = e.get("sun_energy", 1.0) * 1.4


# Low: no MSAA, one short shadow split, sparse effects, small scope picture. Medium: 2x MSAA, two splits. High: 4x,
# four splits, glow. Returns the level's index.
func set_quality(q: String, viewport: Viewport) -> int:
	var i := maxi(QUALITIES.find(q), 0)
	RifleFx.quality = i
	sun.shadow_enabled = true
	sun.directional_shadow_mode = [DirectionalLight3D.SHADOW_ORTHOGONAL, DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS, DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS][i]
	sun.directional_shadow_max_distance = [20.0, 50.0, 80.0][i]
	sun.shadow_blur = 1.0
	viewport.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][i]
	environment.glow_enabled = i == 2
	environment.glow_intensity = 0.5
	environment.glow_hdr_threshold = 1.2
	return i


func status() -> Dictionary:
	return {"sky": showing, "sky_loading": pending}
