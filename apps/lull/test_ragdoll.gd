extends Testing

const DT := 1.0 / 90.0
# Not a shipped body: proves a four-legged shape runs on the same code as the human.
const HOUND := {
	"radius": 0.4,
	"points": {"hip": [0, 0.6, 0.4], "withers": [0, 0.65, -0.3], "head": [0, 0.8, -0.6],
			"fl": [0.12, 0.05, -0.3], "fr": [-0.12, 0.05, -0.3], "bl": [0.12, 0.05, 0.4], "br": [-0.12, 0.05, 0.4]},
	"parts": [
		{"name": "back", "a": "hip", "b": "withers", "r": 0.12},
		{"name": "head", "a": "withers", "b": "head", "r": 0.09, "sever": true},
		{"name": "leg_fl", "a": "withers", "b": "fl", "r": 0.04, "sever": true},
		{"name": "leg_fr", "a": "withers", "b": "fr", "r": 0.04, "sever": true},
		{"name": "leg_bl", "a": "hip", "b": "bl", "r": 0.04, "sever": true},
		{"name": "leg_br", "a": "hip", "b": "br", "r": 0.04, "sever": true},
	],
	"braces": [],
	"gait": {"stride": 0.8, "swings": [
		{"pivot": "withers", "points": ["fl"], "deg": 25, "phase": 0}, {"pivot": "hip", "points": ["br"], "deg": 25, "phase": 0},
		{"pivot": "withers", "points": ["fr"], "deg": 25, "phase": 180}, {"pivot": "hip", "points": ["bl"], "deg": 25, "phase": 180}]},
	"arm": {"pivot": "withers", "points": ["head"]},
	"eyes": "head",
}


func human() -> LullBody:
	return LullBody.new(LullCatalog.shared().bodies.human)


func link_error(b: LullBody) -> float:
	return b.links.reduce(func(worst: float, l: Dictionary) -> float:
		return maxf(worst, absf(b.pos[l.i].distance_to(b.pos[l.j]) - l.len) / l.len), 0.0)


func fall(b: LullBody, seconds: float, collide := LullBody.floor_only) -> void:
	for i in int(seconds / DT):
		b.step(DT, collide)


func test_walking_keeps_every_bone_its_length_for_any_body() -> void:
	for def in [LullCatalog.shared().bodies.human, HOUND]:
		var b := LullBody.new(def)
		for k in 20:
			b.pose(Transform3D(Basis(Vector3.UP, 0.3 * k), Vector3(k * 0.1, 0, 0)), k * 0.7, 1.0, null, DT)
			assert_true(link_error(b) < 1e-4, "frame %d: %s" % [k, link_error(b)])


func test_the_arm_points_at_its_target() -> void:
	var b := human()
	var target := Vector3(2.0, 1.6, -5.0)
	b.pose(Transform3D.IDENTITY, 0.0, 0.0, target, DT)
	var shoulder := b.at("shoulder_r")
	var hand := b.at("hand_r")
	assert_near((hand - shoulder).normalized().angle_to(target - shoulder), 0.0, 1e-3, "aim")
	assert_true(link_error(b) < 1e-4, "arm stays its length")


func test_a_ragdoll_falls_and_settles_on_the_floor_in_one_piece() -> void:
	for def in [LullCatalog.shared().bodies.human, HOUND]:
		var b := LullBody.new(def)
		b.pose(Transform3D.IDENTITY, 0.0, 0.0, null, DT)
		b.kill(0, Vector3(0, 0, -3.0))
		fall(b, 4.0)
		var top: float = Array(b.pos).map(func(p: Vector3) -> float: return p.y).max()
		var bottom: float = Array(b.pos).map(func(p: Vector3) -> float: return p.y).min()
		assert_true(top < 0.5 and bottom > -0.01, "top %s bottom %s" % [top, bottom])
		assert_true(link_error(b) < 0.03, "stretch %s" % link_error(b))
		assert_true(b.speed() < 0.05, "still moving %s" % b.speed())


func test_a_frozen_clock_freezes_the_ragdoll() -> void:
	var b := human()
	b.pose(Transform3D.IDENTITY, 0.0, 0.0, null, DT)
	b.kill(0, Vector3(0, 0, -3.0))
	var before := b.pos.duplicate()
	b.step(0.0, LullBody.floor_only)
	assert_true(b.pos == before, "moved at dt 0")


func test_severing_frees_the_limb_and_everything_beyond_it() -> void:
	var b := human()
	b.pose(Transform3D.IDENTITY, 0.0, 0.0, null, DT)
	var arm := b.part("upper_arm_r")
	var cut := b.sever(arm)
	assert_true(cut.has(b.part("forearm_r")) and cut.size() == 2, "subtree %s" % [cut])
	b.kill(arm, Vector3(4.0, 0, 0))
	fall(b, 1.5)
	var gap := b.pos[b.parts[arm].a].distance_to(b.at("shoulder_r"))
	assert_true(gap > 0.3, "arm flew off %s" % gap)


func test_a_ragdoll_lands_on_a_box_not_in_it() -> void:
	var box := Transform3D(Basis.IDENTITY, Vector3(0, 0.5, -0.5))
	var half := Vector3(1.0, 0.5, 0.4)
	var b := human()
	b.pose(Transform3D(Basis.IDENTITY, Vector3(0, 1.2, -0.5)), 0.0, 0.0, null, DT)
	b.kill(0, Vector3.ZERO)
	fall(b, 3.0, func(p: Vector3, r: float) -> Vector3: return LullGeom.push_out_of_box(LullBody.floor_only.call(p, r), r, box, half))
	var inside := Array(b.pos).filter(func(p: Vector3) -> bool: return LullGeom.box_depth(p, box, half) > 0.02)
	assert_true(inside.is_empty(), "%d points inside" % inside.size())
	var low: float = Array(b.pos).map(func(p: Vector3) -> float: return p.y).min()
	assert_true(low > 0.9, "rests on the top, lowest %s" % low)
