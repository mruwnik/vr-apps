extends Testing


func test_shiba_is_shiba_sized() -> void:
	var sit := Dogs.extent("sit")
	var lie := Dogs.extent("lie")
	assert_true(sit.y > 0.5 and sit.y < 0.65, "sitting head top %s" % sit.y)
	assert_true(lie.x > 0.55 and lie.x < 0.8, "lying nose to tail %s" % lie.x)


func test_fit_reports_headroom_and_what_is_short() -> void:
	var need := Dogs.need()
	var roomy := Dogs.fit(need + Vector3(0.1, 0.1, 0.1))
	assert_true(roomy.fits, "roomy den fits")
	assert_near(roomy.headroom, need.y + 0.1 - Dogs.extent("sit").y, 1e-6, "headroom above the sitting head")
	for short in [Vector3(-0.05, 0.1, 0.1), Vector3(0.1, -0.05, 0.1), Vector3(0.1, 0.1, -0.05)]:
		assert_true(not Dogs.fit(need + short).fits, "short by %s doesn't fit" % short)


const Dog := preload("res://van/dog.gd")
const DT := 0.1
const FAR := {"eye": Vector3(50, 1.6, 0), "gaze": Vector3.LEFT, "hands": [Vector3(50, 0, 0), Vector3(50, 0, 0)]}


func make(den: AABB) -> Dogs:
	var dogs := Dogs.new()
	dogs.place(den)
	return dogs


func den_of(size: Vector3) -> AABB:
	return AABB(Vector3(2.0, 0.045, -size.z / 2), size)


# Every mesh's box in the Dogs frame.
func boxes(dog: Node3D) -> Array:
	var out := []
	for m in dog.find_children("*", "MeshInstance3D", true, false):
		var t: Transform3D = m.transform
		var n: Node = m.get_parent()
		while n != dog.get_parent():
			t = n.transform * t
			n = n.get_parent()
		out.append(t * m.get_aabb())
	return out


func test_head_never_exceeds_its_clamp() -> void:
	var dogs := make(den_of(Vector3(1.2, 0.7, 1.4)))
	var hi := Vector3(Dog.ROLL, Dog.YAW, Dog.PITCH_UP) + Vector3.ONE * 1e-5
	var lo := -Vector3(Dog.ROLL, Dog.YAW, Dog.PITCH_DOWN) - Vector3.ONE * 1e-5
	var span := Vector2.ZERO
	# Behind, above, below and beside the dogs, and a hand at the back of the head.
	for eye in [Vector3(4.0, 1.6, 0), Vector3(2.5, 3.0, 0), Vector3(1.0, -1.0, 0), Vector3(2.3, 0.6, 3.0)]:
		for i in 300:
			dogs.step(DT, {"eye": eye, "gaze": Vector3.LEFT, "hands": [dogs.dogs[1].transform * Vector3(-0.1, 0.5, 0), FAR.hands[1]]})
			for d in dogs.dogs:
				assert_true(d.look.clamp(lo, hi) == d.look, "look %s within %s..%s" % [d.look, lo, hi])
				span = Vector2(minf(span.x, d.look.y), maxf(span.y, d.look.y))
	assert_true(span.x < -0.5 and span.y > 0.5, "heads did turn both ways (%s)" % span)
	dogs.free()


# Long runs with the wearer moving about; a tight den (exactly what the start postures need), the wearer's den and a roomy one.
@warning_ignore("integer_division")
func test_dogs_stay_in_their_den_slots() -> void:
	for size in [Dogs.need() - Vector3(0, Dogs.CLEAR, 0), Vector3(0.89, 0.63, 1.12), Vector3(1.4, 0.8, 1.6)]:
		var den := den_of(size)
		var dogs := make(den)
		var slots := Dogs.slots(den)
		var seen := {}
		var worst := 0.0
		for i in 12000:
			var t := i * DT
			var eye := Vector3(1.0 + sin(t * 0.05), 1.6, 0.6 * cos(t * 0.07))
			var hand := den.get_center() + Vector3(0.4 * sin(t * 0.3), 0.2, 0.5 * cos(t * 0.11))
			dogs.step(DT, {"eye": eye, "gaze": (den.get_center() - eye).normalized(), "hands": [hand, FAR.hands[1]]})
			for k in 2:
				seen[dogs.dogs[k].posture()] = true
				for b: AABB in boxes(dogs.dogs[k]):
					var s: AABB = slots[k]
					worst = maxf(worst, maxf((s.position - b.position).max(b.end - s.end).x, maxf((s.position - b.position).max(b.end - s.end).y, (s.position - b.position).max(b.end - s.end).z)))
		assert_true(worst <= 0.01, "den %s: parts poke %.3f m out of their slot" % [size, worst])
		assert_true(seen.size() >= 2, "den %s: postures used %s" % [size, seen.keys()])
		dogs.free()


func test_asleep_breathes_slower() -> void:
	var rate := func(posture: String) -> int:
		var dogs := make(den_of(Vector3(1.2, 0.7, 1.4)))
		var d: Node3D = dogs.dogs[0]
		d.to = d.stance(posture, "edge")
		d.from = d.to
		d.hold = 1000.0
		var rises := 0
		var last := 0.0
		for i in 600:
			dogs.step(DT, FAR)
			if last < 0 and d.breath >= 0:
				rises += 1
			last = d.breath
		dogs.free()
		return rises
	var asleep: int = rate.call("curl")
	var awake: int = rate.call("lie")
	assert_true(asleep > 5 and asleep < awake * 0.7, "breaths a minute asleep %s, awake %s" % [asleep, awake])


func test_hand_at_the_head_is_petting_and_buzzes_gently() -> void:
	var dogs := make(den_of(Vector3(1.2, 0.7, 1.4)))
	var d: Node3D = dogs.dogs[1]
	var pulses := []
	for i in 30:
		var head: Vector3 = d.transform * (Dog.POSES[d.posture()].head + Vector3(0, 0.08, 0.02 * sin(i * 0.8)))
		pulses.append_array(dogs.step(DT, {"eye": FAR.eye, "gaze": FAR.gaze, "hands": [FAR.hands[0], head]}))
	assert_true(d.petting == 1 and dogs.dogs[0].petting == -1, "only the touched dog is petted")
	assert_true(d.wag > 0.9, "and wags (%s)" % d.wag)
	assert_true(pulses.size() >= 2 and pulses.all(func(p: Array) -> bool: return p[0] == 1 and p[1] <= 0.15), "gentle pulses on the petting hand %s" % [pulses])
	dogs.free()


const FLOOR := 0.045
const DEN := AABB(Vector3(1.96, FLOOR, -0.56), Vector3(0.89, 0.63, 1.12))
const KITCHEN := AABB(Vector3(0.3, 0, -0.85), Vector3(1.2, 0.9, 0.6))
const LOCKER := AABB(Vector3(0.0, 0, 0.55), Vector3(0.5, 1.8, 0.3))
const BED_BOX := AABB(Vector3(1.96, 0, -0.85), Vector3(1.35, 0.725, 1.7))


# A van floor: kitchen along one wall, a locker by the door, the bed box (den carved out by Dogs) at the rear.
func furnished(bed_top: float) -> Dogs:
	var dogs := make(DEN)
	var bed := {"front": 1.96, "rear": 3.31, "half": 0.85, "top": bed_top, "headroom": 1.9 - bed_top, "low": []}
	dogs.set_surroundings({"area": Rect2(0, -0.85, 3.31, 1.7), "floor": FLOOR, "obstacles": [KITCHEN, LOCKER, BED_BOX], "bed": bed})
	return dogs


func inside_xz(p: Vector3, b: AABB) -> bool:
	return p.x > b.position.x and p.x < b.end.x and p.z > b.position.z and p.z < b.end.z


# Long seeded runs: out of the den a dog's body (chest, middle, rump) is never in furniture or off the floor; it
# only rises off the floor onto a bed it can jump to.
func test_outings_keep_out_of_furniture_and_jump_only_onto_a_reachable_bed() -> void:
	for case in [[FLOOR + 0.725 + 0.12, true], [FLOOR + 1.0, false]]:
		var dogs := furnished(case[0])
		var seen := {}
		var highest := 0.0
		for i in 18000:
			var t := i * DT
			var eye := Vector3(1.2 + 0.5 * sin(t * 0.02), 1.6, 0.2 * cos(t * 0.03))
			dogs.step(DT, {"eye": eye, "gaze": Vector3.RIGHT, "hands": FAR.hands})
			for d in dogs.dogs:
				seen[d.where] = true
				var c: Vector3 = d.transform * Dog.centre_of(d.posture())
				highest = maxf(highest, c.y - FLOOR)
				if d.where != "floor" or c.y > FLOOR + 0.05:
					continue
				var fwd: Vector3 = d.transform.basis.x.normalized()
				for p in [c - fwd * 0.2, c, c + fwd * 0.2]:
					var hit: Array = [KITCHEN, LOCKER, BED_BOX].filter(func(b: AABB) -> bool: return inside_xz(p, b) and not inside_xz(p, DEN))
					assert_true(hit.is_empty() and absf(p.z) < 0.85 and p.x > 0 and p.x < 3.31, "bed %.2f: dog at %s in %s" % [case[0], p, hit])
		assert_true(seen.has("floor"), "bed %.2f: dogs went out (%s)" % [case[0], seen.keys()])
		assert_true(seen.has("bed") == case[1], "bed %.2f: on the bed %s, expected %s" % [case[0], seen.has("bed"), case[1]])
		assert_true((highest > case[0] - FLOOR - 0.01) == case[1], "bed %.2f: highest body centre %.2f m up" % [case[0], highest])
		dogs.free()


func test_blinks_are_rare_and_quick() -> void:
	var dogs := make(den_of(Vector3(1.2, 0.7, 1.4)))
	var d: Node3D = dogs.dogs[1]
	d.hold = 10000.0
	var starts := []
	var closed := 0.0
	var was_open := true
	for i in 6000:
		dogs.step(DT / 2, FAR)
		var shut: bool = d.eyes < 0.2
		closed = closed + DT / 2 if shut else 0.0
		assert_true(closed <= Dog.BLINK_TIME + DT, "a blink lasts %.2f s" % closed)
		if shut and was_open:
			starts.append(i * DT / 2)
		was_open = not shut
	var gaps: Array = range(1, starts.size()).map(func(k: int) -> float: return starts[k] - starts[k - 1])
	assert_true(gaps.size() >= 6 and gaps.all(func(g: float) -> bool: return g >= Dog.BLINK[0] and g <= Dog.BLINK[1] + Dog.BLINK_TIME + DT), "blink gaps %s" % [gaps])
	dogs.free()
