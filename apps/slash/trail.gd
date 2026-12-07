extends MeshInstance3D

# A ribbon over the blade's last few positions, outer part only, fading with age. Rebuilt every frame in world space.

const FRAMES := 12
const FROM := 0.25
const MIN_MPS := 1.2

var color := Color.WHITE
var on := true
var samples: Array[PackedVector3Array] = []
var im := ImmediateMesh.new()


func _ready() -> void:
	top_level = true
	mesh = im
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := SlashStage.shader("glow")
	m.set_shader_parameter("soft", 0.0)
	m.set_shader_parameter("energy", 4.0)
	material_override = m


func push(ring: Vector3, tip: Vector3, speed: float) -> void:
	samples.push_front(PackedVector3Array([ring.lerp(tip, FROM), tip, Vector3(speed, 0, 0)]))
	samples.resize(mini(samples.size(), FRAMES))
	im.clear_surfaces()
	if not on or samples.size() < 2:
		return
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in samples.size():
		var s := samples[i]
		var fade := pow(1.0 - float(i) / (FRAMES - 1), 2.0) * clampf((s[2].x - MIN_MPS) / 3.0, 0.0, 1.0)
		im.surface_set_color(Color(color, 0.0))
		im.surface_add_vertex(s[0])
		im.surface_set_color(Color(color, fade))
		im.surface_add_vertex(s[1])
	im.surface_end()


func clear() -> void:
	samples.clear()
	im.clear_surfaces()
