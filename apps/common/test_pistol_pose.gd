extends Testing

# The handle of the wand (OpenXR grip -Z through the fist, Controls.VIVE_GRIP) is the pistol's grip.
func handle() -> Vector3:
	return Controls.VIVE_GRIP.basis * Vector3.FORWARD


func test_barrel_stands_at_the_grip_angle_to_the_handle() -> void:
	for deg in [95.0, PistolPose.DEFAULT_DEG, 120.0]:
		var f := PistolPose.frame(deg)
		var barrel := -f.basis.z
		# A pistol's grip angle is between the bore and the handle running down from it.
		assert_near(rad_to_deg(barrel.angle_to(-handle())), deg, 1e-3, "grip angle %s" % deg)
		assert_near(f.basis.determinant(), 1.0, 1e-5, "%s: right-handed and unscaled" % deg)
		assert_near(f.basis.x.dot(Vector3.RIGHT), 1.0, 1e-5, "%s: the gun's right is the wand's" % deg)


# The barrel points the way the trigger finger does (the trigger is on the wand's -Y side), and the bore rides
# above the fist like a pistol's, not out of the top of the handle like a rifle's.
func test_barrel_points_past_the_trigger_from_above_the_fist() -> void:
	var f := PistolPose.frame(PistolPose.DEFAULT_DEG)
	assert_true((-f.basis.z).dot(Vector3.DOWN) > 0.9, "barrel %s along the trigger side" % (-f.basis.z))
	var fist := f.affine_inverse() * Controls.VIVE_GRIP.origin
	assert_true(fist.y < -0.05 and absf(fist.z) < 0.04, "fist %s sits under the bore" % fist)
