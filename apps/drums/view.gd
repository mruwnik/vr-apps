extends Node3D
# What the player sees. The drums stand on a round wooden stage lit by lanterns that swell on every beat. Each coming
# note is a cue that shrinks onto its drum and lands on the note's time; the four kinds differ in shape as well as
# colour (Okabe-Ito colours, safe for colour-blind players): a solid ring for the skin, a dashed ring on the rim, a
# double ring for both sticks, a filled disc for a roll. Hits burst and name their timing at the drum, misses flash red,
# combos call out their milestones, and an arrow at the edge of the view points to a cue on a drum out of sight. While
# no song plays a how-to card teaches the cues.

# Cues on drums further from the forward view come sooner, and high drums' cues start smaller so they stay by their drum.
const APPROACH_S := {"stand": 1.4, "squat": 1.4, "reach": 1.8, "turn": 2.2}
const START_SCALE := {"stand": 2.2, "squat": 2.2, "reach": 1.7, "turn": 2.2}
# A drum further than this from where the head faces is out of sight: its cues get an arrow at the edge of the view.
const OUT_OF_SIGHT_DEG := 45.0
const FLASH_S := 0.3
const POPUP_S := 0.7
const POPUP_RISE := 0.25
const MILESTONES := [10, 25, 50, 100, 150, 200, 300, 400, 500]
const SHELL_DEPTH := 0.45
const DASHES := 12
const SKIN := Color(0.93, 0.86, 0.72)
const SKIN_MARK := Color(0.55, 0.16, 0.1)
const SHELL := Color(0.45, 0.22, 0.1)
const BAND := Color(0.12, 0.08, 0.06)
const KIND_COLOUR := {"don": Color(0.9, 0.38, 0.0), "rim": Color(0.35, 0.7, 0.9), "big": Color(0.95, 0.9, 0.25), "roll": Color(0.0, 0.62, 0.45)}
const KIND_WORD := {"don": "skin", "rim": "rim", "big": "both sticks", "roll": "roll"}
const HOWTO := """DRUM CIRCLE
Hit a drum with the stick tip as its ring lands.
skin: solid ring
rim: dashed ring, hit the edge
both sticks: double ring
roll: filled disc, drum fast
Low: squat. High: reach. Sides: turn.
Harder hits score more."""
const LEGEND_ICON_EM := 1.2
# The card is lit like its text, flat; lightened, the icons hold up on a dim headset.
const LEGEND_LIGHTEN := 0.35
const LEGEND_TUBE := 0.28
const HIT_GLOW := Color(1.0, 0.9, 0.6)
const MISS_GLOW := Color(1.0, 0.08, 0.04)
const MISS_SKIN := Color(0.35, 0.03, 0.02)
const TIMING_COLOUR := {"on": Color(1.0, 0.95, 0.6), "early": Color(0.35, 0.7, 0.9), "late": Color(0.9, 0.6, 0.0)}
const DARK := Color(0.05, 0.03, 0.02)
const LANTERNS := 6
const LANTERN_RADIUS := 3.4
const STAGE_RADIUS := 1.9

var world: DrumsWorld
var drums := {}
var cues := {}
var flashes := {}
var popups: Array[Dictionary] = []
var bursts: Array[Dictionary] = []
var lanterns: Array[Dictionary] = []
var arrows := {}
var legend: HowToCard
var combo_label := label(56, 0.0022)
var scenery := Node3D.new()


func _ready() -> void:
	add_child(scenery)
	add_child(combo_label)


static func label(font: int, pixel: float) -> Label3D:
	var l := Label3D.new()
	l.font_size = font
	l.pixel_size = pixel
	l.outline_size = 16
	l.outline_modulate = DARK
	return l


func build() -> void:
	for d: Node in drums.values():
		d.queue_free()
	drums.clear()
	for c: Node in cues.values():
		c.queue_free()
	cues.clear()
	build_stage()
	for id: String in world.drums:
		var d: Dictionary = world.drums[id]
		var node := Node3D.new()
		node.transform = Transform3D(face_basis(d.normal), d.centre)
		var outer: float = d.r + float(DrumsSim.layout.rim)
		node.add_child(part(cylinder(outer, SHELL_DEPTH), Vector3(0, -SHELL_DEPTH / 2.0 - 0.005, 0), SHELL))
		for y in [-0.06, -SHELL_DEPTH + 0.06]:
			node.add_child(part(torus(outer - 0.005, outer + 0.012), Vector3(0, y, 0), BAND))
		node.add_child(part(torus(d.r, outer), Vector3.ZERO, BAND))
		var skin := part(cylinder(d.r, 0.01), Vector3.ZERO, SKIN)
		skin.name = "Skin"
		node.add_child(skin)
		node.add_child(part(cylinder(d.r * 0.28, 0.012), Vector3.ZERO, SKIN_MARK))
		add_child(node)
		drums[id] = node
		add_stand(d)
	build_legend()


# A post from the back of the shell straight down to the floor, behind the drum from the player. The high drums go
# without: their posts would stand in the forward view.
func add_stand(d: Dictionary) -> void:
	var back: Vector3 = d.centre - d.normal * SHELL_DEPTH * 0.8
	if back.y < 0.15 or d.pose == "reach":
		return
	scenery.add_child(part(cylinder(0.02, back.y), Vector3(back.x, back.y / 2.0, back.z), BAND))


func build_stage() -> void:
	for c in scenery.get_children():
		c.queue_free()
	lanterns.clear()
	var s: Vector3 = world.stance
	scenery.add_child(part(cylinder(STAGE_RADIUS, 0.08), Vector3(s.x, -0.04, s.z), Color(0.36, 0.24, 0.14)))
	scenery.add_child(part(torus(STAGE_RADIUS, STAGE_RADIUS + 0.08), Vector3(s.x, 0.0, s.z), BAND))
	var ground := PlaneMesh.new()
	ground.size = Vector2(40, 40)
	scenery.add_child(part(ground, Vector3(s.x, -0.05, s.z), Color(0.1, 0.09, 0.07)))
	for k in LANTERNS:
		var a := TAU * (k + 0.5) / LANTERNS
		var at := Vector3(s.x + sin(a) * LANTERN_RADIUS, 0.0, s.z - cos(a) * LANTERN_RADIUS)
		scenery.add_child(part(cylinder(0.03, 1.6), at + Vector3(0, 0.8, 0), BAND))
		var glow := part(sphere(0.1), at + Vector3(0, 1.72, 0), Color(1.0, 0.5, 0.15), 2.0)
		scenery.add_child(glow)
		var light := OmniLight3D.new()
		light.position = at + Vector3(0, 1.75, 0)
		light.light_color = Color(1.0, 0.65, 0.35)
		light.omni_range = 5.0
		scenery.add_child(light)
		lanterns.append({"glow": glow, "light": light})


# The how-to card's cue lines have the cue itself beside them, in a column the plate grows on its left, unshaded so it
# keeps its colour as bright as the text.
func build_legend() -> void:
	if legend != null:
		legend.queue_free()
	legend = HowToCard.new(HOWTO)
	add_child(legend)
	var lines := HOWTO.split("\n")
	var em := legend.label.font_size * legend.label.pixel_size
	var column := em * (LEGEND_ICON_EM + 0.4)
	var size := HowToCard.fit(legend.back_plate, legend.label) + Vector2(column, 0)
	(legend.back_plate.mesh as QuadMesh).size = size
	legend.back_plate.position.x = -column / 2.0
	for kind: String in KIND_COLOUR:
		var i := Array(lines).find_custom(func(l: String) -> bool: return l.begins_with(KIND_WORD[kind]))
		var mark := cue_mesh(kind, LEGEND_TUBE)
		mark.transform = Transform3D(Basis(Vector3.RIGHT, PI / 2.0).scaled(Vector3.ONE * em * LEGEND_ICON_EM / 2.0),
				Vector3(-size.x / 2.0 - column / 2.0 + HowToCard.MARGIN + em * LEGEND_ICON_EM / 2.0, ((lines.size() - 1) / 2.0 - i) * 1.25 * em, 0.01))
		for m: MeshInstance3D in mark.get_children():
			var mat: StandardMaterial3D = m.material_override
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mat.emission_enabled = false
			mat.albedo_color = Color(mat.albedo_color.lightened(LEGEND_LIGHTEN), 1.0)
			mat.no_depth_test = true
			mat.render_priority = 2
		legend.add_child(mark)


static func face_basis(n: Vector3) -> Basis:
	var x := n.cross(Vector3.FORWARD if absf(n.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT).normalized()
	return Basis(x, n, x.cross(n))


static func cylinder(r: float, h: float) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = r
	m.bottom_radius = r
	m.height = h
	return m


static func torus(inner: float, outer: float) -> TorusMesh:
	var m := TorusMesh.new()
	m.inner_radius = inner
	m.outer_radius = outer
	return m


static func sphere(r: float) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = r
	m.height = 2.0 * r
	return m


static func part(mesh: Mesh, at: Vector3, colour: Color, glow := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = at
	var mat := StandardMaterial3D.new()
	mat.albedo_color = colour
	mat.roughness = 0.75
	if glow > 0.0:
		mat.emission_enabled = true
		mat.emission = colour
		mat.emission_energy_multiplier = glow
	if colour.a < 1.0:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mi.material_override = mat
	return mi


# A cue of radius 1 in the xz plane: solid ring (skin), dashed ring (rim), double ring (both sticks), ring round a
# filled disc (roll); tube: the rings' width.
static func cue_mesh(kind: String, tube := 0.1) -> Node3D:
	var colour: Color = KIND_COLOUR[kind]
	var root := Node3D.new()
	match kind:
		"don":
			root.add_child(part(torus(1.0 - tube, 1.0), Vector3.ZERO, colour, 0.9))
		"rim":
			for k in DASHES:
				var a := TAU * k / DASHES
				var box := BoxMesh.new()
				box.size = Vector3(0.3, 0.06, tube * 0.8)
				var dash := part(box, Vector3(cos(a), 0, sin(a)), colour, 0.9)
				dash.rotation = Vector3(0, PI / 2.0 - a, 0)
				root.add_child(dash)
		"big":
			root.add_child(part(torus(1.0 - tube, 1.0), Vector3.ZERO, colour, 0.9))
			root.add_child(part(torus(0.78 - tube * 1.2, 0.78 - tube * 0.2), Vector3.ZERO, colour, 0.9))
		"roll":
			root.add_child(part(torus(1.0 - tube, 1.0), Vector3.ZERO, colour, 0.9))
			root.add_child(part(cylinder(1.0 - tube, 0.01), Vector3.ZERO, Color(colour, 0.45), 1.0))
	return root


func add_sticks(hands: Array) -> void:
	for h: Node3D in hands:
		var stick := part(cylinder(0.013, DrumsSim.STICK_M), Vector3(0, 0, -DrumsSim.STICK_M / 2.0), Color(0.85, 0.75, 0.55))
		stick.rotation = Vector3(-PI / 2.0, 0, 0)
		h.add_child(stick)


func add_arrows(camera: Node3D) -> void:
	for side in [-1.0, 1.0]:
		var a := label(96, 0.0018)
		a.text = "◀" if side < 0.0 else "▶"
		a.outline_size = 18
		a.no_depth_test = true
		a.render_priority = 5
		a.position = Vector3(side * 0.4, -0.05, -0.7)
		a.visible = false
		camera.add_child(a)
		arrows[side] = a


func on_event(e: Dictionary) -> void:
	var id: String = e.get("drum", "")
	if not drums.has(id):
		return
	var d: Dictionary = world.drums[id]
	var at: Vector3 = d.centre + d.normal * 0.18
	match e.kind:
		"hit":
			var timing := BeatJudge.timing(e.offset)
			flashes[id] = [HIT_GLOW, FLASH_S * (0.5 + e.strength)]
			popup(at, "%s +%d" % [timing.to_upper(), e.points], TIMING_COLOUR[timing], 0.8 + 0.6 * e.strength)
			burst(id, world.notes[e.note].kind)
			if e.streak in MILESTONES:
				popup(world.stance + Vector3(0, -0.2, -1.0), "%d COMBO" % e.streak, KIND_COLOUR.big, 2.2, 1.5)
		"big":
			flashes[id] = [HIT_GLOW, FLASH_S * (0.5 + e.strength)]
			popup(at, "BOTH +%d" % e.points, KIND_COLOUR.big, 1.2)
			burst(id, "big")
		"roll":
			flashes[id] = [HIT_GLOW, FLASH_S * 0.6]
			popup(at, "%d" % e.count, KIND_COLOUR.roll, 0.7, 0.35)
		"wrong":
			flashes[id] = [HIT_GLOW, FLASH_S * 0.5]
			popup(at, "wrong part +%d" % e.points, Color(0.8, 0.8, 0.8), 0.9)
		"miss":
			flashes[id] = [MISS_GLOW, FLASH_S * 1.5]
			popup(at, "miss", MISS_GLOW, 1.1)
		"tap":
			popup(at, "soft", Color(0.8, 0.8, 0.8), 0.8)


# The song stopped: its floaters and bursts go now rather than hanging where they were.
func stop() -> void:
	for p in popups:
		p.label.queue_free()
	popups.clear()
	for b in bursts:
		b.node.queue_free()
	bursts.clear()
	flashes.clear()


func popup(at: Vector3, text: String, colour: Color, size: float, life := POPUP_S) -> void:
	var l := label(64, 0.0016 * size)
	l.text = text
	l.outline_size = 18
	l.modulate = colour
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.render_priority = 4
	l.position = at
	add_child(l)
	popups.append({"label": l, "from": at, "age": 0.0, "life": life})


func burst(id: String, kind: String) -> void:
	var b := cue_mesh(kind)
	b.position = Vector3(0, 0.03, 0)
	drums[id].add_child(b)
	bursts.append({"node": b, "age": 0.0, "r": float(world.drums[id].r)})


# pulse: 1 on the beat falling to 0 before the next; head: the camera's transform.
func sync(t: float, delta: float, pulse: float, head: Transform3D, playing: bool) -> void:
	sync_cues(t, head)
	for id: String in drums:
		var mat: StandardMaterial3D = drums[id].get_node("Skin").material_override
		var f: Array = flashes.get(id, [SKIN, 0.0])
		f[1] = maxf(f[1] - delta, 0.0)
		flashes[id] = f
		mat.emission_enabled = f[1] > 0.0
		mat.emission = f[0]
		mat.emission_energy_multiplier = f[1] / FLASH_S * 2.0
		# A miss darkens the skin to red as well, so it can't be taken for a hit's warm flash.
		mat.albedo_color = SKIN.lerp(MISS_SKIN, clampf(f[1] / FLASH_S, 0.0, 1.0)) if f[0] == MISS_GLOW else SKIN
	for p in popups:
		p.age += delta
		var k: float = p.age / p.life
		p.label.position = p.from + Vector3.UP * POPUP_RISE * k
		p.label.modulate.a = 1.0 - k * k
		if k >= 1.0:
			p.label.queue_free()
	popups = popups.filter(func(p: Dictionary) -> bool: return p.age < p.life)
	for b in bursts:
		b.age += delta
		b.node.scale = Vector3.ONE * b.r * (1.0 + b.age * 2.5)
		if b.age >= FLASH_S:
			b.node.queue_free()
	bursts = bursts.filter(func(b: Dictionary) -> bool: return b.age < FLASH_S)
	for l in lanterns:
		l.light.light_energy = 0.6 + 1.4 * pulse
		l.glow.material_override.emission_energy_multiplier = 1.5 + 3.0 * pulse
	combo_label.visible = playing and world.streak >= 2
	combo_label.text = "%d combo  x%d" % [world.streak, BeatJudge.combo_mult(world.streak)]
	combo_label.modulate = KIND_COLOUR.big if world.streak >= MILESTONES[0] else Color(1.0, 0.95, 0.85)
	if world.drums.has("mid"):
		combo_label.position = world.drums.mid.centre + Vector3(0, -0.32, 0.25)


func sync_cues(t: float, head: Transform3D) -> void:
	var live := {}
	var off_sight := {}
	var forward := -head.basis.z
	forward.y = 0.0
	for i in range(world.first, world.notes.size()):
		var n: Dictionary = world.notes[i]
		if n.t - APPROACH_S.turn > t:
			break
		var d: Dictionary = world.drums[n.drum]
		var lead: float = APPROACH_S[d.pose]
		if n.t - lead > t or (n.state != "open" and n.kind != "roll") or (n.kind == "roll" and t > n.end):
			continue
		live[i] = true
		if not cues.has(i):
			cues[i] = cue_mesh(n.kind)
			cues[i].position = Vector3(0, 0.03, 0)
			drums[n.drum].add_child(cues[i])
		var r: float = d.r + (float(DrumsSim.layout.rim) / 2.0 if n.kind == "rim" else 0.0)
		var k := clampf((n.t - t) / lead, 0.0, 1.0)
		cues[i].scale = Vector3.ONE * lerpf(1.0, START_SCALE[d.pose], k) * r
		if n.kind == "roll" and t >= n.t:
			cues[i].scale = Vector3.ONE * r * (1.0 + 0.06 * sin(t * 30.0))
		var to: Vector3 = d.centre - head.origin
		to.y = 0.0
		if forward.length() > 0.01 and to.length() > 0.01 and rad_to_deg(forward.angle_to(to)) > OUT_OF_SIGHT_DEG:
			var side := -signf(forward.cross(to).y)
			if not off_sight.has(side):
				off_sight[side] = n.kind
	for i: int in cues.keys():
		if not live.has(i):
			cues[i].queue_free()
			cues.erase(i)
	for side: float in arrows:
		arrows[side].visible = off_sight.has(side)
		if off_sight.has(side):
			arrows[side].modulate = KIND_COLOUR[off_sight[side]]
