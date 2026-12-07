extends Testing

const SURFACES := ["carcass", "fronts", "worktop", "wall", "ceiling", "blanket", "pillow", "hardware"]


func test_every_theme_and_override_resolves_every_surface() -> void:
	var choices: Array = Themes.THEMES.keys().map(func(t: String) -> Dictionary: return {"theme": t})
	for key in Themes.OVERRIDES:
		choices += Themes.OVERRIDES[key].options.keys().map(func(o: String) -> Dictionary: return {key: o})
	for v: Dictionary in choices:
		var r := Themes.resolve(v)
		assert_true(SURFACES.all(func(s: String) -> bool: return r.has(s)), "%s resolves all surfaces" % v)


func test_override_beats_theme() -> void:
	var r := Themes.resolve({"theme": "góral pine", "fronts_finish": "white laminate", "lining": "white boards"})
	assert_true(r.fronts == Themes.WOODS["white laminate"] and r.carcass == Themes.WOODS["knotty pine"], "fronts overridden, carcass from theme")
	assert_true(r.wall == Themes.LININGS["white boards"].wall, "lining overridden")


# Every texture a finish names is procedural (in the repo) or a scan in the manifest with its three maps fetched.
func test_every_texture_exists() -> void:
	var finishes: Array = Themes.WOODS.values()
	for l in Themes.LININGS.values():
		finishes += [l.wall, l.ceiling]
	for t in Themes.TEXTILES.values():
		finishes += [t.blanket, t.pillow]
	var ids := {}
	for f in finishes:
		ids[f.tex] = true
	ids.erase("")
	var scans := {}
	for e in Materials.scans():
		scans[e.id] = e
	for id in ids:
		if Themes.PROCEDURAL.has(id):
			assert_true(FileAccess.file_exists(Materials.TEXTURES + id + ".png"), "%s generated (tools/van_textures.py)" % id)
			continue
		assert_true(scans.has(id), "%s in textures.json" % id)
		for kind in ["albedo", "normal", "rough"]:
			assert_true(scans.has(id) and FileAccess.file_exists(Materials.scan_path(scans[id], kind)), "%s %s fetched (tools/fetch_textures.py)" % [id, kind])


func test_settings_are_look_choices_with_valid_defaults() -> void:
	for e in Themes.schema():
		assert_true(e.group == "look" and e.type == "choice" and e.default in e.options, "%s" % e.key)
