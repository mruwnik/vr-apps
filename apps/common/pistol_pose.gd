class_name PistolPose
extends RefCounted
# Where a pistol sits in a hand node's frame (a Vive wand's raw frame, Controls). The wand's handle is the pistol's
# grip: its axis is the grip pose's -Z through the fist (Controls.VIVE_GRIP), and the barrel stands at the grip angle
# to it, pointing the way the trigger finger does (the trigger is on the wand's -Y side). The bore rides BORE_ABOVE_M
# above the fist. frame()'s -Z is the barrel and the firing ray, +Y the top of the gun, origin the rear of the bore.
# Pointing the wand's own -Z (its aim pose) at things is how you hold a rifle or a torch, not a pistol.

const DEFAULT_DEG := 108.0
const BORE_ABOVE_M := 0.08
const BORE_BACK_M := 0.02
# In every app's "controls" tab (Controls.SCHEMA), shared so the wearer's hold follows them between apps; apps pass
# settings.values.pistol_grip_deg to frame().
const SETTING := {"key": "pistol_grip_deg", "type": "float", "default": DEFAULT_DEG, "min": 80.0, "max": 135.0, "step": 1.0,
		"label": "pistol: barrel to handle", "unit": "°", "group": "pistol", "tab": "controls", "shared": true}


static func frame(grip_deg := DEFAULT_DEG) -> Transform3D:
	var grip := Controls.VIVE_GRIP
	var up_handle := grip.basis * Vector3.FORWARD
	var trigger_side := grip.basis * Vector3.DOWN
	# Turn from straight up the handle toward the trigger side until the barrel makes grip_deg with the handle below it.
	var a := deg_to_rad(180.0 - grip_deg)
	var barrel := up_handle * cos(a) + trigger_side * sin(a)
	var top := up_handle * sin(a) - trigger_side * cos(a)
	var right := grip.basis * Vector3.RIGHT
	return Transform3D(Basis(right, top, -barrel), grip.origin + top * BORE_ABOVE_M - barrel * BORE_BACK_M)
