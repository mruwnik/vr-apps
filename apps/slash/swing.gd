class_name Swing
extends RefCounted

# One blade's recent motion: the swept segment of the last frame, tip velocity and the angle swept in
# the last SWING_WINDOW_S.
var tips: Array[Vector3] = []
var dirs: Array[Vector3] = []
var ring0 := Vector3.ZERO
var tip0 := Vector3.ZERO
var ring1 := Vector3.ZERO
var tip1 := Vector3.ZERO
var vel := Vector3.ZERO
var swing := 0.0


func clear() -> void:
	tips.clear()
	dirs.clear()


func live() -> bool:
	return not tips.is_empty()


func push(ring: Vector3, tip: Vector3, dt: float) -> void:
	ring0 = ring1 if live() else ring
	tip0 = tip1 if live() else tip
	ring1 = ring
	tip1 = tip
	tips.push_back(tip)
	dirs.push_back((tip - ring).normalized())
	if tips.size() > SlashSim.FIT_FRAMES:
		tips.pop_front()
	while dirs.size() > int(SlashSim.SWING_WINDOW_S / dt) + 1:
		dirs.pop_front()
	vel = SlashSim.fit_velocity(tips, dt)
	swing = SlashSim.swing_angle(dirs)


func motion() -> Dictionary:
	return {"ring0": ring0, "tip0": tip0, "ring1": ring1, "tip1": tip1, "vel": vel, "swing": swing}
