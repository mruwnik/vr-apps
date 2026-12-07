extends Testing

const DT := 1.0 / 90.0
const HOUND: Dictionary = preload("res://lull/test_ragdoll.gd").HOUND


func bodies() -> Array:
	return [LullCatalog.shared().bodies.human, HOUND]


func enemy(def: Dictionary) -> Dictionary:
	return {"id": 0, "body": LullBody.new(def), "yaw": 0.7, "dead": false}


# Mesh vertices in the figure's frame; skips what the part's shader discards (the far side of a cut).
func drawn_points(fig: LullFigure, i: int) -> Array[Vector3]:
	var n: MeshInstance3D = fig.parts[i]
	var cut: bool = fig.body.parts[i].cut
	var half: float = n.get_instance_shader_parameter("half_len")
	var out: Array[Vector3] = []
	for v: Vector3 in n.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
		if cut and v.y < -half - 1e-4:
			continue
		out.append(n.transform * v)
	return out


# The worst distance of any drawn surface point from its part's hit capsule surface.
func capsule_error(fig: LullFigure) -> float:
	var b := fig.body
	var worst := 0.0
	for i in b.parts.size():
		var p: Dictionary = b.parts[i]
		for q in drawn_points(fig, i):
			var off: float = q.distance_to(Geometry3D.get_closest_point_to_segment(q, b.pos[p.a], b.pos[p.b])) - p.r
			worst = maxf(worst, absf(off))
	return worst


# What you see is what gets hit: walking, aiming, ragdolling and severed, every body part is drawn on its capsule.
func test_every_part_is_drawn_on_its_hit_capsule() -> void:
	for def in bodies():
		var e := enemy(def)
		var b: LullBody = e.body
		var fig := LullFigure.new(b)
		for k in 30:
			b.pose(Transform3D(Basis(Vector3.UP, e.yaw + 0.1 * k), Vector3(0.05 * k, 0, 0)), k * 0.5, 1.0, Vector3(1, 1.5, -4) if k > 15 else null, DT)
			fig.pose(e, DT)
		assert_true(capsule_error(fig) < 0.002, "%s alive: %.4f m off" % [def.eyes, capsule_error(fig)])
		e.dead = true
		b.kill(1, Vector3(1.5, 2.0, -2.0))
		for i in b.parts.size():
			if b.parts[i].sever and not b.parts[i].cut:
				b.sever(i)
				break
		for k in 60:
			b.step(DT, LullBody.floor_only)
			fig.pose(e, DT)
		# Ragdoll links stretch a little; the drawn capsule keeps its rest length.
		assert_true(capsule_error(fig) < 0.03, "%s ragdoll: %.4f m off" % [def.eyes, capsule_error(fig)])
		fig.free()


# A cut part ends flat at its cut joint, and both the part and the stump left behind show a face there.
func test_a_severed_part_shows_its_cut_faces() -> void:
	for def in bodies():
		var e := enemy(def)
		var b: LullBody = e.body
		var fig := LullFigure.new(b)
		b.pose(Transform3D(Basis(Vector3.UP, e.yaw), Vector3.ZERO), 0.0, 0.0, null, DT)
		fig.pose(e, DT)
		var p := b.parts.find_custom(func(x: Dictionary) -> bool: return x.sever)
		var joint: int = b.parts[p].a
		b.sever(p)
		e.dead = true
		b.kill(p, Vector3(3, 1, 0))
		for k in 30:
			b.step(DT, LullBody.floor_only)
			fig.pose(e, DT)
		var axis: Vector3 = (b.pos[b.parts[p].b] - b.pos[b.parts[p].a]).normalized()
		var face: Node3D = fig.faces[p].limb
		assert_true(face.visible and face.position.distance_to(b.pos[b.parts[p].a]) < 0.002, "%s limb face at the cut" % def.eyes)
		assert_near(absf((face.basis.y.normalized()).dot(axis)), 1.0, 0.01, "%s limb face across the part" % def.eyes)
		var stump: Node3D = fig.faces[p].stump
		assert_true(stump.visible and stump.position.distance_to(b.pos[joint]) < 0.002, "%s stump at the joint" % def.eyes)
		# The stump's face is not buried in what stays on the body (the head's face would sit inside the chest).
		var face_xf: Transform3D = stump.transform * (fig.faces[p].stump_face as Node3D).transform
		var r: float = b.parts[p].r
		for k in 8:
			var rim := face_xf * (Vector3(cos(k * TAU / 8), 0, sin(k * TAU / 8)) * r * 0.9)
			for q: Dictionary in b.parts:
				if q.cut or fig.carried(p).has(b.parts.find(q)):
					continue
				var gap: float = rim.distance_to(Geometry3D.get_closest_point_to_segment(rim, b.pos[q.a], b.pos[q.b])) - q.r
				assert_true(gap > -0.005, "%s stump face rim %.3f m inside %s" % [def.eyes, -gap, q.name])
		assert_near(fig.parts[p].get_instance_shader_parameter("cut_a"), 1.0, 0.0, "%s part drawn flat at the cut" % def.eyes)
		fig.free()


# The eyes sit on the surface of the part that carries the body's `eyes` point and look where the body faces.
func test_eyes_sit_on_the_head_and_look_ahead() -> void:
	for def in bodies():
		var e := enemy(def)
		var b: LullBody = e.body
		var fig := LullFigure.new(b)
		for yaw in [0.0, 1.2, -2.5]:
			e.yaw = yaw
			b.pose(Transform3D(Basis(Vector3.UP, yaw), Vector3(1, 0, 2)), 0.0, 0.0, null, DT)
			fig.pose(e, DT)
			var head: Dictionary = b.parts[fig.eye_part]
			var ahead := Basis(Vector3.UP, yaw) * Vector3.FORWARD
			for eye: Node3D in fig.eyes:
				var gap: float = eye.position.distance_to(Geometry3D.get_closest_point_to_segment(eye.position, b.pos[head.a], b.pos[head.b])) - head.r
				assert_true(absf(gap) < 0.012, "%s yaw %s: eye %.3f m off the surface" % [def.eyes, yaw, gap])
				assert_true((eye.position - b.at(def.eyes)).normalized().dot(ahead) > 0.6, "%s yaw %s: eye faces ahead" % [def.eyes, yaw])
		fig.free()


func hit(energy: float, blocked := false, killed := false) -> Dictionary:
	return {"kind": "hit", "energy": energy, "blocked": blocked, "killed": killed, "at": Vector3(0, 1.2, -1), "normal": Vector3(0, 0, 1)}


func spawned(e: Dictionary) -> Dictionary:
	var fx := LullFx.new()
	fx.hit(e)
	var n := {}
	for pool: String in LullFx.POOLS:
		n[pool] = fx.live(pool)
	fx.free()
	return n


# Effects live on the game clock: a stopped clock freezes them mid-air, a running one plays them out.
func test_hit_effects_run_on_game_time() -> void:
	var fx := LullFx.new()
	fx.hit(hit(15.0, false, true))
	fx.step(1.0 / 90.0)
	var before: PackedVector3Array = fx.pools.spark.pos.duplicate()
	var counts := spawned(hit(15.0, false, true))
	for k in 200:
		fx.step(0.0)
	assert_true(fx.pools.spark.pos == before and fx.live("ink") == counts.ink, "frozen clock moved or aged effects")
	for k in 6 * 90:
		fx.step(1.0 / 90.0)
	for pool: String in ["spark", "ink", "chunk", "flash", "ring"]:
		assert_true(fx.live(pool) == 0, "%s still live after 6 game seconds" % pool)
	assert_true(fx.live("splat") > 0, "ink left splats on the floor")
	fx.free()


func test_hit_effects_scale_with_energy_and_read_by_outcome() -> void:
	var soft := spawned(hit(2.0))
	var hard := spawned(hit(30.0))
	assert_true(hard.spark > soft.spark and hard.ink > soft.ink, "harder hit, more: %s vs %s" % [hard, soft])
	var blocked := spawned(hit(30.0, true))
	assert_true(blocked.ink == 0 and blocked.ring == 1 and blocked.spark > 0, "a blocked hit glances off, no ink: %s" % blocked)
	var kill := spawned(hit(30.0, false, true))
	assert_true(kill.ink > hard.ink and kill.flash == 1 and hard.ring == 0, "a kill outdoes a hurt: %s vs %s" % [kill, hard])


func test_quality_scales_effects() -> void:
	var view := LullView.new()
	var sparks := []
	for name: String in LullView.QUALITIES:
		view.set_quality(name)
		sparks.append(spawned(hit(30.0, false, true)).spark)
	assert_true(sparks[0] < sparks[1] and sparks[1] < sparks[2], "sparks by quality %s" % [sparks])
	view.set_quality("medium")
	view.free()


# Weapons are drawn from their volumes: every drawn surface point lies on its hit capsule, for every weapon (the
# pistol's barrel on the firing ray at any grip angle follows, since its pose is applied to both alike).
func test_every_weapon_is_drawn_on_its_hit_volumes() -> void:
	var view := LullView.new()
	for name: String in LullCatalog.shared().weapons:
		var def: Dictionary = LullCatalog.shared().weapons[name]
		var root := view.item({"def": def})
		var meshes := root.get_children()
		for k in def.volumes.size():
			var v: Dictionary = def.volumes[k]
			var n: MeshInstance3D = meshes[k]
			var worst := 0.0
			for p: Vector3 in n.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
				var q := n.transform * p
				var off := q.distance_to(Geometry3D.get_closest_point_to_segment(q, LullGeom.vec3(v.a), LullGeom.vec3(v.b))) - float(v.r)
				worst = maxf(worst, absf(off))
			assert_true(worst < 0.001, "%s volume %d drawn %.4f m off" % [name, k, worst])
		root.free()
	view.free()
