extends Testing

const MAPS := "res://pads/maps"
const BPM := 120.0
const BEAT_S := 0.5
const DT := 1.0 / 90.0
const STANCE := Vector3(0, 1.6, 0)
const GOOD := 3.0
const GUARD := {"l": Vector3(-0.1, -0.12, -0.18), "r": Vector3(0.1, -0.12, -0.18)}


func punch(t: float, name: String, combo := 0) -> Dictionary:
	var at: Vector3 = PadSim.TARGETS[name]
	return {"t": t, "kind": "punch", "punch": name, "at": [at.x, at.y, at.z], "combo": combo}


func swing(t: float, name: String) -> Dictionary:
	return {"t": t, "kind": "swing", "swing": name, "tele": 2.0}


func world_with(events: Array, round_s := 60.0, southpaw := false) -> PadWorld:
	var w := PadWorld.new()
	w.good_speed = GOOD
	w.southpaw = southpaw
	w.start([{"slug": "test", "events": events, "bpm": BPM, "length": 1000.0}], STANCE, 2, round_s, 10.0)
	return w


func fists_at(l: Vector3, r: Vector3) -> Dictionary:
	return {"l": STANCE + l, "r": STANCE + r}


# Steps the world until its phase clock reaches `to` (the song starts with each round, so song time is the round's
# clock), or until the phase changes; pose(t) -> [head offset, {l, r} fist offsets].
func run(w: PadWorld, to: float, pose: Callable) -> void:
	var phase := w.phase
	while w.clock < to - 1e-9 and w.phase == phase:
		var t := w.clock + DT
		var p: Array = pose.call(t)
		w.step(t, DT, STANCE + p[0], fists_at(p[1].l, p[1].r))


func standing(_t: float) -> Array:
	return [Vector3.ZERO, GUARD]


# A fist that sits at guard and drives along `dir` through the mitt of `name` at `speed`, reaching it at `at`.
func throw(name: String, hand: String, dir: Vector3, speed: float, at: float, southpaw := false) -> Callable:
	return func(t: float) -> Array:
		var fists := GUARD.duplicate()
		var target := PadSim.target_for(PadSim.TARGETS[name], southpaw)
		fists[hand] = target + dir.normalized() * speed * (t - at) if absf(t - at) < 0.25 else GUARD[hand]
		return [Vector3.ZERO, fists]


func events_of(w: PadWorld, kind: String) -> Array:
	return w.happened.filter(func(e: Dictionary) -> bool: return e.kind == kind)


# Direction of travel decides the kind: straights go forward, hooks across towards the centre, uppercuts up.
func test_a_punch_is_classified_by_its_direction_of_travel() -> void:
	var cases := [
		[Vector3(0, 0, -4), "l", "straight"], [Vector3(0.5, 0.3, -4), "r", "straight"],
		[Vector3(4, 0, -1.5), "l", "hook"], [Vector3(-4, 0.2, -1.5), "r", "hook"],
		[Vector3(0, 4, -1.5), "l", "upper"], [Vector3(-0.5, 3.5, -2), "r", "upper"],
		# A compact hook into a mitt in front of the lead shoulder, and a cross that drifts in to the centre line.
		[Vector3(3.8, 0, -1.3), "l", "hook"], [Vector3(-1.2, 0, -3.5), "r", "straight"],
		# A left fist moving right-to-left is not a lead hook: it is a straight that drifts outward.
		[Vector3(-2, 0, -3), "l", "straight"],
	]
	for c in cases:
		assert_true(PadSim.classify(c[0], c[1]) == c[2], "%s %s: %s, expected %s" % [c[0], c[1], PadSim.classify(c[0], c[1]), c[2]])


# A punch is good when the right fist throws the right kind fast enough near its beat; each fault says what to change.
func test_a_landed_punch_is_judged_on_hand_kind_speed_and_timing() -> void:
	var cases := [
		["jab", "l", "l", Vector3(0, 0, -4), 0.0, []],
		["jab", "l", "r", Vector3(0, 0, -4), 0.0, ["use your left"]],
		["jab", "r", "r", Vector3(0, 0, -4), 0.0, []],
		["lead_hook", "l", "l", Vector3(0, 0, -4), 0.0, ["straight, not hook"]],
		["cross", "r", "r", Vector3(0, 0, -2), 0.0, ["slow: 2.0 of 3.0 m/s"]],
		["rear_upper", "r", "r", Vector3(0, 4, -1), 0.2, ["late 200 ms"]],
	]
	for c in cases:
		var j := PadSim.judge(c[0], c[1], c[2], c[3], c[4], GOOD)
		assert_true(j.faults == c[5] and j.good == c[5].is_empty(), "%s for %s by %s: %s" % [c[0], c[1], c[2], j])
	var strong := PadSim.judge("jab", "l", "l", Vector3(0, 0, -5), 0.0, GOOD)
	for other in [PadSim.judge("jab", "l", "l", Vector3(0, 0, -2), 0.0, GOOD), PadSim.judge("jab", "l", "r", Vector3(0, 0, -5), 0.0, GOOD),
			PadSim.judge("jab", "l", "l", Vector3(0, 0, -5), 0.1, GOOD)]:
		assert_true(strong.points > other.points, "points: strong %d, %s %d" % [strong.points, other.faults, other.points])
	var names := ["jab", "cross", "lead_hook", "rear_upper"].map(func(n: String) -> String: return PadSim.say(n, PadSim.hand_for(n, true)))
	assert_true(names == ["jab", "cross", "right hook", "left uppercut"], "a southpaw's calls: %s" % [names])


# The world measures speed and direction from the fist's frames as it enters the mitt; a southpaw's mitts and
# hands are mirrored.
func test_a_fist_driven_through_the_mitt_lands_with_its_measured_speed() -> void:
	var cases := [
		["jab", "l", Vector3(0, 0, -1), 4.0, true, false], ["jab", "l", Vector3(0, 0, -1), 1.5, false, false],
		["rear_hook", "r", Vector3(-1, 0, -0.3), 4.0, true, false], ["rear_hook", "r", Vector3(0, 0, -1), 4.0, false, false],
		["lead_upper", "l", Vector3(0, 1, -0.3), 4.0, true, false], ["lead_upper", "r", Vector3(0, 1, -0.3), 4.0, false, false],
		["jab", "r", Vector3(0, 0, -1), 4.0, true, true], ["lead_hook", "r", Vector3(-1, 0, -0.3), 4.0, true, true],
	]
	for c in cases:
		var w := world_with([punch(5.0, c[0])], 60.0, c[5])
		run(w, 6.0, throw(c[0], c[1], c[2], c[3], 5.0, c[5]))
		var landed := events_of(w, "land")
		assert_true(landed.size() == 1, "%s: one landing, got %s" % [c, landed.size()])
		assert_true(landed[0].good == c[4], "%s: %s" % [c, landed[0]])
		assert_near(landed[0].speed, c[3], 0.15, "%s: speed" % [c])
	var parked := world_with([punch(5.0, "jab")])
	run(parked, 6.0, func(_t: float) -> Array: return [Vector3.ZERO, {"l": PadSim.TARGETS.jab, "r": GUARD.r}])
	assert_true(events_of(parked, "land").is_empty(), "a fist left resting on the mitt does not land")


func test_a_punch_never_thrown_is_a_miss_that_costs_only_the_streak() -> void:
	var w := world_with([punch(5.0, "jab")])
	w.streak = 6
	run(w, 6.0, standing)
	assert_true(events_of(w, "miss").size() == 1 and w.missed == 1 and w.streak == 0 and w.score == 0, "missed %d" % w.missed)
	assert_true(w.phase == "round", "a miss ends nothing")


# The coach's hook arcs in from their shoulder at head height: duck under it or get hit (a slip either way stays
# on its arc). Their straight drives at your face: slip to either side, duck, or pull back. Head hits use the
# headset against the glove's path, like weave's bullets.
func test_the_coach_swing_hits_a_head_that_does_not_slip_or_duck() -> void:
	var cases := [
		["hook_l", Vector3.ZERO, true], ["hook_l", Vector3(0, -0.3, 0), false], ["hook_l", Vector3(0.3, 0, 0), true],
		["hook_l", Vector3(-0.3, 0, 0), true], ["hook_r", Vector3(-0.3, 0, 0), true], ["hook_r", Vector3(0.1, -0.28, 0.05), false],
		["straight", Vector3.ZERO, true], ["straight", Vector3(0.25, 0, 0), false], ["straight", Vector3(-0.25, -0.05, 0), false],
		["straight", Vector3(0, -0.3, 0), false], ["straight", Vector3(0, 0, 0.3), false], ["straight", Vector3(0.1, 0, 0), true],
	]
	for c in cases:
		var w := world_with([swing(5.0, c[0])])
		w.score = 500
		run(w, 6.0, func(t: float) -> Array: return [c[1] if t > 4.0 else Vector3.ZERO, GUARD])
		var hurt := events_of(w, "hurt").size()
		assert_true((hurt == 1) == c[2], "%s with head at %s: hurt %d" % [c[0], c[1], hurt])
		assert_true(events_of(w, "slip").size() == 1 - hurt, "%s at %s: a miss is a slip" % [c[0], c[1]])
		assert_true((w.score < 500) == c[2], "%s: a hit costs points, a slip earns some (%d)" % [c[0], w.score])
	var arc := [PadSim.glove("hook_l", -PadSim.SWING_S / 2.0), PadSim.glove("hook_l", 0.0)]
	assert_true(arc[0].x < -0.5 and arc[0].z < -0.2 and absf(arc[1].x) < 1e-3, "a hook comes round from the coach's side: %s" % [arc])


# The warm-up waits for the player: a punch keeps its mitt and its call until it lands, however late.
func test_the_warm_up_waits_for_a_player_who_hesitates() -> void:
	var w := PadWorld.new()
	w.good_speed = GOOD
	w.start([{"slug": "test", "events": [], "bpm": BPM, "length": 1000.0}], STANCE, 1, 60.0, 10.0, true)
	run(w, 5.0, standing)
	var called := w.call_at(w.clock)
	assert_true(called.size() == 1 and called[0].punch == "jab" and w.waiting(called[0], w.clock), "still calling the jab at 5 s: %s" % [called])
	run(w, 6.0, throw("jab", "l", Vector3(0, 0, -1), 4.0, 5.5))
	assert_true(events_of(w, "land").size() == 1, "the late jab lands: %s" % [events_of(w, "land")])
	run(w, 7.0, standing)
	assert_true(w.guide_step == 1, "then the warm-up moves on: step %d" % w.guide_step)


# How far the head must get out of the way is the defence setting, so a player who can only duck 12 cm or lean
# 8 cm still can; off takes the swings out.
func test_the_defence_setting_sets_how_far_a_dodge_must_go() -> void:
	var cases := [
		["full", "hook_l", Vector3(0, -0.12, 0), 1], ["gentle", "hook_l", Vector3(0, -0.12, 0), 0],
		["full", "straight", Vector3(0.08, 0, 0), 1], ["gentle", "straight", Vector3(0.08, 0, 0), 0],
		["gentle", "hook_l", Vector3.ZERO, 1], ["off", "hook_l", Vector3.ZERO, 0],
	]
	for c in cases:
		var w := PadWorld.new()
		w.defence = c[0]
		w.start([{"slug": "test", "events": [swing(5.0, c[1])], "bpm": BPM, "length": 1000.0}], STANCE, 1, 60.0, 10.0)
		run(w, 6.0, func(t: float) -> Array: return [c[2] if t > 4.0 else Vector3.ZERO, GUARD])
		assert_true(w.hurts == c[3], "%s %s with the head at %s: hurt %d" % (c.slice(0, 3) + [w.hurts]))


# A warm-up swing the player can't dodge comes again only a few times, with a deeper hint, then the warm-up moves on.
func test_the_warm_up_moves_past_a_swing_the_player_cannot_dodge() -> void:
	var w := PadWorld.new()
	w.start([{"slug": "test", "events": [], "bpm": BPM, "length": 1000.0}], STANCE, 1, 60.0, 10.0, true)
	w.guide_step = PadWorld.GUIDE.size() - 3
	w.next_guide()
	run(w, 60.0, standing)
	var texts := events_of(w, "guide").map(func(e: Dictionary) -> String: return e.text)
	assert_true(w.phase == "round", "on to round 1 after %d hits: %s" % [w.hurts, texts])
	assert_true(w.hurts == 2 * PadWorld.GUIDE_TRIES, "each swing tried %d times: hurt %d" % [PadWorld.GUIDE_TRIES, w.hurts])
	assert_true(texts.any(func(x: String) -> bool: return "bend your knees" in x), "a deeper hint on a retry: %s" % [texts])
	assert_true(texts.filter(func(x: String) -> bool: return x.begins_with("moving on")).size() == 2, "each skip is said: %s" % [texts])


# How much room the farthest mitt leaves to the play-area edge, from a stance in a 3x3 m room (room space, the room's
# -Z forward): about 0.7 m reach forward, so a stance 0.6 m from the front wall puts the jab mitt at it.
func test_the_room_check_measures_the_mitts_against_the_walls() -> void:
	var room := [Vector2(-1.5, -1.5), Vector2(1.5, -1.5), Vector2(1.5, 1.5), Vector2(-1.5, 1.5)]
	var cases := [[Vector2.ZERO, 0.95, 1.05], [Vector2(0, -0.9), 0.05, 0.15], [Vector2(0, -1.2), -0.25, -0.15], [Vector2(1.3, 0), 0.0, 0.08]]
	for c in cases:
		var at: Vector2 = c[0]
		var margin := PadSim.room_margin(room, func(v: Vector3) -> Vector2: return Vector2(v.x, v.z), Vector3(at.x, 1.6, at.y))
		assert_true(margin > c[1] and margin < c[2], "stance at %s: %.2f m to spare" % [at, margin])


# Each round plays the next song of the plan and ends with it (or at round_s), with a warning 10 s before the end
# and the round's summary at the rest; the last round ends the workout.
func test_rounds_take_the_songs_in_turn_and_end_with_them() -> void:
	var w := PadWorld.new()
	w.start([{"slug": "a", "events": [punch(5.0, "jab")], "bpm": BPM, "length": 30.0},
			{"slug": "b", "events": [punch(5.0, "cross")], "bpm": 100.0, "length": 15.0}], STANCE, 3, 20.0, 10.0)
	assert_true(events_of(w, "bell")[0].slug == "a" and w.round_len == 20.0, "round 1: song a cut at round_s")
	run(w, 9.9, standing)
	assert_true(events_of(w, "warning").is_empty(), "no warning yet")
	run(w, 10.1, standing)
	assert_true(events_of(w, "warning").size() == 1, "10 s to go")
	run(w, 30.0, standing)
	var rest := events_of(w, "rest")
	assert_true(w.phase == "rest" and rest.size() == 1 and rest[0].summary.missed == 1, "rest with round 1's summary: %s" % [rest])
	assert_true(PadWorld.summary_text(rest[0].summary).begins_with("0% good  (0 of 1)"), PadWorld.summary_text(rest[0].summary))
	run(w, 10.1, standing)
	assert_true(w.phase == "round" and w.round_len == 15.0 and events_of(w, "bell")[1].slug == "b", "round 2: song b, its own length")
	run(w, 30.0, standing)
	run(w, 10.1, standing)
	assert_true(events_of(w, "bell")[2].slug == "a", "round 3 goes back to song a")
	run(w, 30.0, standing)
	assert_true(w.phase == "done" and w.missed == 3, "done after 3 rounds: %s" % w.phase)


func test_effort_follows_punch_rate_and_speed() -> void:
	var cases := [[0.0, 0.0, 3.0], [25.0, 4.0, 5.0], [52.0, 4.0, 7.2], [70.0, 4.5, 8.5], [70.0, 2.0, 5.8], [200.0, 6.0, 8.5]]
	for c in cases:
		assert_near(PadSim.met(c[0], c[1]), c[2], 0.15, "%d a minute at %.1f m/s" % [c[0], c[1]])


# Plays `map` with the puppet's cues, the warm-up first if `guide`; the round ends with the song.
func puppet_session(map: Dictionary, round_s: float, guide := false) -> PadWorld:
	var w := PadWorld.new()
	w.good_speed = GOOD
	var p := Puppet.new()
	p.home = STANCE
	p.start_puppet()
	w.start([{"slug": map.slug, "events": map.events, "bpm": map.bpm, "length": map.events.back().t + 3.0}], p.home, 1, round_s, 10.0, guide)
	var song_t := 0.0
	while w.phase in ["guide", "round"]:
		song_t = w.clock + DT if w.phase == "round" else 0.0
		PadCues.run(p, w, w.song_t if w.phase == "guide" else song_t)
		p.step(DT)
		w.step(song_t, DT, p.out.head.origin, PadSim.fists(p.out.left, p.out.right))
	p.free()
	return w


# A steady player who follows every call and every swing lands every punch good and is never hit, at every
# difficulty of one song, and goes through the warm-up into a full round of the longest generated song. One song
# keeps the test quick; tools/padflow.py checks every map.
func test_a_perfect_puppet_completes_a_round() -> void:
	var files := ["groove-120.easy.json", "groove-120.json", "groove-120.hard.json", "warmup-100.json"]
	for f: String in files:
		var map: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(MAPS.path_join(f)))
		assert_true(map.format == PadWorld.FORMAT, "%s: format %s" % [f, map.get("format")])
		var guide := f == "warmup-100.json"
		var w := puppet_session(map, 180.0, guide)
		var weak := w.happened.filter(func(e: Dictionary) -> bool: return e.kind == "land" and not e.good)
		assert_true(w.missed == 0 and w.weak == 0 and w.hurts == 0, "%s: missed %d weak %d hurt %d; first weak %s" % [f, w.missed, w.weak, w.hurts, weak.slice(0, 2)])
		assert_true(w.good > 0 and w.slips > 0 and w.phase == "done", "%s: good %d slips %d phase %s" % [f, w.good, w.slips, w.phase])
		assert_true(events_of(w, "guide").size() == (PadWorld.GUIDE.size() if guide else 0), "%s: warm-up steps %d" % [f, events_of(w, "guide").size()])
