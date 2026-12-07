extends Node3D

# Child of a wand, held as a pistol: this node sits at PistolPose.frame (the wand's handle is the grip, the barrel
# stands at the grip angle to it), and its -Z is the barrel and the firing ray.
signal fired(hand: XRController3D, origin: Vector3, dir: Vector3)

const BUZZ_S := 0.04
const LASER_M := 30.0

var was_pressed := false
var gun: BeatshotGun


func _ready() -> void:
	# The guns are the hands: no common Hands get drawn.
	add_to_group("hands")
	gun = BeatshotGun.new(BeatshotLook.TEAL if hand().tracker == &"left_hand" else BeatshotLook.GOLD)
	add_child(gun)
	var laser := BeatshotLook.unshaded(Color(gun.accent, 0.12), true)
	add_child(BeatshotLook.box(Vector3(0.003, 0.003, LASER_M), laser, Vector3(0, 0, -LASER_M / 2.0 - BeatshotGun.MUZZLE_M)))


# The gameplay ray of a pistol at `xf`: the drawn bore lies on it (test_look).
static func ray(xf: Transform3D) -> Array:
	return [xf.origin, -xf.basis.z.normalized()]


func hand() -> XRController3D:
	return get_parent() as XRController3D


# Hand -> XROrigin3D -> Rig: input goes through the rig so the puppet and any controller can stand in.
func rig() -> Node3D:
	return hand().get_parent().get_parent()


func _process(_delta: float) -> void:
	var app: Node = rig().get_parent()
	var deg: float = app.settings.values.pistol_grip_deg if app.settings else PistolPose.DEFAULT_DEG
	transform = PistolPose.frame(deg)
	gun.set_grip(deg)
	var pressed: bool = rig().pressed(hand(), "trigger_click")
	var hud := get_tree().get_first_node_in_group("hud")
	if pressed and not was_pressed and not (hud and hud.captures(rig().side(hand()))):
		var r := ray(global_transform)
		gun.fire()
		fired.emit(hand(), r[0], r[1])
	was_pressed = pressed


func pulse(level: float) -> void:
	gun.pulse(level)


func buzz() -> void:
	rig().pulse(hand(), 1.0, BUZZ_S)
