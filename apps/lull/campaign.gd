class_name LullCampaign
extends RefCounted

# A run of scenes (campaigns/<name>.json, its levels in campaigns/<name>/): format in README.md. Tracks the run
# (scene, scores, deaths) and saves which scenes are unlocked and each scene's best score.

const DIR := "res://lull/campaigns"
const FORMAT := "lull-campaign/1"
const SAVE := "user://lull_progress.json"

var name: String
var def: Dictionary
var save_path: String
var index := 0
var scores: Array = []
var deaths: Array[int] = []
var unlocked := 1
var best: Array = []


static func names() -> Array:
	return Array(DirAccess.get_files_at(DIR)).filter(func(f: String) -> bool: return f.ends_with(".json")).map(func(f: String) -> String: return f.get_basename())


static func read(n: String) -> Dictionary:
	return LullLevel.read(DIR.path_join(n + ".json"))


static func scene_path(n: String, level: String) -> String:
	return DIR.path_join(n).path_join(level + ".json")


static func validate(c: Dictionary, n: String, cat: Dictionary) -> Array[String]:
	var k := LullCheck.new()
	k.dict(c, "", ["format", "name", "scenes", "outro"])
	if c.get("format") != FORMAT:
		k.fail("format", "must be \"%s\"" % FORMAT)
	if not c.get("name") is String:
		k.fail("name", "must be text")
	if not c.get("outro", "") is String:
		k.fail("outro", "must be text")
	var scenes := k.list(c, "scenes", "")
	if scenes.is_empty():
		k.fail("scenes", "needs at least one scene")
	var seen := {}
	for i in scenes.size():
		var p := LullCheck.at("scenes", i)
		if not k.dict(scenes[i], p, ["level", "line"]):
			continue
		if not scenes[i].get("line") is String:
			k.fail(p + ".line", "must be text")
		var level: Variant = scenes[i].get("level")
		if not level is String or seen.has(level) or not FileAccess.file_exists(scene_path(n, level)):
			k.fail(p + ".level", "must name a file in campaigns/%s/, once" % n)
			continue
		seen[level] = true
		for e in LullLevel.validate(LullLevel.read(scene_path(n, level)), cat):
			k.fail("%s (%s)" % [p, level], e)
	return k.errors


func _init(n: String, path := SAVE) -> void:
	name = n
	def = read(n)
	save_path = path
	var saved: Variant = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	var mine: Dictionary = saved.get(n, {}) if saved is Dictionary else {}
	unlocked = clampi(int(mine.get("unlocked", 1)), 1, size())
	# JSON numbers come back as floats.
	best.assign(mine.get("best", []).map(func(b: Variant) -> Variant: return null if b == null else int(b)))
	best.resize(size())
	start(0)


func size() -> int:
	return def.scenes.size()


func scene() -> Dictionary:
	return def.scenes[mini(index, size() - 1)]


func path() -> String:
	return scene_path(name, scene().level)


func can_start(i: int) -> bool:
	return i >= 0 and i < unlocked


func start(i: int) -> void:
	index = i
	scores.clear()
	scores.resize(size())
	deaths.clear()
	deaths.resize(size())


func died() -> void:
	deaths[index] += 1


func cleared(score: int) -> void:
	scores[index] = score
	if best[index] == null or score > best[index]:
		best[index] = score
	index += 1
	unlocked = maxi(unlocked, mini(index + 1, size()))
	save()


func finished() -> bool:
	return index >= size()


func total() -> int:
	return scores.reduce(func(acc: int, s: Variant) -> int: return acc + (s if s != null else 0), 0)


# One line per scene (score, deaths, best), then the total.
func summary() -> String:
	var lines: Array[String] = []
	for i in size():
		var s: Variant = scores[i]
		lines.append("%d %-16s %6s  %s  best %s" % [i + 1, LullLevel.read(scene_path(name, def.scenes[i].level)).get("name", ""),
				"-" if s == null else str(s), "%d down" % deaths[i] if deaths[i] > 0 else "", "-" if best[i] == null else str(best[i])])
	lines.append("total %d" % total())
	return "\n".join(lines)


func save() -> void:
	var saved: Variant = JSON.parse_string(FileAccess.get_file_as_string(save_path)) if FileAccess.file_exists(save_path) else null
	var all: Dictionary = saved if saved is Dictionary else {}
	all[name] = {"unlocked": unlocked, "best": best}
	var f := FileAccess.open(save_path, FileAccess.WRITE)
	f.store_string(JSON.stringify(all, "\t"))
