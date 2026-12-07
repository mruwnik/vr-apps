class_name WeaveGun
extends Node3D
# A pistol in a hand: this node sits at PistolPose.frame under the hand node (the wand's handle is the grip, the
# barrel at the grip angle to it) and its -Z is the bore and the firing ray. The trigger fires through `fired`; the
# drawn bore lies on the ray (test_look). A kick about the fist and a muzzle flash in the hand's colour show it.

signal fired(hand: XRController3D, origin: Vector3, dir: Vector3)

const MUZZLE_M := 0.19
const FIST := Vector3(0, -PistolPose.BORE_ABOVE_M, -PistolPose.BORE_BACK_M)
const KICK_DEG := 12.0
const KICK_BACK_M := 0.03
const SETTLE := 22.0
const FLASH_S := 0.05
const BUZZ_S := 0.035

var accent: Color
var body := Node3D.new()
var grip := Node3D.new()
var flash := Node3D.new()
var glow: ShaderMaterial
var kick := 0.0
var flash_left := 0.0
var was_pressed := false


func _init(p_accent: Color) -> void:
	accent = p_accent
	glow = WeaveLook.live(accent, accent, 0.8)
	body.position = FIST
	add_child(body)
	build()
	flash.position = Vector3(0, 0, -MUZZLE_M)
	flash.visible = false
	add_child(flash)
	flash.add_child(WeaveLook.part(WeaveLook.prism(4, 0.0, 0.045, 0.14), WeaveLook.unshaded(Color(accent, 0.7), true, 1.0), Vector3(0, 0, -0.07), Basis(Vector3.RIGHT, -PI / 2.0)))
	flash.add_child(WeaveLook.part(WeaveLook.gem(0.02, 4, 2), WeaveLook.unshaded(WeaveLook.CREAM, true, 1.2)))


func add(n: Node3D, parent: Node3D = body) -> void:
	if parent == body:
		n.position -= FIST
	parent.add_child(n)


func build() -> void:
	var dark := WeaveLook.mat(WeaveLook.OBSIDIAN.lightened(0.15), Color.BLACK, 0.0, 0.6)
	var light := WeaveLook.mat(WeaveLook.SLATE.lightened(0.2), Color.BLACK, 0.0, 0.4)
	var along := Basis(Vector3.RIGHT, PI / 2.0)
	add(WeaveLook.box(Vector3(0.044, 0.046, 0.19), light, Vector3(0, 0.01, -0.05)))
	add(WeaveLook.part(WeaveLook.prism(6, 0.016, 0.016, 0.05), dark, Vector3(0, 0, -MUZZLE_M + 0.025), along))
	add(WeaveLook.part(WeaveLook.prism(6, 0.009, 0.009, 0.004), WeaveLook.unshaded(accent, false, 2.0), Vector3(0, 0, -MUZZLE_M - 0.001), along))
	for side in [-1, 1]:
		add(WeaveLook.box(Vector3(0.004, 0.01, 0.15), glow, Vector3(side * 0.0225, 0.018, -0.05)))
	add(WeaveLook.box(Vector3(0.008, 0.01, 0.01), glow, Vector3(0, 0.038, -0.13)))
	add(WeaveLook.box(Vector3(0.04, 0.026, 0.14), dark, Vector3(0, -0.026, -0.02)))
	add(WeaveLook.box(Vector3(0.012, 0.034, 0.008), dark, Vector3(0, -0.052, -0.1)))
	add(grip)
	grip.position = Vector3.ZERO
	grip.add_child(WeaveLook.box(Vector3(0.04, 0.12, 0.048), dark, Vector3(0, -0.01, 0)))
	grip.add_child(WeaveLook.box(Vector3(0.044, 0.02, 0.054), glow, Vector3(0, -0.07, 0)))


func hand() -> XRController3D:
	return get_parent() as XRController3D


# Hand -> XROrigin3D -> Rig: input goes through the rig so the puppet and any controller can stand in.
func rig() -> Node3D:
	return hand().get_parent().get_parent()


static func ray(xf: Transform3D) -> Array:
	return [xf.origin, -xf.basis.z.normalized()]


func _process(delta: float) -> void:
	kick *= exp(-SETTLE * delta)
	body.position = FIST + Vector3(0, 0, KICK_BACK_M * kick)
	body.rotation.x = deg_to_rad(KICK_DEG) * kick
	flash_left -= delta
	flash.visible = flash_left > 0.0
	if hand() == null:
		return
	var app: Node = rig().get_parent()
	var deg: float = app.settings.values.get("pistol_grip_deg", PistolPose.DEFAULT_DEG) if app.settings else PistolPose.DEFAULT_DEG
	transform = PistolPose.frame(deg)
	grip.basis = Basis(Vector3.RIGHT, deg_to_rad(90.0 - deg))
	var pressed: bool = rig().pressed(hand(), "trigger_click")
	var hud := get_tree().get_first_node_in_group("hud")
	if pressed and not was_pressed and not (hud and hud.captures(rig().side(hand()))):
		var r := ray(global_transform)
		fire()
		rig().pulse(hand(), 0.6, BUZZ_S)
		fired.emit(hand(), r[0], r[1])
	was_pressed = pressed


func fire() -> void:
	kick = 1.0
	flash_left = FLASH_S
	flash.visible = true
	flash.rotation.z = randf() * TAU


func pulse(level: float) -> void:
	glow.set_shader_parameter("energy", 0.8 + 2.0 * level)
