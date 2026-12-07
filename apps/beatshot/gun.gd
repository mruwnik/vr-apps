class_name BeatshotGun
extends Node3D
# The drawn pistol, in PistolPose's frame: the bore is the firing ray itself (x = y = 0, out along -Z), the muzzle
# MUZZLE_M down it. The grip is the wand's handle, through the fist at the grip angle (set_grip); no hand is drawn.
# Firing kicks the gun up and back about the fist and flashes the muzzle; the ray was taken before the kick.

const MUZZLE_M := 0.2
const BORE_R := 0.017
# The fist (Controls.VIVE_GRIP's origin) in PistolPose's frame, whatever the grip angle.
const FIST := Vector3(0, -PistolPose.BORE_ABOVE_M, -PistolPose.BORE_BACK_M)
const GRIP_PIVOT := FIST
const GRIP_M := 0.13
const KICK_BACK_M := 0.035
const KICK_DEG := 14.0
const SETTLE := 22.0
const FLASH_S := 0.05

var accent: Color
var body := Node3D.new()
var barrel: MeshInstance3D
var grip := Node3D.new()
var stripe: ShaderMaterial
var flash := Node3D.new()
var light := OmniLight3D.new()
var kick := 0.0
var lights := true
var flash_left := 0.0


func _init(p_accent: Color, grip_deg := PistolPose.DEFAULT_DEG) -> void:
	accent = p_accent
	add_to_group("beatshot_guns")
	stripe = BeatshotLook.live(accent, accent, 0.6)
	body.position = GRIP_PIVOT
	add_child(body)
	build()
	set_grip(grip_deg)
	flash.position = Vector3(0, 0, -MUZZLE_M)
	flash.visible = false
	add_child(flash)
	build_flash()


# Parts are placed in the pistol frame and hung off `body`, whose origin is the recoil pivot.
func add(n: Node3D, parent: Node3D = body) -> Node3D:
	if parent == body:
		n.position -= GRIP_PIVOT
	if n is GeometryInstance3D:
		n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(n)
	return n


# The handle runs down from the fist at grip_deg to the bore, along the wand's own handle.
func set_grip(grip_deg: float) -> void:
	grip.basis = Basis(Vector3.RIGHT, deg_to_rad(90.0 - grip_deg))


func build() -> void:
	var cream := BeatshotLook.mat(BeatshotLook.CREAM)
	var steel := BeatshotLook.mat(BeatshotLook.STEEL, Color.BLACK, 0.0, 0.4)
	var along := Basis(Vector3.RIGHT, PI / 2.0)
	# Slide: a chunky block over the bore, its nose bevelled down onto the barrel.
	add(BeatshotLook.box(Vector3(0.046, 0.05, 0.2), cream, Vector3(0, 0.012, -0.05)))
	add(BeatshotLook.part(BeatshotLook.prism(4, 0.035, 0.022, 0.03), cream, Vector3(0, 0.012, -0.165), along * Basis(Vector3.UP, PI / 4.0)))
	barrel = add(BeatshotLook.part(BeatshotLook.prism(6, BORE_R, BORE_R, 0.06), steel, Vector3(0, 0, -MUZZLE_M + 0.03), along)) as MeshInstance3D
	add(BeatshotLook.part(BeatshotLook.prism(6, BORE_R * 0.6, BORE_R * 0.6, 0.004), BeatshotLook.unshaded(accent.lightened(0.3)), Vector3(0, 0, -MUZZLE_M - 0.001), along))
	# Accent stripes down both flanks and the sights.
	for side in [-1, 1]:
		add(BeatshotLook.box(Vector3(0.004, 0.012, 0.16), stripe, Vector3(side * 0.0235, 0.02, -0.05)))
	add(BeatshotLook.box(Vector3(0.008, 0.012, 0.012), stripe, Vector3(0, 0.043, -0.135)))
	add(BeatshotLook.box(Vector3(0.03, 0.012, 0.012), steel, Vector3(0, 0.043, 0.04)))
	# Frame, trigger guard and grip.
	add(BeatshotLook.box(Vector3(0.04, 0.028, 0.15), steel, Vector3(0, -0.026, -0.02)))
	add(BeatshotLook.box(Vector3(0.012, 0.008, 0.055), steel, Vector3(0, -0.068, -0.085)))
	add(BeatshotLook.box(Vector3(0.012, 0.035, 0.008), steel, Vector3(0, -0.052, -0.11)))
	add(BeatshotLook.box(Vector3(0.008, 0.024, 0.01), BeatshotLook.mat(accent), Vector3(0, -0.05, -0.08)))
	add(grip).position = FIST - GRIP_PIVOT
	add(BeatshotLook.box(Vector3(0.042, GRIP_M, 0.05), steel, Vector3(0, -0.01, 0)), grip)
	add(BeatshotLook.box(Vector3(0.048, 0.022, 0.058), BeatshotLook.mat(accent), Vector3(0, -0.01 - GRIP_M / 2.0, 0)), grip)
	add(BeatshotLook.box(Vector3(0.044, 0.03, 0.03), steel, Vector3(0, 0.0, 0.065)))


# A four-pointed comic star in the hand's colour around a white-hot core, and a quick light.
func build_flash() -> void:
	var hot := BeatshotLook.unshaded(Color(1, 1, 0.9, 0.95), true)
	var tint := BeatshotLook.unshaded(Color(accent, 0.9), true)
	var along := Basis(Vector3.RIGHT, -PI / 2.0)
	flash.add_child(BeatshotLook.part(BeatshotLook.prism(4, 0.0, 0.05, 0.16), tint, Vector3(0, 0, -0.08), along))
	for a in 4:
		var spoke := Basis(Vector3.BACK, a * PI / 2.0)
		flash.add_child(BeatshotLook.part(BeatshotLook.prism(3, 0.018, 0.0, 0.09), tint, spoke * Vector3(0, 0.045, -0.01), spoke))
	flash.add_child(BeatshotLook.part(BeatshotLook.gem(0.03, 4, 2), hot))
	for n: MeshInstance3D in flash.get_children():
		n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	light.light_color = accent.lightened(0.4)
	light.omni_range = 2.5
	light.light_energy = 0.0
	light.shadow_enabled = false
	flash.add_child(light)


func muzzle() -> Vector3:
	return to_global(Vector3(0, 0, -MUZZLE_M))


func fire() -> void:
	kick = 1.0
	flash_left = FLASH_S
	flash.visible = true
	flash.rotation.z = randf() * TAU
	flash.scale = Vector3.ONE * randf_range(0.8, 1.25)
	light.light_energy = 3.0 if lights else 0.0


func pulse(level: float) -> void:
	stripe.set_shader_parameter("energy", 0.6 + 2.4 * level)


func _process(delta: float) -> void:
	kick *= exp(-SETTLE * delta)
	body.position = GRIP_PIVOT + Vector3(0, 0, KICK_BACK_M * kick)
	body.rotation.x = deg_to_rad(KICK_DEG) * kick
	flash_left -= delta
	flash.visible = flash_left > 0.0
	light.light_energy = light.light_energy * exp(-40.0 * delta) if flash.visible else 0.0
