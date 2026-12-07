class_name Settings
extends RefCounted

# An app's settings, declared as a schema and kept in a JSON file. Entries:
#   {"key", "type": "float"|"int"|"bool"|"choice"|"action", "default", "min", "max", "step", "options", "label", "group", "tab"}
# Actions have options but no value: the page renders them as buttons and the app answers them in App.act.
# Optional: "names" {option: shown text} for a choice, "note" (a line under the control), "hud": false (page only),
# "hidden": true (kept and saved, shown nowhere: a setting that doesn't apply here), "unit" (shown after a number),
# "default": "dominant" | "off-hand" for a right/left choice that follows the shared dominant hand until set in the app.
signal changed

# A tab lists its groups first when it has more than PICKER_GROUPS groups and more entries than fit a PAGE.
const PICKER_GROUPS := 2
const PAGE := 8

var schema: Array
var path: String
# Entries with "shared": true live here instead, for every app.
var shared_path: String
var values := {}


func _init(p_schema: Array, p_path: String, p_shared_path := "user://shared.json") -> void:
	schema = p_schema
	path = p_path
	shared_path = p_shared_path
	for e in schema:
		if e.type != "action":
			values[e.key] = e.default
	var own := {}
	for file in [path, shared_path]:
		if FileAccess.file_exists(file):
			var saved: Variant = JSON.parse_string(FileAccess.get_file_as_string(file))
			if saved is Dictionary:
				take(saved)
				own = saved if file == path else own
	for e in handed():
		if not own.has(e.key):
			values[e.key] = hand_default(e)


# Entries whose default is "dominant" or "off-hand": the shared dominant hand's side, or the other.
func handed() -> Array:
	return schema.filter(func(e: Dictionary) -> bool: return str(e.get("default")) in ["dominant", "off-hand"])


func hand_default(e: Dictionary) -> String:
	var dominant: String = values.get("dominant_hand", "right")
	return dominant if e.default == "dominant" else ("left" if dominant == "right" else "right")


func entry(key: String) -> Dictionary:
	for e in schema:
		if e.key == key:
			return e
	return {}


# The value `raw` stands for under entry `e`, or null if it doesn't fit.
static func coerce(e: Dictionary, raw: Variant) -> Variant:
	var s := str(raw)
	match e.get("type"):
		"float":
			return clampf(float(s), e.min, e.max) if s.is_valid_float() else null
		"int":
			return clampi(roundi(float(s)), e.min, e.max) if s.is_valid_float() else null
		"bool":
			return s in ["1", "true", "on"] if s in ["0", "1", "true", "false", "on", "off"] else null
		"choice":
			return s if s in e.options else null
	return null


# Takes the values that fit and ignores the rest.
func take(raw: Dictionary) -> void:
	for key in raw:
		var v: Variant = coerce(entry(key), raw[key])
		if v != null:
			values[key] = v


func change(raw: Dictionary) -> void:
	var following := handed().filter(func(e: Dictionary) -> bool: return not raw.has(e.key) and values[e.key] == hand_default(e))
	take(raw)
	for e in following:
		values[e.key] = hand_default(e)
	var shared := {}
	if FileAccess.file_exists(shared_path):
		var saved: Variant = JSON.parse_string(FileAccess.get_file_as_string(shared_path))
		shared = saved if saved is Dictionary else {}
	var own := values.duplicate()
	for e in handed():
		if own[e.key] == hand_default(e):
			own.erase(e.key)
	for e in schema:
		if e.get("shared", false) and own.has(e.key):
			shared[e.key] = own[e.key]
			own.erase(e.key)
	FileAccess.open(path, FileAccess.WRITE).store_string(JSON.stringify(own))
	if not shared.is_empty():
		FileAccess.open(shared_path, FileAccess.WRITE).store_string(JSON.stringify(shared))
	changed.emit()


# A number as the page and the HUD show it: as many decimals as its step has (control.html's fmt is the same).
static func fmt(v: float, step: float, unit := "") -> String:
	var decimals := 0
	while decimals < 4 and absf(step * pow(10, decimals) - roundf(step * pow(10, decimals))) > 1e-6:
		decimals += 1
	return ("%." + str(decimals) + "f") % v + (" " + unit if unit != "" else "")


# The structure both the page and the HUD show: [{"name", "picker", "groups": [{"name", "entries"}]}], tabs and groups
# in order of first appearance; `tab` defaults to "settings", entries without a group form group "".
static func layout(p_schema: Array) -> Array:
	var tabs: Array = []
	for e in p_schema.filter(func(e: Dictionary) -> bool: return not e.get("hidden", false)):
		var t := named(tabs, e.get("tab", "settings"), {"groups": []})
		named(t.groups, e.get("group", ""), {"entries": []}).entries.append(e)
	for t in tabs:
		var entries: int = t.groups.reduce(func(n: int, g: Dictionary) -> int: return n + g.entries.size(), 0)
		t.picker = t.groups.size() > PICKER_GROUPS and entries > PAGE
	return tabs


static func named(list: Array, name: String, fresh: Dictionary) -> Dictionary:
	for d in list:
		if d.name == name:
			return d
	list.append(fresh.merged({"name": name}))
	return list[-1]


func describe() -> Dictionary:
	return {"tabs": layout(schema), "values": values}
