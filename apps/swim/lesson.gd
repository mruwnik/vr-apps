class_name SwimLesson
extends RefCounted

# The guided start, in the pool: one thing at a time, moving on only when it's done. The stroke steps show the
# stroke on ghost arms at the swimmer's own shoulders and count clean strokes (no tip) of that kind; the live line is
# the last stroke's verdict. Done once -> SAVE; again from the swim actions.

const SAVE := "user://swim_lesson.json"
const DIVE_M := 1.2
const STEPS := [
	{"id": "water", "text": "THE WATER\nThe surface is at your shoulders. Hands under it push\non the water; above it they are in the air. Your palms\nare the paddles, and you swim the way you face.\nPull a trigger when you're ready."},
	{"id": "crawl", "ghost": "crawl", "clean": 6, "text": "FRONT CRAWL: follow the ghost arms.\nOne arm at a time: reach forward, pull down and\nback to your hip, then over the top through the air."},
	{"id": "wall", "ghost": "crawl", "text": "WALL TURNS: swim on to the end of the pool.\nTouching the wall turns you round,\nand you push off by yourself."},
	{"id": "breast", "ghost": "breast", "clean": 4, "text": "BREASTSTROKE: both hands under the water.\nSweep out and back, bring them in under your chest,\nthen slide them forward, palms together, and glide."},
	{"id": "fly", "ghost": "fly", "clean": 4, "text": "BUTTERFLY: both arms together, like the crawl.\nPull down and back to your hips,\nthen swing both over the top through the air."},
	{"id": "dive", "text": "DIVE: hold a grip to sink. Under water you go\nwhere you look: look down and keep stroking.\nGet 1.2 m deep, and watch your breath bar."},
	{"id": "surface", "text": "Let go of the grip and float up.\nTo rest, just stop stroking: you float,\nand your breath refills at the surface."},
]
const DONE_TEXT := "LESSON DONE\nScore: +1 for each clean stroke, +100 for each find\non the reef, and it drains while you're out of breath."

var step := -1
var since := 0.0
var lengths_at := 0
var clock := 0.0
# Set when the last step is done, for the app to take (and clear).
var finished := false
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
	feedback = ""


func end() -> void:
	step = -1


func advance(sim: SwimSim) -> void:
	step += 1
	clock = 0.0
	since = sim.time
	feedback = ""
	if running():
		return
	finished = true
	step = -1
	var f := FileAccess.open(SAVE, FileAccess.WRITE)
	f.store_string(JSON.stringify({"done": Time.get_datetime_string_from_system()}))


func ghost() -> String:
	return current().get("ghost", "")


func clean_strokes(sim: SwimSim, kind: String) -> int:
	return sim.strokes.strokes.filter(func(s: Dictionary) -> bool: return s.t > since and s.kind == kind and s.tip == "").size()


# lengths: the pool's count of lengths swum.
func update(sim: SwimSim, dt: float, trigger: bool, dive: bool, lengths: int) -> void:
	if not running():
		return
	clock += dt
	var c := current()
	if c.id != "wall":
		lengths_at = lengths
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
			if trigger:
				advance(sim)
		"wall":
			feedback = "keep going to the wall"
			if lengths > lengths_at:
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
	return ""
