class_name IcefallCoach
extends Node3D

# The how-to, on the ice in front of your eyes: one step at a time on a first climb (each step goes when you've done
# it), then only what matters now (pump, brittle ice, the rope, a ledge, the crampons). The start and the top are
# GameFlow's prompt.

const STEPS := [
	{"id": "swing", "text": "Hold the grip (or trigger) and swing\nan axe into the ice: pick first, and hard"},
	{"id": "hold", "text": "Keep holding to hang on it, let go to pull it out.\nPut the other axe in too"},
	{"id": "pull", "text": "Pull both fists down to climb"},
	{"id": "kick", "text": "Kick your crampons in:\nlunge your head at the ice, or push the pad forward"},
	{"id": "squat", "text": "Squat with straight arms: that lifts you,\nthen stand up tall on your crampons"},
	{"id": "repeat", "text": "Again: axes in higher, pull, kick, squat, stand.\nPale ice is brittle. Rest when your arms pump"},
]
const PULL_M := 0.3
const SQUAT_M := 0.25
const REPEAT_M := 1.5
const FEET_NAG_S := 8.0
const WARN := Color(1.0, 0.8, 0.3)
const INFO := Color(1, 1, 1)
const AT := Vector3(0, 1.72, IcefallSim.WALL_Z + 0.06)

var label := Label3D.new()
var panel := HowToCard.plate()
var memo := {"step": 0, "since": 0.0, "feet_off_s": 0.0}


# The shared how-to plate, drawn over the ice the axes go into.
func _init() -> void:
	top_level = true
	var mat := panel.material_override as StandardMaterial3D
	mat.no_depth_test = true
	mat.render_priority = 10
	add_child(panel)
	label.font_size = 40
	label.pixel_size = HowToCard.PIXEL
	label.outline_size = 12
	label.no_depth_test = true
	label.render_priority = 11
	label.position.z = 0.005
	add_child(label)


func restart() -> void:
	memo = {"step": 0, "since": 0.0, "feet_off_s": 0.0}


static func clock(s: float) -> String:
	return "%d:%02d" % [int(s) / 60, int(s) % 60]


# What to say now: {"text", "warn"}; `lessons` is whether the first-climb steps are on. Advances memo.step.
static func advice(sim: IcefallSim, memo: Dictionary, lessons: bool, dt: float) -> Dictionary:
	memo.feet_off_s = memo.feet_off_s + dt if not sim.feet and not sim.anchored().is_empty() and not sim.on_floor() else 0.0
	if sim.pumped:
		return {"text": "PUMPED: your grip gave out.\nRest on the rope until your wrist bands turn yellow", "warn": true}
	if sim.pump >= 0.7 and sim.on_steep():
		return {"text": "Forearms pumping! No rest on steep ice:\nclimb on out of it", "warn": true}
	if sim.pump >= 0.7:
		return {"text": "Forearms pumping! Rest:\nboth axes in + crampons, or a ledge", "warn": true}
	if sim.state == "rope":
		return {"text": "On the rope. Swing an axe back in", "warn": false}
	if sim.axes.values().any(func(a: Dictionary) -> bool: return a.stuck and a.crack < INF):
		return {"text": "Brittle ice cracks out!\nMove that axe to blue ice", "warn": true}
	if sim.on_steep():
		return {"text": "Steep ice: the crampons don't rest\nyour arms here. Keep moving", "warn": false}
	if sim.on_floor() and sim.lift.y > 0.1 and sim.anchored().is_empty():
		return {"text": "A ledge: rest here and shake out your arms", "warn": false}
	if lessons and memo.step < STEPS.size():
		return lesson(sim, memo)
	if memo.feet_off_s > FEET_NAG_S:
		return {"text": "Kick your crampons in:\nlunge at the ice, or push the pad forward", "warn": false}
	return {"text": "", "warn": false}


static func lesson(sim: IcefallSim, memo: Dictionary) -> Dictionary:
	var climbed: float = sim.climbed_m - memo.since
	var done := {"swing": sim.axes.values().any(func(a: Dictionary) -> bool: return a.stuck),
			"hold": sim.anchored().size() == 2, "pull": climbed >= PULL_M, "kick": sim.feet,
			"squat": climbed >= SQUAT_M, "repeat": climbed >= REPEAT_M}
	if done[STEPS[memo.step].id]:
		memo.step += 1
		memo.since = sim.climbed_m
		if memo.step >= STEPS.size():
			return {"text": "", "warn": false}
	return {"text": "%s\n(%d/%d)" % [STEPS[memo.step].text, memo.step + 1, STEPS.size()], "warn": false}


func show_advice(a: Dictionary, at: Vector3) -> void:
	visible = a.text != ""
	if not visible:
		return
	label.text = a.text
	label.modulate = WARN if a.warn else INFO
	HowToCard.fit(panel, label)
	global_position = at
