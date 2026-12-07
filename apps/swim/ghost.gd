class_name SwimGhost
extends Node3D

# See-through arms at the swimmer's own shoulders doing the lesson's stroke (SwimCues paths), to follow. In the room's
# frame (a child of the rig's origin).

const COLOUR := Color(0.5, 0.9, 1.0, 0.35)

var parts := {}


func _init() -> void:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = COLOUR
	mat.no_depth_test = true
	mat.render_priority = 10
	for side in ["left", "right"]:
		var hand := MeshInstance3D.new()
		var s := SphereMesh.new()
		s.radius = 0.06
		s.height = 0.12
		s.material = mat
		hand.mesh = s
		var arm := MeshInstance3D.new()
		var c := CapsuleMesh.new()
		c.radius = 0.035
		c.material = mat
		arm.mesh = c
		for m: MeshInstance3D in [hand, arm]:
			m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(m)
		parts[side] = {"hand": hand, "arm": arm}


func show_stroke(kind: String, t: float, sim: SwimSim) -> void:
	visible = kind != ""
	if not visible:
		return
	var turn := Basis(Vector3.UP, sim.face_yaw)
	for side in parts:
		var h := SwimCues.hand(kind, side, t)
		var shoulder := sim.anchor + turn * Vector3(SwimCues.SHOULDER_X * (-1.0 if side == "left" else 1.0), 0.0, 0.0)
		var at: Vector3 = sim.anchor + turn * h.at
		parts[side].hand.position = at
		var arm: MeshInstance3D = parts[side].arm
		arm.mesh.height = maxf(shoulder.distance_to(at), 0.08)
		Body.span(arm, shoulder, at)
