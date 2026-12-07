class_name RifleFrame
# The rifle's own frame and where its parts are in it. Origin: the rear fist on the pistol grip; -Z down the barrel,
# +Y up. The rear wand's handle is the pistol grip, held at the shared grip angle like every gun (PistolPose). Sights look straight down -Z from SIGHT_Y; the bore lies BORE_Y up and is tilted up by the zero angle, so
# drawn barrel and bullet both leave the muzzle along RifleFrame.bore().

# The front palm in a Vive wand's raw frame (common hands.gd's PALM_OFFSET).
const PALM := Vector3(0, -0.03, 0.12)
# The fist in PistolPose's frame.
const FIST := Vector3(0, -PistolPose.BORE_ABOVE_M, -PistolPose.BORE_BACK_M)
const BORE_Y := 0.075
const MUZZLE_Z := -0.78
const BREECH_Z := -0.12
const BORE_R := 0.011
# Sight line height above the bore: fibre-optic irons, or the scope's axis.
const IRON_H := 0.032
const SCOPE_H := 0.055
const REAR_SIGHT_Z := -0.16
const FRONT_SIGHT_Z := -0.74
# The front palm counts as on the fore-end within SUPPORT_R of this segment (and lets go past RELEASE_R).
const FORE_END := [Vector3(0, 0, -0.22), Vector3(0, 0, -0.55)]
const SUPPORT_R := 0.09
const RELEASE_R := 0.2
const FORE_END_SLACK := 0.0
# Bolt knob on the trigger hand's side (x mirrored for the left), pulled back BOLT_TRAVEL along +Z.
const BOLT := Vector3(0.05, BORE_Y, -0.02)
const BOLT_TRAVEL := 0.1
const BOLT_REACH := 0.09
const MAG := Vector3(0, 0.01, -0.09)
const MAG_REACH := 0.06
const BUTT := Vector3(0, 0.03, 0.34)


static func two_hand(rear: Transform3D, front: Transform3D, grip_deg: float) -> Transform3D:
	var grip := rear * default_offset(grip_deg)
	var back := (grip.origin - front * PALM).normalized()
	var up := (grip.basis.y - back * back.dot(grip.basis.y)).normalized()
	return Transform3D(Basis(up.cross(back), up, back), grip.origin)


# The rifle in the rear wand's frame, held alone.
static func default_offset(grip_deg: float) -> Transform3D:
	return PistolPose.frame(grip_deg).translated_local(FIST)


# The rifle's pose relative to the rear wand, to keep when the front hand lets go.
static func offset_from(rear: Transform3D, frame: Transform3D) -> Transform3D:
	return rear.affine_inverse() * frame


static func one_hand(rear: Transform3D, offset: Transform3D) -> Transform3D:
	return rear * offset


# Tremor turns the rifle about the grip: yaw about its up, then pitch.
static func swayed(frame: Transform3D, yaw_pitch: Vector2) -> Transform3D:
	return Transform3D(frame.basis * Basis.from_euler(Vector3(yaw_pitch.y, yaw_pitch.x, 0)), frame.origin)


static func sight_y(scope: bool) -> float:
	return BORE_Y + (SCOPE_H if scope else IRON_H)


static func muzzle() -> Vector3:
	return Vector3(0, BORE_Y, MUZZLE_Z)


# The bore's direction in the rifle frame, elevated `theta` over the sight line.
static func bore(theta: float) -> Vector3:
	return Vector3(0, sin(theta), -cos(theta))


# The firing ray in world space: [muzzle, direction].
static func ray(frame: Transform3D, theta: float) -> Array:
	return [frame * muzzle(), (frame.basis * bore(theta)).normalized()]


static func bolt_knob(trigger_left: bool) -> Vector3:
	return Vector3(-BOLT.x if trigger_left else BOLT.x, BOLT.y, BOLT.z)


static func fore_end_distance(local: Vector3) -> float:
	return local.distance_to(Geometry3D.get_closest_point_to_segment(local, FORE_END[0], FORE_END[1]))


# A front palm within `reach` of the fore-end, and not back past its rear end: a supporting hand that slides back
# towards the receiver lets go before the barrel (which follows it) swings round to it.
static func on_fore_end(local: Vector3, reach: float) -> bool:
	return local.z <= FORE_END[0].z + FORE_END_SLACK and fore_end_distance(local) < reach
