class_name Backgrounds
extends Node3D

# Photographic 360° backgrounds (backgrounds.json, files from tools/fetch_backgrounds.py) or the app's own procedural
# scene. A photo is the sky, and a ground disc shows its lower half projected from `eye`: from there the disc and the
# sky line up at every distance, and nearby the disc gives the ground real depth and catches the sun's shadows.

const MANIFEST := "res://common/backgrounds.json"
const PROCEDURAL := "procedural lake & mountains"
const GROUND_RADIUS := 2000.0
const GROUND_SHADER := preload("res://common/ground.gdshader")

var environment: Environment
var sun: DirectionalLight3D
var procedural: Array
var eye: Vector3
var ground := MeshInstance3D.new()
var original: Dictionary
var showing := PROCEDURAL
var pending := ""
var hitch := {"ms": 0.0, "until": 0}


static func entries() -> Array:
	return JSON.parse_string(FileAccess.get_file_as_string(MANIFEST))


static func setting() -> Dictionary:
	return {"key": "background", "type": "choice", "label": "background", "default": PROCEDURAL,
			"options": [PROCEDURAL] + entries().map(func(e: Dictionary) -> String: return e.title)}


static func path_for(e: Dictionary) -> String:
	return ProjectSettings.globalize_path("res://").path_join("../assets/backgrounds/%s/%s_%s.hdr" % [e.id, e.id, e.resolution]).simplify_path()


# Godot's panorama mapping (sky.glsl): u = atan(x, -z) / TAU, v = acos(y) / PI.
static func direction_of(uv: Vector2) -> Vector3:
	var a := uv.x * TAU
	var p := uv.y * PI
	return Vector3(sin(p) * sin(a), cos(p), -sin(p) * cos(a))


static func uv_of(d: Vector3) -> Vector2:
	return Vector2(fposmod(atan2(d.x, -d.z), TAU) / TAU, acos(clampf(d.y, -1, 1)) / PI)


# Runs on a worker thread. An uncompressed 8k panorama (128 MB) stalls the first frame that draws it by about 80 ms;
# as BC6H with mipmaps (43 MB) it doesn't. Compressing takes about 3 s with a GPU (minutes headless), so the result
# is kept next to the download: width and height as u32, then the image data.
static func load_texture(e: Dictionary) -> ImageTexture:
	var cache := path_for(e).get_basename() + ".bc6h"
	var f := FileAccess.open(cache, FileAccess.READ)
	if f:
		var w := f.get_32()
		var h := f.get_32()
		var img := Image.create_from_data(w, h, true, Image.FORMAT_BPTC_RGBFU, f.get_buffer(f.get_length() - 8))
		if not img.is_empty():
			return ImageTexture.create_from_image(img)
	var img := Image.load_from_file(path_for(e))
	img.convert(Image.FORMAT_RGBH)
	img.generate_mipmaps()
	img.compress(Image.COMPRESS_BPTC)
	var out := FileAccess.open(cache + ".part", FileAccess.WRITE)
	out.store_32(img.get_width())
	out.store_32(img.get_height())
	out.store_buffer(img.get_data())
	out.close()
	DirAccess.rename_absolute(cache + ".part", cache)
	return ImageTexture.create_from_image(img)


# `procedural`: nodes shown only with the app's own scene. `eye`: where a standing viewer's eyes usually are.
func _init(env: Environment, p_sun: DirectionalLight3D, p_procedural: Array, ground_y: float, p_eye: Vector3) -> void:
	environment = env
	sun = p_sun
	procedural = p_procedural
	eye = p_eye
	original = {"sky": env.sky.sky_material, "fog": env.fog_enabled, "rotation": env.sky_rotation, "sun": sun.transform,
			"color": sun.light_color, "energy": sun.light_energy}
	var disc := PlaneMesh.new()
	disc.size = Vector2.ONE * 2 * GROUND_RADIUS
	ground.mesh = disc
	ground.position = Vector3(eye.x, ground_y, eye.z)
	ground.material_override = ShaderMaterial.new()
	ground.material_override.shader = GROUND_SHADER
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ground.visible = false
	add_child(ground)


func select(title: String) -> void:
	if title == showing or title == pending:
		return
	hitch = {"ms": 0.0, "until": Time.get_ticks_msec() + 3000}
	if title == PROCEDURAL:
		pending = ""
		show_procedural()
		return
	var e: Dictionary = entries()[entries().find_custom(func(x: Dictionary) -> bool: return x.title == title)]
	pending = title
	WorkerThreadPool.add_task(func() -> void:
		var tex := load_texture(e)
		(func() -> void:
			if pending == title:
				show_photo(e, tex)).call_deferred())


func show_procedural() -> void:
	showing = PROCEDURAL
	environment.sky.sky_material = original.sky
	environment.fog_enabled = original.fog
	environment.sky_rotation = original.rotation
	sun.transform = original.sun
	sun.light_color = original.color
	sun.light_energy = original.energy
	for n in procedural:
		n.visible = true
	ground.visible = false


func show_photo(e: Dictionary, tex: Texture2D) -> void:
	showing = e.title
	pending = ""
	var yaw := deg_to_rad(e.get("yaw", 0.0))
	var exposure: float = e.get("exposure", 1.0)
	var sky := PanoramaSkyMaterial.new()
	sky.panorama = tex
	sky.energy_multiplier = exposure
	environment.sky.sky_material = sky
	environment.sky_rotation = Vector3(0, yaw, 0)
	environment.fog_enabled = false
	var has_sun := e.has("sun")
	var towards := Basis(Vector3.UP, yaw) * (direction_of(Vector2(e.sun[0], e.sun[1])) if has_sun else Vector3.UP)
	sun.transform = Transform3D(Basis.looking_at(-towards, Vector3.UP if absf(towards.y) < 0.99 else Vector3.BACK), sun.position)
	sun.light_color = Color(e.get("sun_color", "fff2e0"))
	sun.light_energy = e.get("sun_energy", 1.0) if has_sun else 0.0
	var m: ShaderMaterial = ground.material_override
	m.set_shader_parameter("panorama", tex)
	m.set_shader_parameter("eye", eye)
	m.set_shader_parameter("yaw", yaw)
	m.set_shader_parameter("energy", exposure)
	m.set_shader_parameter("shade", e.get("shade", 0.6) if has_sun else 0.0)
	for n in procedural:
		n.visible = false
	ground.visible = true


func _process(delta: float) -> void:
	if Time.get_ticks_msec() < hitch.until:
		hitch.ms = maxf(hitch.ms, delta * 1000.0)


# For the app's status: what shows, what loads, and the longest frame in the 3 s after the last switch.
func status() -> Dictionary:
	return {"background": showing, "loading": pending, "switch_worst_frame_ms": snappedf(hitch.ms, 0.1)}
