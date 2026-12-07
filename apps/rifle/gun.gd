class_name RifleGun
extends Node3D
# The drawn rifle, a straight-pull rimfire in the rifle frame (frame.gd): walnut stock, blued receiver and barrel,
# fibre-optic irons or a scope. The barrel is built along RifleFrame.bore(theta) and ends at the muzzle, so what you
# see is the firing ray (test_look). Firing kicks `body` up and back about the butt; the ray was taken before it.
#
# Scope: a second camera renders down the scope axis with the field of view divided by the power, into a small
# square viewport; the ocular lens samples it by the direction from each eye (EYE_OFFSET), which is how an image at
# infinity behaves, so the picture and the reticle hold still as the head moves and only the exit pupil vignettes.
# It renders only while an eye is behind the ocular and looking along it.

const SCOPE_SHADER := preload("res://rifle/scope.gdshader")
const KICK_BACK_M := 0.03
const KICK_DEG := 5.0
const SETTLE := 16.0
const FLASH_S := 0.045
const SCOPE_FRONT_Z := -0.34
const SCOPE_BACK_Z := 0.03
const OCULAR_Z := 0.05
const LENS_R := 0.018
# The ocular's apparent half field, about 26 degrees across like a common hunting scope.
const APPARENT_HALF_DEG := 13.0
# An eye counts as at the scope within this of the ocular, looking within LOOK_DEG of its axis.
const EYE_NEAR_M := 0.3
const LOOK_DEG := 35.0
# Floating words live on this render layer, which the scope's camera leaves out.
const HUD_LAYER := 2

var theta := 0.0
var trigger_left := false
var scoped := false
var power := 4.0
var kick := 0.0
var flash_left := 0.0
var eye: Node3D

var body := Node3D.new()
var barrel: MeshInstance3D
var irons := Node3D.new()
var front_dot: MeshInstance3D
var scope := Node3D.new()
var bolt := Node3D.new()
var flash := Node3D.new()
var flash_light := OmniLight3D.new()
var lens: MeshInstance3D
var lens_mat := ShaderMaterial.new()
var view := SubViewport.new()
var cam := Camera3D.new()


func _init(p_theta := 0.0, p_trigger_left := false) -> void:
	theta = p_theta
	trigger_left = p_trigger_left
	add_child(body)
	build()
	flash.position = RifleFrame.muzzle()
	flash.visible = false
	add_child(flash)
	build_flash()
	view.size = Vector2i(512, 512)
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	view.msaa_3d = Viewport.MSAA_DISABLED
	view.positional_shadow_atlas_size = 0
	view.add_child(cam)
	cam.near = 0.5
	cam.cull_mask = ~HUD_LAYER
	cam.far = 600.0
	add_child(view)
	set_power(power)


func add(n: MeshInstance3D, to: Node3D = body) -> MeshInstance3D:
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	to.add_child(n)
	return n


func build() -> void:
	var wood := RifleLook.walnut()
	var steel := RifleLook.blued()
	var by := RifleFrame.BORE_Y
	# Stock: butt and comb behind the grip, rubber pad at the shoulder; pistol grip raked through the rear palm.
	add(RifleLook.box(Vector3(0.042, 0.11, 0.25), wood, Vector3(0, 0.0, 0.2)))
	add(RifleLook.box(Vector3(0.038, 0.035, 0.24), wood, Vector3(0, 0.055, 0.19)))
	add(RifleLook.box(Vector3(0.044, 0.15, 0.018), RifleLook.rubber(), Vector3(0, 0.01, RifleFrame.BUTT.z)))
	add(RifleLook.box(Vector3(0.036, 0.12, 0.05), wood, Vector3(0, -0.01, 0.03), Basis(Vector3.RIGHT, deg_to_rad(-18.0))))
	add(RifleLook.box(Vector3(0.04, 0.05, 0.12), wood, Vector3(0, 0.045, 0.02)))
	# Fore-end under the barrel, where the front palm goes.
	var fore: Array = RifleFrame.FORE_END
	add(RifleLook.box(Vector3(0.046, 0.05, fore[0].z - fore[1].z + 0.04), wood, Vector3(0, 0.035, (fore[0].z + fore[1].z) / 2.0)))
	# Receiver, trigger guard and trigger, magazine.
	add(RifleLook.box(Vector3(0.032, 0.034, 0.17), steel, Vector3(0, by - 0.006, -0.045)))
	add(RifleLook.cylinder(0.011, 0.014, 0.03, steel, Vector3(0, by - 0.004, 0.05), Basis(Vector3.RIGHT, PI / 2.0), 10))
	add(RifleLook.box(Vector3(0.008, 0.006, 0.07), steel, Vector3(0, 0.006, -0.04)))
	add(RifleLook.box(Vector3(0.006, 0.03, 0.006), steel, Vector3(0, 0.022, -0.035), Basis(Vector3.RIGHT, deg_to_rad(15.0))))
	add(RifleLook.box(Vector3(0.026, 0.05, 0.05), steel, RifleFrame.MAG + Vector3(0, -0.005, 0)))
	# Barrel: exactly the bore line from the breech to the muzzle (test_look).
	var dir := RifleFrame.bore(theta)
	var length := absf(RifleFrame.MUZZLE_Z - RifleFrame.BREECH_Z) / -dir.z
	barrel = add(RifleLook.cylinder(RifleFrame.BORE_R, RifleFrame.BORE_R, length, steel, RifleFrame.muzzle() - dir * length / 2.0, RifleLook.along(dir), 16))
	# Straight-pull bolt: body in the receiver, handle out to the knob on the trigger hand's side.
	body.add_child(bolt)
	var knob := RifleFrame.bolt_knob(trigger_left)
	add(RifleLook.box(Vector3(0.018, 0.014, 0.09), steel, Vector3(0, by + 0.004, -0.01)), bolt)
	add(RifleLook.cylinder(0.005, 0.005, absf(knob.x), steel, Vector3(knob.x / 2.0, by, knob.z), Basis(Vector3.BACK, PI / 2.0)), bolt)
	add(RifleLook.sphere(0.012, RifleLook.rubber(), knob), bolt)
	build_irons()
	build_scope()


# Fibre-optic open sights: a rear blade with a U notch and a green dot each side, a front post with a red dot. The
# sight line passes through the three dots; the red dot sits on the target.
func build_irons() -> void:
	body.add_child(irons)
	var steel := RifleLook.blued()
	var line := RifleFrame.sight_y(false)
	var notch := 0.0045
	for side in [-1.0, 1.0]:
		var x: float = side * (notch + 0.006)
		add(RifleLook.box(Vector3(0.012, line - RifleFrame.BORE_Y + 0.004, 0.006), steel, Vector3(x, (line + RifleFrame.BORE_Y) / 2.0 - 0.002, RifleFrame.REAR_SIGHT_Z)), irons)
		add(RifleLook.cylinder(0.0022, 0.0022, 0.004, RifleLook.glow(RifleLook.FIBRE_REAR, 1.4), Vector3(x, line, RifleFrame.REAR_SIGHT_Z + 0.004), Basis(Vector3.RIGHT, PI / 2.0), 8), irons)
	var front_base := RifleFrame.BORE_Y - (RifleFrame.FRONT_SIGHT_Z - RifleFrame.MUZZLE_Z) * tan(theta) + RifleFrame.BORE_R
	add(RifleLook.box(Vector3(0.006, line - front_base, 0.008), steel, Vector3(0, (line + front_base) / 2.0, RifleFrame.FRONT_SIGHT_Z)), irons)
	front_dot = add(RifleLook.cylinder(0.003, 0.003, 0.012, RifleLook.glow(RifleLook.FIBRE_FRONT, 1.6), Vector3(0, line, RifleFrame.FRONT_SIGHT_Z), Basis(Vector3.RIGHT, PI / 2.0), 8), irons)
	for side in [-1.0, 1.0]:
		add(RifleLook.box(Vector3(0.003, 0.02, 0.016), steel, Vector3(side * 0.011, line - 0.004, RifleFrame.FRONT_SIGHT_Z)), irons)


func build_scope() -> void:
	body.add_child(scope)
	var steel := RifleLook.blued()
	var y := RifleFrame.sight_y(true)
	var along := Basis(Vector3.RIGHT, PI / 2.0)
	add(RifleLook.cylinder(0.013, 0.013, SCOPE_BACK_Z - SCOPE_FRONT_Z, steel, Vector3(0, y, (SCOPE_BACK_Z + SCOPE_FRONT_Z) / 2.0), along, 16), scope)
	add(RifleLook.cylinder(0.022, 0.014, 0.09, steel, Vector3(0, y, SCOPE_FRONT_Z - 0.02), along, 16), scope)
	add(RifleLook.cylinder(0.014, 0.02, 0.05, steel, Vector3(0, y, OCULAR_Z - 0.025), along, 16), scope)
	add(RifleLook.cylinder(0.016, 0.016, 0.03, steel, Vector3(0, y, -0.1), along, 16), scope)
	for z in [-0.22, -0.0]:
		add(RifleLook.box(Vector3(0.012, y - RifleFrame.BORE_Y, 0.014), steel, Vector3(0, (y + RifleFrame.BORE_Y) / 2.0, z)), scope)
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * LENS_R * 2.0
	lens_mat.shader = SCOPE_SHADER
	lens_mat.set_shader_parameter("view_tex", view.get_texture())
	lens_mat.set_shader_parameter("lens_r", LENS_R)
	lens = add(RifleLook.part(quad, lens_mat, Vector3(0, y, OCULAR_Z)), scope)


func build_flash() -> void:
	var hot := RifleLook.puff(Color(1.0, 0.85, 0.55), true)
	for i in 3:
		var q := QuadMesh.new()
		q.size = Vector2.ONE * (0.12 - i * 0.03)
		var n := MeshInstance3D.new()
		n.mesh = q
		n.material_override = hot
		n.position = Vector3(0, 0, -0.03 - i * 0.04)
		n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		flash.add_child(n)
	flash_light.light_color = Color(1.0, 0.75, 0.45)
	flash_light.omni_range = 3.0
	flash_light.light_energy = 0.0
	flash_light.shadow_enabled = false
	flash.add_child(flash_light)


func set_sights(p_scoped: bool, p_power: float) -> void:
	scoped = p_scoped
	irons.visible = not scoped
	scope.visible = scoped
	set_power(p_power)


func set_power(p: float) -> void:
	power = p
	cam.fov = rad_to_deg(2.0 * atan(tan(deg_to_rad(APPARENT_HALF_DEG)) / power))
	lens_mat.set_shader_parameter("power", power)
	lens_mat.set_shader_parameter("tan_half", tan(deg_to_rad(cam.fov / 2.0)))


func set_scope_resolution(px: int) -> void:
	view.size = Vector2i(px, px)


func set_bolt(open: float) -> void:
	bolt.position = Vector3(0, 0, RifleFrame.BOLT_TRAVEL * open)


func fire() -> void:
	kick = 1.0
	flash_left = FLASH_S
	flash.visible = true
	flash.rotation.z = randf() * TAU
	flash_light.light_energy = 2.5


# The scope's axis in world space, origin at the ocular; -Z looks out.
func ocular() -> Transform3D:
	return body.global_transform * Transform3D(Basis.IDENTITY, Vector3(0, RifleFrame.sight_y(true), OCULAR_Z))


func _process(delta: float) -> void:
	kick *= exp(-SETTLE * delta)
	var pivot := RifleFrame.BUTT
	body.transform = Transform3D(Basis.IDENTITY, pivot + Vector3(0, 0, KICK_BACK_M * kick)) * Transform3D(Basis(Vector3.RIGHT, deg_to_rad(KICK_DEG) * kick), Vector3.ZERO) * Transform3D(Basis.IDENTITY, -pivot)
	flash_left -= delta
	flash.visible = flash_left > 0.0
	flash_light.light_energy = flash_light.light_energy * exp(-50.0 * delta) if flash.visible else 0.0
	update_scope()


func update_scope() -> void:
	var live := scoped and visible and eye != null and looking_through()
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS if live else SubViewport.UPDATE_DISABLED
	lens_mat.set_shader_parameter("live", live)
	if not scoped or not is_inside_tree():
		return
	var o := ocular()
	cam.global_transform = Transform3D(o.basis.orthonormalized(), o * Vector3(0, 0, SCOPE_FRONT_Z - OCULAR_Z))
	lens_mat.set_shader_parameter("to_scope", Projection(o.affine_inverse()))


func looking_through() -> bool:
	var o := ocular()
	var head := eye.global_transform
	return head.origin.distance_to(o.origin) < EYE_NEAR_M and (-head.basis.z).angle_to(-o.basis.z) < deg_to_rad(LOOK_DEG)
