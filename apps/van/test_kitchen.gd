extends Testing

# The CAD kitchen at its defaults on a 45 mm floor: cab end at x 0.05, against the -z wall, fronts facing +z.
const BOX := AABB(Vector3(0.05, 0.045, -0.859), Vector3(1.2, 0.918, 0.6315))
const LOCKER := AABB(Vector3(0.05, 1.4, -0.8314), Vector3(1.2, 0.35, 0.307))


func values(changes: Dictionary = {}) -> Dictionary:
	return Settings.new(Kitchen.schema(), "").values.merged(changes, true)


func problems(changes: Dictionary, others: Dictionary = {"kitchen locker": LOCKER}) -> Array:
	return Kitchen.problems(Kitchen.plan(values(changes), BOX), others)


# Standard carcass widths from the cab end, the largest that still fits, and a filler for what is left.
func test_units_fill_standard_widths_then_a_filler() -> void:
	for c in [
		[1.2, [[0.0, 0.8, "unit"], [0.8, 1.2, "unit"]]],
		[0.716, [[0.0, 0.6, "unit"], [0.6, 0.716, "filler"]]],
		[0.5, [[0.0, 0.4, "unit"], [0.4, 0.5, "filler"]]],
		[0.15, [[0.0, 0.15, "filler"]]],
	]:
		var got := Kitchen.fill(0.0, c[0])
		assert_true(got.size() == c[1].size(), "%s m: %s" % [c[0], got])
		for i in got.size():
			assert_near(got[i][0], c[1][i][0], 1e-6, "%s m unit %d start" % [c[0], i])
			assert_near(got[i][1], c[1][i][1], 1e-6, "%s m unit %d end" % [c[0], i])
			assert_true(got[i][2] == c[1][i][2], "%s m unit %d kind" % [c[0], i])


# Out of the box every layout fits the CAD's 1.2 m counter and the wearer's 1.04 m one: sink over doors, fridge flush with the
# fronts under the counter, nothing clashing.
func test_every_layout_fits_with_the_default_appliances() -> void:
	for c in Kitchen.LAYOUTS.keys().map(func(l: String) -> Array: return [l, 1.2]) + Kitchen.LAYOUTS.keys().map(func(l: String) -> Array: return [l, 1.04]):
		var layout: String = c[0]
		var box := BOX
		box.size.x = c[1]
		var p := Kitchen.plan(values({"kitchen_layout": layout}), box)
		assert_true(Kitchen.problems(p, {"kitchen locker": LOCKER}).is_empty(), "%s: %s" % [c, Kitchen.problems(p, {"kitchen locker": LOCKER})])
		assert_near(p.fridge.end.z, BOX.end.z, 1e-6, "%s: fridge door flush with the fronts" % layout)
		assert_true(p.fridge.end.y < BOX.end.y - Kitchen.WORKTOP, "%s: fridge under the worktop" % layout)
		var under_sink: Array = p.fronts.filter(func(f: Dictionary) -> bool: return f.front.position.x < p.sink.end.x and f.front.end.x > p.sink.position.x)
		assert_true(under_sink.all(func(f: Dictionary) -> bool: return f.kind == "door"), "%s: only doors under the sink" % layout)


# Each clash names both parties; what fits is not reported.
func test_clashes_are_reported() -> void:
	var cases := [
		[{"hob": "induction 2 zones", "hob_x": 0.3}, "sink bowl / hob"],
		[{"hob": "gas 2 burner", "hob_x": 0.3, "sink": false, "kitchen_layout": "3 drawers"}, "hob / unit 1 drawer 1"],
		[{"sink_unit": false, "kitchen_layout": "3 drawers"}, "sink bowl / unit 1 drawer 1"],
		[{"fridge_x": 1.1}, "fridge 0.14 m off the counter"],
		[{"sink_x": 0.1}, "sink 0.10 m off the counter"],
		[{"hob": "gas 2 burner", "hob_x": 0.4, "sink": false, "fridge": false, "kitchen_layout": "door"}, "gas hob 0.43 m under kitchen locker (< 0.45)"],
	]
	for c in cases:
		var got := problems(c[0])
		assert_true(got.any(func(s: String) -> bool: return s.begins_with(c[1])), "%s: want %s in %s" % [c[0], c[1], got])
	assert_true(problems({"hob": "induction 2 zones", "hob_x": 0.8}).is_empty(), "induction over the fridge drawer fits: %s" % [problems({"hob": "induction 2 zones", "hob_x": 0.8})])
	assert_true(problems({"hob": "gas 2 burner", "hob_x": 0.4, "sink": false, "fridge": false, "kitchen_layout": "door"}, {}).is_empty(), "no locker, no clearance clash")


# Opened fully, a drawer runs out along +z by its travel and a door swings its free edge out into the room; both are
# checked against the furniture across the aisle.
func test_open_fronts_move_into_the_room_and_report_what_they_hit() -> void:
	var p := Kitchen.plan(values({"kitchen_layout": "3 drawers", "sink": false}), BOX)
	var drawer: Dictionary = p.fronts.filter(func(f: Dictionary) -> bool: return f.kind == "drawer")[0]
	var out: AABB = Kitchen.opened(drawer, 1.0) * drawer.front
	assert_near(out.position.z - drawer.front.position.z, drawer.travel, 1e-6, "drawer out by its travel")
	assert_true(drawer.travel > 0.4, "full-extension runners: %s" % drawer.travel)
	var door: Dictionary = p.fronts.filter(func(f: Dictionary) -> bool: return f.kind == "door")[0]
	var swung: AABB = Kitchen.opened(door, 1.0) * door.front
	assert_true(swung.end.z > door.front.end.z + door.front.size.x * 0.9, "door free edge out in the room: %s" % swung)
	assert_true(swung.position.x > door.front.end.x - 0.05, "swung about its rear edge: %s" % swung)
	var across := AABB(Vector3(0.1, 0.0, out.end.z - 0.1), Vector3(0.3, 1.0, 0.5))
	var got := Kitchen.problems(p, {"cabinet right": across})
	assert_true(got.any(func(s: String) -> bool: return s.begins_with("unit 1 drawer") and s.contains("open / cabinet right")), str(got))


# The worktop is cut around the sink bowl: the pieces cover the counter minus the hole, and none reach into it.
func test_worktop_is_cut_around_the_hole() -> void:
	var top := Rect2(0, 0, 1.2, 0.6)
	var hole := Rect2(0.3, 0.2, 0.34, 0.28)
	var pieces := Kitchen.cut(top, [hole])
	var area: float = pieces.reduce(func(a: float, r: Rect2) -> float: return a + r.get_area(), 0.0)
	assert_near(area, top.get_area() - hole.get_area(), 1e-6, "area")
	assert_true(pieces.all(func(r: Rect2) -> bool: return not r.intersects(hole) and top.encloses(r)), str(pieces))


# The bowl is the size the sliders say, its centre where sink_x says, its front edge sink_front in from the worktop's.
func test_sink_size_and_position_follow_the_settings() -> void:
	for c in [[0.2, 0.34, 0.28, 0.15, 0.09], [0.35, 0.45, 0.35, 0.2, 0.05], [0.25, 0.25, 0.22, 0.12, 0.15]]:
		var p := Kitchen.plan(values({"sink_x": c[0], "sink_width": c[1], "sink_front_back": c[2], "sink_depth": c[3], "sink_front": c[4]}), BOX)
		var bowl: AABB = p.sink
		assert_near(bowl.get_center().x, BOX.position.x + c[0], 1e-6, "%s centre" % [c])
		assert_near(bowl.size.x, c[1], 1e-6, "%s width" % [c])
		assert_near(bowl.size.z, c[2], 1e-6, "%s front to back" % [c])
		assert_near(bowl.size.y, c[3], 1e-6, "%s bowl depth" % [c])
		assert_near(BOX.end.z - bowl.end.z, c[4], 1e-6, "%s in from the front edge" % [c])
		assert_near(bowl.end.y, BOX.end.y, 1e-6, "%s rim at the worktop top" % [c])
	var over_fridge := func(depth: float) -> Array: return problems({"sink_x": 0.8, "sink_depth": depth}).filter(func(s: String) -> bool: return s.begins_with("sink bowl / fridge drawer"))
	assert_true(over_fridge.call(0.08).is_empty(), "a shallow bowl clears the drawer over the fridge")
	assert_true(not over_fridge.call(0.15).is_empty(), "a deep one hits it")
	assert_true(problems({"sink_front": 0.0}).any(func(s: String) -> bool: return s.begins_with("sink 0.03 m off the counter")), "rim past the front edge: %s" % [problems({"sink_front": 0.0})])


# The swap puts the sink where the hob was and the hob where the sink was; over the fridge the bowl hits its drawer.
func test_swap_trades_sink_and_hob_places() -> void:
	var v := {"hob": "induction 2 zones", "sink_x": 0.2, "hob_x": 0.8}
	var p := Kitchen.plan(values(v), BOX)
	var q := Kitchen.plan(values(v.merged({"sink_hob_swap": true})), BOX)
	assert_near(q.sink.get_center().x, p.hob.plate.get_center().x, 1e-6, "sink at the hob's place")
	assert_near(q.hob.plate.get_center().x, p.sink.get_center().x, 1e-6, "hob at the sink's place")
	assert_true(Kitchen.problems(p, {}).is_empty(), str(Kitchen.problems(p, {})))
	assert_true(Kitchen.problems(q, {}).any(func(s: String) -> bool: return s.begins_with("sink bowl / fridge drawer")), str(Kitchen.problems(q, {})))
	var doors: Array = q.fronts.filter(func(f: Dictionary) -> bool: return f.front.position.x < q.sink.end.x and f.front.end.x > q.sink.position.x)
	assert_true(not doors.is_empty(), "fronts under the swapped sink")


# Each sink kind at its own catalogue size fits a 1.2 m counter (0.8 + 0.4 units) centred over the 0.8 unit: round bowls
# are as deep as they are wide, the lidded ones have glass lids that lift at the front, and the combo brings its own
# burners in place of the hob setting.
func test_sink_kinds_fit_at_their_own_sizes() -> void:
	for kind in Kitchen.SINKS:
		var v := values(Kitchen.kind_values(kind).merged({"sink_kind": kind, "sink_x": 0.4, "fridge": false, "hob": "induction 2 zones", "hob_x": 1.0, "kitchen_layout": "door"}, true))
		var p := Kitchen.plan(v, BOX)
		var spec: Dictionary = Kitchen.SINKS[kind]
		var combo: bool = spec.has("combo")
		var got := Kitchen.problems(p, {"kitchen locker": LOCKER}).filter(func(s: String) -> bool: return not (combo and s.begins_with("gas hob")))
		assert_true(got.is_empty(), "%s: %s" % [kind, got])
		assert_near(p.sink.size.x, spec.width, 1e-6, "%s width" % kind)
		assert_near(p.sink.size.z, spec.width if spec.get("round", false) else spec.front_back, 1e-6, "%s front to back" % kind)
		var lids: Array = p.fronts.filter(func(f: Dictionary) -> bool: return f.kind == "lid")
		assert_true(lids.size() == (2 if combo else 1 if spec.get("lid", false) else 0), "%s lids: %d" % [kind, lids.size()])
		for lid: Dictionary in lids:
			assert_true((Kitchen.opened(lid, 1.0) * lid.front).end.y > BOX.end.y + 0.2, "%s %s lifts" % [kind, lid.name])
		assert_true(p.get("hob", {}).get("kind", "") == ("combo" if combo else "induction 2 zones"), "%s hob: %s" % [kind, p.get("hob", {}).get("kind", "")])
		if combo:
			assert_near(p.hob.plate.size.x, spec.combo.x, 1e-6, "combo plate length")
			assert_true(p.sink.position.x < p.solids.hob.position.x, "bowl at the cab end")
			var q := Kitchen.plan(v.merged({"sink_hob_swap": true}, true), BOX)
			assert_true(q.sink.position.x > q.solids.hob.position.x, "swapped: bowl at the rear end")


# Units wider than 0.6 get a pair of doors hinged at their outer edges.
func test_wide_units_get_a_pair_of_doors() -> void:
	var p := Kitchen.plan(values({"kitchen_layout": "door", "sink": false, "fridge": false}), BOX)
	var doors: Array = p.fronts.filter(func(f: Dictionary) -> bool: return f.name.begins_with("unit 1"))
	assert_true(doors.size() == 2, str(doors.map(func(f: Dictionary) -> String: return f.name)))
	for f: Dictionary in doors:
		var swung: AABB = Kitchen.opened(f, 1.0) * f.front
		assert_true(swung.end.z > f.front.end.z + 0.3, "%s swings out: %s" % [f.name, swung])
		assert_true(swung.position.x > f.front.position.x - 0.1 and swung.end.x < f.front.end.x + 0.1, "%s stays over its own half: %s" % [f.name, swung])


# Let go, a front keeps moving: a flung drawer runs on and stops, a shoved door latches shut, a half-open lid falls shut
# and one pushed past upright stays open.
func test_let_go_fronts_coast() -> void:
	var p := Kitchen.plan(values({"sink_kind": "round, glass lid", "sink_x": 0.4, "fridge": false}), BOX)
	var by_kind := func(k: String) -> Dictionary: return p.fronts.filter(func(f: Dictionary) -> bool: return f.kind == k)[0]
	var run := func(f: Dictionary, amount: float, v: float) -> Dictionary:
		var s := {"amount": amount, "v": v}
		var events := []
		for i in 600:
			if s.has("v"):
				events.append(Kitchen.coast(f, s, 1.0 / 90))
		s.events = events.filter(func(e: String) -> bool: return e != "")
		return s
	var drawer: Dictionary = by_kind.call("drawer")
	var flung: Dictionary = run.call(drawer, 0.1, 0.6)
	assert_true(flung.amount > 0.2 and not flung.has("v"), "a flung drawer runs on and stops: %s" % flung)
	var shut: Dictionary = run.call(by_kind.call("door"), 0.5, -3.0)
	assert_true(shut.amount == 0.0 and shut.events.has("latch"), "a shoved door latches: %s" % shut)
	var lid: Dictionary = by_kind.call("lid")
	assert_near(run.call(lid, 0.5, 0.0).amount, 0.0, 1e-6, "half open, the lid falls shut")
	assert_near(run.call(lid, 0.97, 0.0).amount, 1.0, 1e-6, "past upright, it stays open")
