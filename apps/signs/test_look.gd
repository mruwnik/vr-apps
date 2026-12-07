extends Testing

const HAND := Vector3(0.3, 1.2, -0.4)
const HEAD := Vector3(0, 1.6, 0)
const TICK := 1.0 / 90.0


func world() -> SignsWorld:
	var w := SignsWorld.new()
	w.auto_waves = false
	for e: Dictionary in [w.spawn("bat", Vector3(0.3, 1.2, -10)), w.spawn("golem", Vector3(-1.0, 1.0, -2.0)), w.spawn("wraith", Vector3(-3.0, 1.3, -2.5))]:
		e.speed = 0.0
		e.throw_at = INF
	return w


func shown(w: SignsWorld, sign: String, dir: Vector3) -> Array:
	var a := w.aim(sign, HAND, dir.normalized(), HEAD)
	a.state = "ready"
	var p := SignsPreview.new()
	p.show_aim(a, w, HEAD, Color.WHITE, TICK)
	return [a, p]


func close(a: Vector3, b: Vector3, tol := 1e-4) -> bool:
	return a.distance_to(b) <= tol


# What the gameplay does with the same pose: where the bolt or firebolt struck, or ran out.
func outcome(w: SignsWorld, sign: String, dir: Vector3) -> Dictionary:
	w.events.clear()
	w.cast(sign, "right", HAND, dir.normalized(), HEAD)
	for i in 300:
		var done := w.events.filter(func(e: Dictionary) -> bool: return e.kind in ["impact", "fizzle"])
		if not done.is_empty():
			return done[0]
		w.step(TICK, HEAD)
	return {}


# The aim line runs from the wand to exactly where the spell then lands, for a hit, the floor and the range limit.
func test_preview_line_ends_where_the_cast_lands() -> void:
	for c in [["bolt", Vector3(0, 0, -1), "bat"], ["bolt", Vector3(1, 0.3, -1), "range"], ["bolt", Vector3(0, -1, -1), "floor"],
			["firebolt", Vector3(0, 0, -1), "bat"], ["firebolt", Vector3(1, 0.3, -1), "range"], ["firebolt", Vector3(0, -1, -1), "floor"]]:
		var w := world()
		var r := shown(w, c[0], c[1])
		var p: SignsPreview = r[1]
		var landed := outcome(w, c[0], c[1])
		var at: Vector3 = landed.get("to", landed.get("pos", Vector3.INF))
		assert_true(close(p.drawn.path[0], HAND) and close(p.drawn.path[1], at, 1e-3), "%s at %s: line %s, landed %s" % [c[0], c[2], p.drawn.path, at])
		assert_true(close(p.drawn.end, r[0].end), "%s at %s: end marker on aim's end" % [c[0], c[2]])
		p.free()


func test_firebolt_preview_draws_the_blast_the_world_applies() -> void:
	var w := world()
	var r := shown(w, "firebolt", Vector3(0, 0, -1))
	var p: SignsPreview = r[1]
	var radius: float = SignsWorld.SPELLS.firebolt.radius
	assert_true(p.blast.visible and close(p.blast.transform.origin, r[0].end), "blast sphere at the impact: %s" % p.blast.transform.origin)
	assert_near(p.blast.transform.basis.get_scale().x, radius, 1e-4, "blast sphere radius (unit mesh)")
	var landed := outcome(w, "firebolt", Vector3(0, 0, -1))
	assert_true(landed.hits == r[0].hits, "caught what the preview ringed: %s vs %s" % [landed.hits, r[0].hits])
	p.free()


func test_area_previews_take_their_shape_from_aim() -> void:
	var w := world()
	var fire := shown(w, "fire", Vector3(0, -0.3, -1))
	var corners: PackedVector3Array = fire[1].drawn.strip
	for k in 4:
		assert_near(SignsWorld.segment_distance(fire[0].a, fire[0].b, SignsWorld.flat(corners[k])), fire[0].radius, 1e-4, "fire strip corner %d" % k)
	assert_near(corners[0].distance_to(corners[1]), fire[0].a.distance_to(fire[0].b), 1e-4, "fire strip length")
	var frost := shown(w, "frost", Vector3(-0.3, 0, -1))
	var cone: MeshInstance3D = frost[1].cone
	var axis: Vector3 = frost[0].dir
	var length: float = frost[0].range
	assert_true(close(cone.transform.origin - axis * length / 2.0, HAND), "cone apex at the wand")
	assert_near(cone.transform.basis.get_scale().y, length, 1e-4, "cone length")
	assert_near(cone.transform.basis.get_scale().x, length * tan(frost[0].half_angle), 1e-4, "cone mouth radius")
	assert_true(close(cone.transform.basis.y.normalized(), axis), "cone along the aim")
	var quake := shown(w, "quake", Vector3(0, 0, -1))
	var ring: Dictionary = quake[1].drawn.rings[0]
	assert_near(ring.radius, quake[0].radius, 1e-6, "quake ring radius")
	assert_true(close(SignsWorld.flat(ring.centre), SignsWorld.flat(HEAD)), "quake ring round the feet")
	var shield := shown(w, "shield", Vector3(0, 0.2, -1))
	assert_true(close(shield[1].disc.transform.origin, shield[0].end), "shield disc where it will stand")
	assert_near(shield[1].disc.transform.basis.get_scale().x, shield[0].radius, 1e-4, "shield disc radius")
	for r: Array in [fire, frost, quake, shield]:
		r[1].free()


func test_preview_rings_everything_the_spell_would_catch() -> void:
	var w := world()
	var r := shown(w, "frost", Vector3(-0.5, -0.1, -1))
	var centres: Array = r[1].drawn.rings.map(func(g: Dictionary) -> Vector3: return g.centre)
	for id: int in r[0].hits:
		assert_true(centres.has(w.enemy(id).pos), "ring on %s" % w.enemy(id).kind)
	assert_true(not r[0].hits.is_empty(), "setup: frost catches the golem")
	r[1].free()


func test_quality_sets_particles_msaa_and_glow() -> void:
	for c in [["low", 0, Viewport.MSAA_DISABLED, false], ["medium", 1, Viewport.MSAA_2X, true], ["high", 2, Viewport.MSAA_4X, true]]:
		var env := Environment.new()
		var moon := DirectionalLight3D.new()
		var viewport := SubViewport.new()
		SignsScenery.set_quality(c[0], env, moon, viewport)
		assert_true(SignsFx.quality == c[1] and viewport.msaa_3d == c[2] and env.glow_enabled == c[3], "%s" % c[0])
		moon.free()
		viewport.free()
	SignsFx.quality = 1
