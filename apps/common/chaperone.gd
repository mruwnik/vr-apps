class_name Chaperone
extends MeshInstance3D

# The room's boundary and obstacles as walls of grid that fade in near the head or a hand. A child of the XR origin
# placed at stage_from_room, so it is drawn in room space.

const HEIGHT := 2.2
const SHADER := preload("res://common/chaperone.gdshader")

var rig: Node3D


func _init(p_rig: Node3D) -> void:
	rig = p_rig
	material_override = ShaderMaterial.new()
	material_override.shader = SHADER
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


# `outline` replaces the room's boundary when it has none (the runtime's play area, room space).
func show_room(config: Dictionary, outline := []) -> void:
	transform = Room.stage_from_room(config)
	var b := Room.boundary(config)
	mesh = walls([{"outline": b if b.size() >= 3 else outline, "top": HEIGHT}] + Room.obstacles(config))


# Prisms {"outline": [Vector2], "top": m, "open": an unclosed polyline}.
static func walls(prisms: Array) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var any := false
	for p in prisms:
		var o: Array = p.outline
		var along := 0.0
		var open: bool = p.get("open", false)
		for i in (o.size() - 1 if open else o.size()) if o.size() >= (2 if open else 3) else 0:
			var a: Vector2 = o[i]
			var b: Vector2 = o[(i + 1) % o.size()]
			var u1 := along + a.distance_to(b)
			var quad := [[a, along, 0.0], [b, u1, 0.0], [b, u1, p.top], [a, along, 0.0], [b, u1, p.top], [a, along, p.top]]
			for v in quad:
				st.set_uv(Vector2(v[1], v[2]))
				st.add_vertex(Vector3(v[0].x, v[2], v[0].y))
			along = u1
			any = true
	return st.commit() if any else null


func _process(_delta: float) -> void:
	if mesh == null:
		return
	material_override.set_shader_parameter("head", rig.camera.global_position)
	material_override.set_shader_parameter("left", rig.left.global_position)
	material_override.set_shader_parameter("right", rig.right.global_position)
