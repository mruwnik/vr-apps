class_name SwimLesson
extends RefCounted

# The guided start, in the pool: one thing at a time, moving on only when it's done. The stroke steps show the
# stroke on ghost arms at the swimmer's own shoulders and count clean strokes (no tip) of that kind; the live line is
# the last stroke's verdict. Done once -> SAVE; again from the swim actions.

const SAVE := "user://swim_lesson.json"
const INTRO_S := 8.0
const DIVE_M := 1.2
const DONE_SHOW_S := 8.0
const STEPS := [
	{"id": "water", "text": "THE WATER\nThe surface is at your shoulders. Hands under it\npush on the water; above it they are in the air.\nYour palms are the paddles. (trigger: go on)"},
	{"id": "crawl", "ghost": "crawl", "clean": 6, "text": "FRONT CRAWL: follow the ghost arms.\nOne arm at a time: reach forward, pull down and\nback to your hip, then over the top through the air."},
	{"id": "breast", "ghost": "breast", "clean": 4, "text": "BREASTSTROKE: both hands under the water.\nSweep out and back, bring them in under your chest,\nthen slide them forward, palms together, and glide."},
	{"id": "fly", "ghost": "fly", "clean": 4, "text": "BUTTERFLY: both arms together, like the crawl.\nPull down and back to your hips,\nthen swing both over the top through the air."},
	{"id": "dive", "text": "DIVE: hold a grip to sink, and keep stroking\nlooking where you want to go. Get 1.2 m deep.\nWatch your breath bar."},
	{"id": "surface", "text": "Let go of the grip and float up.\nBreathe at the surface until your breath is full."},
]

var step := -1
var since := 0.0
var clock := 0.0
var done_s := 0.0
var feedback := ""


static func finished_before() -> bool:
	return FileAccess.file_exists(SAVE)


func running() -> bool:
	return step >= 0 and step < STEPS.size()


func current() -> Dictionary:
	return STEPS[step] if running() else {}


func begin(sim: SwimSim) -> void:
	step = 0
	clock = 0.0
	since = sim.time


func end() -> void:
	step = -1


func advance(sim: SwimSim) -> void:
	step += 1
	clock = 0.0
	since = sim.time
	feedback = ""
	if running():
		return
	done_s = DONE_SHOW_S
	step = -1
	var f := FileAccess.open(SAVE, FileAccess.WRITE)
	f.store_string(JSON.stringify({"done": Time.get_datetime_string_from_system()}))


func ghost() -> String:
	return current().get("ghost", "")


func clean_strokes(sim: SwimSim, kind: String) -> int:
	return sim.strokes.strokes.filter(func(s: Dictionary) -> bool: return s.t > since and s.kind == kind and s.tip == "").size()


func update(sim: SwimSim, dt: float, trigger: bool, dive: bool) -> void:
	done_s -= dt
	if not running():
		return
	clock += dt
	var c := current()
	var last := sim.strokes.last()
	if c.has("clean"):
		var n := clean_strokes(sim, c.ghost)
		feedback = "%d / %d clean strokes" % [n, c.clean]
		if last.get("t", -INF) > maxf(sim.time - 3.0, since):
			var name: String = SwimStrokes.NAMES[last.kind]
			feedback += "\n%s: %s" % [name, last.tip if last.tip != "" else "good!"]
		if n >= c.clean:
			advance(sim)
		return
	match c.id:
		"water":
			if trigger or clock > INTRO_S:
				advance(sim)
		"dive":
			feedback = "depth %.1f m  %s" % [sim.depth(), "(grip held)" if dive else "(hold a grip)"]
			if sim.depth() >= DIVE_M:
				advance(sim)
		"surface":
			feedback = "breath %d%%" % roundi(sim.body.breath * 100.0)
			if sim.eye.y > 0.0 and sim.body.breath > 0.95:
				advance(sim)


func text() -> String:
	if running():
		return "%s\n\n%s" % [current().text, feedback]
	return "LESSON DONE\nSwim lengths, or try the reef (menu: place)." if done_s > 0.0 else ""
