class_name Controls
extends RefCounted

# Controller-neutral input, one instance per hand (the rig owns them). Apps see the action map's semantic actions
# (trigger, trigger_click, grab, grab_click, menu) through the rig, a 4-way `step` and a `move` vector; the
# trackpad (click) and the thumbstick (flick out and back) both make them.

const DEADZONE := 0.2
# Every app's "controls" tab; shared, so a wearer's tuning follows them between apps.
const SCHEMA := [
	{"key": "stick_flick", "type": "float", "default": 0.8, "min": 0.3, "max": 1.0, "step": 0.05,
			"label": "stick step: push past", "group": "thumbstick", "tab": "controls", "shared": true},
	{"key": "stick_return", "type": "float", "default": 0.3, "min": 0.05, "max": 0.7, "step": 0.05,
			"label": "stick step: back under", "group": "thumbstick", "tab": "controls", "shared": true},
	PistolPose.SETTING,
]

# Every app models what it holds in a Vive wand's raw tracking frame, which Monado reports unchanged as the wand's aim
# pose (and gives wands no grip pose). Other controllers hold a virtual wand in their fist: their grip pose put where
# a wand's grip is, SteamVR's vr_controller_vive_1_5 "grip" component (5.037 deg about X).
const VIVE := "/interaction_profiles/htc/vive_controller"
const VIVE_GRIP := Transform3D(Basis(Vector3(1, 0, 0), 0.0879122), Vector3(0, -0.015, 0.097))

var flick := 0.8
var back := 0.3
var armed := true
var was_clicked := false


# One frame of input: the step it makes (a unit vector along the dominant axis, pad up = +y) or zero.
func step(pad: Vector2, pad_click: bool, stick: Vector2) -> Vector2:
	var clicked := pad_click and not was_clicked
	was_clicked = pad_click
	if clicked:
		return cardinal(pad)
	var reach := stick.length()
	if armed and reach >= flick:
		armed = false
		return cardinal(stick)
	if reach <= back:
		armed = true
	return Vector2.ZERO


static func cardinal(v: Vector2) -> Vector2:
	return Vector2(0, signf(v.y)) if absf(v.y) >= absf(v.x) else Vector2(signf(v.x), 0)


# Continuous movement: the pad while it is clicked, the stick once past its deadzone.
static func move(pad: Vector2, pad_click: bool, stick: Vector2) -> Vector2:
	if pad_click:
		return pad
	return stick if stick.length() > DEADZONE else Vector2.ZERO


static func hand_frame(profile: String, aim: Transform3D, grip: Transform3D, grip_tracked: bool) -> Transform3D:
	if profile == VIVE or not grip_tracked:
		return aim
	return grip * VIVE_GRIP.affine_inverse()
