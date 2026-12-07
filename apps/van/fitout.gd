class_name Fitout
extends Node3D

# The furniture, piece by piece, for trying out layouts: the CAD pieces from the glb plus the bed (bed.gd draws it,
# its arch boxes and shelves). Every piece can be switched off, sized, moved along the van and up. Overlaps and wall
# clashes are reported in the status, never prevented.

const FURNITURE := "res://van/assets/van_furniture.glb"
# Every glb mesh as its box (tools/van_boxes.py), for when the glb isn't there: the public export leaves it out.
const FURNITURE_BOXES := "res://van/assets/van_furniture_boxes.json"
# Slider groups: glb nodes that change size together. Grey water and fridge keep their size.
const PIECES := {
	"locker left": ["locker_left"], "locker right": ["locker_right"],
	"kitchen": ["kitchen"], "kitchen locker": ["kitchen_locker"],
	"cabinet left": ["cabinet_left"], "cabinet right": ["cabinet_right"], "cab shelf": ["cab_shelf"],
}
# Drawn by bed.gd instead.
const REPLACED := ["bed_platform", "bay_left_electrics", "bay_right_water", "pullout", "battery_box", "fresh_tank"]
# Hung over the bed, so their mount height counts from the bed top and moves with it.
const OVER_BED := ["locker left", "locker right"]
# Stores under the bed are inside its box on purpose.
const INSIDE := [["bed", "battery box"], ["bed", "water box"]]
# Faces closer than this count as touching, not overlapping.
const TOUCH := 0.005
# The body's figures are drawn or scaled to about 1-3 cm, so less than this against the shell is within the data.
const SHELL_SLACK := 0.015
const EDGE := 0.012
const HEIGHT_LIMITS := Vector2(0.05, 2.0)
const X_LIMITS := Vector2(-0.5, Vehicles.LONGEST)
const Y_LIMITS := Vector2(0.0, 2.0)
# Either side of the aisle in front of the bed; the pulled-out bed board rests on them. Drawn here, not from the CAD:
# a carcass notched around a wheel arch only where it overlaps one, one door on the aisle face, and a lid hinged at the
# wall so they open from the top.
const CORRIDOR := ["cabinet left", "cabinet right"]
const CORRIDOR_LENGTH := 0.66
const PANEL := 0.015
# The kitchen-side cabinet's CAD toilet layout instead of its single door.
const TOILET := "cabinet_left_toilet"
# The floor build-up the CAD was drawn on and mount heights were once measured under.
const FLOOR0 := 0.045
const FLOOR_REACH := 0.5

var van: Node3D
var bed: Bed
var floor_y: float
var profile: Array[Vector2]
var floor_length: float
var pieces := {}
# Lengths and depths while a handle is held, before they are saved.
var sizes := {}
var marks := Node3D.new()


func _init(p_van: Node3D, p_bed: Bed, p_floor: float, p_profile: Array[Vector2], p_floor_length: float) -> void:
	van = p_van
	bed = p_bed
	floor_y = p_floor
	profile = p_profile
	floor_length = p_floor_length
	var cad := read(floor_length)
	pieces = cad.pieces
	Materials.ply(cad.scene)
	add_child(cad.scene)
	add_child(marks)


# The glb's scene (without the pieces bed.gd draws) and its pieces: nodes, CAD bounds and anchor.
static func read(p_floor_length: float) -> Dictionary:
	var scene := furniture_scene()
	# OCCT adds a Z-up to Y-up rotation on the root, but build123d already wrote the meshes in the van's Y-up frame, in metres.
	var root: Node3D = scene.get_child(0)
	root.transform = Transform3D.IDENTITY
	var platform := group_bounds(root.get_node("bed_platform"))
	var out := {"bed": {"nodes": [], "bounds": platform, "anchor": anchor(platform, p_floor_length)}}
	for n in REPLACED:
		root.get_node(n).free()
	for name in PIECES:
		var nodes: Array = PIECES[name].map(func(n: String) -> Node3D: return root.get_node(n))
		var bounds: AABB = nodes.map(group_bounds).reduce(func(a: AABB, b: AABB) -> AABB: return a.merge(b))
		if name in CORRIDOR:
			redraw_cabinet(nodes[0], bounds)
		out[name] = {"nodes": nodes, "bounds": bounds, "anchor": anchor(bounds, p_floor_length), "outline": outline(nodes, root)}
	flaps(root.get_node("cab_shelf"))
	return {"scene": scene, "pieces": out}


static func furniture_scene() -> Node3D:
	if not FileAccess.file_exists(FURNITURE):
		var scene := Node3D.new()
		scene.add_child(box_node(JSON.parse_string(FileAccess.get_file_as_string(FURNITURE_BOXES))))
		return scene
	var doc := GLTFDocument.new()
	var gstate := GLTFState.new()
	doc.append_from_file(ProjectSettings.globalize_path(FURNITURE), gstate)
	return doc.generate_scene(gstate)


static func box_node(entry: Dictionary) -> Node3D:
	var node := Node3D.new()
	if entry.has("box"):
		var b: Array = entry.box
		var mesh := BoxMesh.new()
		mesh.size = Vector3(b[3], b[4], b[5])
		var m := MeshInstance3D.new()
		m.mesh = mesh
		m.position = Vector3(b[0], b[1], b[2]) + mesh.size / 2
		node = m
	node.name = entry.name
	for c: Dictionary in entry.get("children", []):
		node.add_child(box_node(c))
	return node


# The cab shelf's back panel faces the living space: it becomes two flaps hinged at the top, opening rearward.
static func flaps(group: Node3D) -> void:
	var back: MeshInstance3D = group.get_node("cab_shelf_back")
	var b := back.transform * back.get_aabb()
	back.free()
	for i in 2:
		var mesh := BoxMesh.new()
		mesh.size = Vector3(b.size.x, b.size.y, b.size.z / 2 - 0.002)
		var m := MeshInstance3D.new()
		m.name = "cab_shelf_flap_%d" % (i + 1)
		m.mesh = mesh
		m.position = b.get_center() + Vector3(0, 0, (i - 0.5) * b.size.z / 2)
		m.set_meta("room", Vector3.RIGHT)
		group.add_child(m)


# The CAD cabinet's parts give way to a door and a lid in its own frame (the piece's resize scales them like any
# CAD part); the carcass is drawn per placement, around whatever arch it stands on.
# The kitchen-side one keeps the CAD's toilet layout (pull-out, divider, small door) for show_layout to swap in.
static func redraw_cabinet(group: Node3D, b: AABB) -> void:
	var drawer := Node3D.new()
	drawer.name = group.name + "_toilet_drawer"
	drawer.set_meta("layout", "toilet")
	for c: Node3D in group.get_children():
		if "_toilet_" in c.name:
			group.remove_child(c)
			drawer.add_child(c)
		elif c.name.ends_with("_divider") or c.name.ends_with("_cupboard_door"):
			c.set_meta("layout", "toilet")
		else:
			c.free()
	if drawer.get_child_count() > 0:
		var box := group_bounds(drawer)
		drawer.set_meta("travel", box.size.z - 0.05)
		group.add_child(drawer)
	else:
		drawer.free()
	var aisle := b.position.z if b.get_center().z > 0 else b.end.z
	var out := -signf(b.get_center().z)
	var door := AABB(Vector3(b.position.x, b.position.y, minf(aisle, aisle + out * 0.012)), Vector3(b.size.x, b.size.y - PANEL, 0.012))
	var lid := AABB(Vector3(b.position.x, b.end.y - PANEL, b.position.z), Vector3(b.size.x, PANEL, b.size.z))
	for part in [[group.name + "_door", door], [group.name + "_lid", lid]]:
		var mesh := BoxMesh.new()
		mesh.size = part[1].size
		var m := MeshInstance3D.new()
		m.name = part[0]
		m.mesh = mesh
		m.position = part[1].get_center()
		if part[0].ends_with("_door"):
			m.set_meta("layout", "single")
		group.add_child(m)
	show_layout(group, false)
	var carcass_node := Node3D.new()
	carcass_node.name = "carcass"
	group.add_child(carcass_node)


static func show_layout(group: Node3D, toilet: bool) -> void:
	for c: Node3D in group.get_children():
		if c.has_meta("layout"):
			c.visible = (c.get_meta("layout") == "toilet") == toilet


# A cabinet's fixed panels in the van frame: ends, bottom and a shelf, cut back from the arch overlap and lined
# around it, so nothing stands inside the arch.
static func carcass(cab: AABB, arch: AABB, shelf := true) -> Array:
	var p := PANEL
	var panels := [
		AABB(cab.position, Vector3(p, cab.size.y - p, cab.size.z)),
		AABB(Vector3(cab.end.x - p, cab.position.y, cab.position.z), Vector3(p, cab.size.y - p, cab.size.z)),
		AABB(cab.position, Vector3(cab.size.x, p, cab.size.z)),
	]
	if shelf:
		panels.append(AABB(Vector3(cab.position.x, cab.position.y + cab.size.y / 2, cab.position.z), Vector3(cab.size.x, p, cab.size.z)))
	var notch := cab.intersection(arch)
	if not notch.has_volume():
		return panels
	var out := []
	for b: AABB in panels:
		out += subtract(b, notch)
	for axis in 3:
		for hi in [false, true]:
			var face: float = notch.end[axis] if hi else notch.position[axis]
			if absf(face - (cab.end[axis] if hi else cab.position[axis])) < 1e-6:
				continue
			var lining := notch
			lining.position[axis] = face if hi else face - p
			lining.size[axis] = p
			out.append(lining.intersection(cab))
	return out


# What's left of `a` with `cut` taken out, as up to six boxes.
static func subtract(a: AABB, cut: AABB) -> Array:
	var c := a.intersection(cut)
	if not c.has_volume():
		return [a]
	var out := []
	var rest := a
	for axis in 3:
		if c.position[axis] > rest.position[axis]:
			var lo := rest
			lo.size[axis] = c.position[axis] - rest.position[axis]
			out.append(lo)
		if c.end[axis] < rest.end[axis]:
			var hi := rest
			hi.position[axis] = c.end[axis]
			hi.size[axis] = rest.end[axis] - c.end[axis]
			out.append(hi)
		rest.position[axis] = c.position[axis]
		rest.size[axis] = c.size[axis]
	return out


static func key(piece: String, dimension: String) -> String:
	return "%s_%s" % [piece.replace(" ", "_"), dimension]


func schema() -> Array:
	return entries(pieces)


# Mount heights count from the floor top (what a tape measures in the van), or from the bed top for pieces over it.
static func entries(p_pieces: Dictionary) -> Array:
	var out: Array = []
	var bed_top: float = p_pieces.bed.bounds.end.y
	for name in p_pieces:
		var b: AABB = p_pieces[name].bounds
		var a: Vector3 = p_pieces[name].anchor
		var entry := func(dim: String, label: String, limits: Vector2, value: float) -> Dictionary:
			return {"key": key(name, dim), "group": name, "label": label, "type": "float", "min": limits.x, "max": limits.y, "default": value}
		out.append({"key": key(name, "on"), "group": name, "label": "fitted", "type": "bool", "default": true})
		out.append(entry.call("length", "along m", Handles.LENGTH_LIMITS, CORRIDOR_LENGTH if name in CORRIDOR else b.size.x))
		out.append(entry.call("depth", "across m" if a.z == 0 else "out from wall m", Handles.DEPTH_LIMITS, b.size.z))
		out.append(entry.call("x", "%s end x m" % ("rear" if a.x == b.end.x else "front"), X_LIMITS, corridor_x(p_pieces, name) if name in CORRIDOR else a.x))
		if name == "bed":
			continue
		if name == CORRIDOR[0]:
			out.append({"key": TOILET, "group": name, "label": "toilet pull-out, divider and small door (CAD layout)", "type": "bool", "default": false})
		out.append(entry.call("height", "tall m", HEIGHT_LIMITS, b.size.y))
		var over: bool = name in OVER_BED
		if over:
			out.append(entry.call("above_bed", "above bed top m", Y_LIMITS, b.position.y - bed_top))
		else:
			out.append(entry.call("above_floor", "above floor m", Y_LIMITS, maxf(0.0, b.position.y - FLOOR0)))
	return out


# Against the default bed's front, a rear-anchored cabinet ending there and a front-anchored one starting a cabinet
# length ahead of it.
static func corridor_x(p_pieces: Dictionary, name: String) -> float:
	var bed: Dictionary = p_pieces.bed
	var x0: float = bed.anchor.x - bed.bounds.size.x
	var p: Dictionary = p_pieces[name]
	return x0 if p.anchor.x == p.bounds.end.x else x0 - CORRIDOR_LENGTH


# Pieces stretch from the van end and the wall they are fixed to; one that spans the centreline stretches about it.
static func anchor(b: AABB, p_floor_length: float) -> Vector3:
	var x := b.end.x if b.get_center().x > p_floor_length / 2 else b.position.x
	var z := 0.0
	if b.end.z < 0:
		z = b.position.z
	elif b.position.z > 0:
		z = b.end.z
	return Vector3(x, 0, z)


# The convex (z, y) outline of every mesh vertex under `nodes`, in `root`'s frame: the piece seen from the front.
static func outline(nodes: Array, root: Node3D) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for n: Node3D in nodes:
		for m: MeshInstance3D in n.find_children("*", "MeshInstance3D", true, false) + ([n] if n is MeshInstance3D else []):
			var t := m.transform
			var up := m.get_parent()
			while up != root and up is Node3D:
				t = (up as Node3D).transform * t
				up = up.get_parent()
			for s in m.mesh.get_surface_count():
				for v: Vector3 in m.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]:
					var w := t * v
					pts.append(Vector2(w.z, w.y))
	return Geometry2D.convex_hull(pts)


static func group_bounds(group: Node3D) -> AABB:
	var meshes := group.find_children("*", "MeshInstance3D", true, false)
	return meshes.map(func(m: MeshInstance3D) -> AABB: return m.transform * m.get_aabb()).reduce(func(a: AABB, b: AABB) -> AABB: return a.merge(b))


# Maps a piece's CAD bounds `b` so its anchored end sits at x, its bottom at `bottom`, scaled to the given size; the
# wall face (or the centreline) stays put.
static func place(b: AABB, a: Vector3, length: float, depth: float, height: float, x: float, bottom: float) -> Transform3D:
	var k := Vector3(length / b.size.x, height / b.size.y, depth / b.size.z)
	var pivot := Vector3(a.x, b.position.y, a.z)
	return Transform3D(Basis.from_scale(k), pivot - pivot * k + Vector3(x - a.x, bottom - b.position.y, 0))


func on(name: String) -> bool:
	return van.settings.values.get(key(name, "on"), true)


func size_of(name: String) -> Dictionary:
	var v: Dictionary = van.settings.values
	var s: Dictionary = sizes.get(name, {})
	return {"length": s.get("length", v[key(name, "length")]), "depth": s.get("depth", v[key(name, "depth")])}


func transform_of(name: String) -> Transform3D:
	var s := size_of(name)
	return placement(pieces[name], name, van.settings.values, s.length, s.depth, floor_y)


static func placement(p: Dictionary, name: String, v: Dictionary, length: float, depth: float, p_floor: float) -> Transform3D:
	var bed_top: float = p_floor + v.bed_height
	if name == "bed":
		return place(p.bounds, p.anchor, length, depth, v.bed_height, v.bed_x, p_floor)
	var bottom: float = bed_top + v[key(name, "above_bed")] if name in OVER_BED else p_floor + v[key(name, "above_floor")]
	if name in CORRIDOR and v.get("corridor_follow", false):
		return place(p.bounds, p.anchor, length, depth, Bed.layout(v, v.bed_x, p_floor).board_y - p_floor, v[key(name, "x")], p_floor)
	return place(p.bounds, p.anchor, length, depth, v[key(name, "height")], v[key(name, "x")], bottom)


func apply() -> void:
	for name in pieces:
		update(name)


func update(name: String) -> void:
	if name == "bed":
		var s := size_of(name)
		bed.rebuild(s.length, s.depth)
		return
	var t := transform_of(name)
	for n: Node3D in pieces[name].nodes:
		n.transform = t
		n.visible = on(name)
	if name in CORRIDOR:
		var toilet: bool = van.settings.values.get(TOILET, false) and name == CORRIDOR[0]
		show_layout(pieces[name].nodes[0], toilet)
		build_carcass(pieces[name].nodes[0].get_node("carcass"), t * pieces[name].bounds, t, not toilet)


func build_carcass(node: Node3D, cab: AABB, t: Transform3D, shelf: bool) -> void:
	for c in node.get_children():
		c.free()
	var arch: AABB = bed.arch_obstacles().reduce(func(a: AABB, b: AABB) -> AABB: return b if cab.intersects(b) else a, AABB())
	for b: AABB in carcass(cab, arch, shelf):
		var local := t.affine_inverse() * b
		var mesh := BoxMesh.new()
		mesh.size = local.size
		var m := MeshInstance3D.new()
		m.mesh = mesh
		m.position = local.get_center()
		node.add_child(m)
	Materials.ply(node)


func resize(name: String, length: float, depth: float) -> void:
	sizes[name] = {"length": length, "depth": depth}
	update(name)


func save_settings() -> void:
	var flat := {}
	for name in sizes:
		flat[key(name, "length")] = sizes[name].length
		flat[key(name, "depth")] = sizes[name].depth
	sizes.clear()
	van.settings.change(flat)


# Every switched-on piece, name -> bounds in the van frame.
func boxes() -> Dictionary:
	var out := {}
	for name in PIECES:
		if on(name):
			out[name] = transform_of(name) * pieces[name].bounds
	return out.merged(bed.boxes)


# Saved settings from when mount heights were one `_y` key: over-bed pieces and shelves counted from the bed top,
# everything else from the steel floor FLOOR0 below the floor top.
static func migrate(raw: Dictionary) -> Dictionary:
	var out := {}
	for k: String in raw:
		if not k.ends_with("_y"):
			out[k] = raw[k]
			continue
		var piece := k.trim_suffix("_y")
		if piece.replace("_", " ") in OVER_BED or piece.begins_with("shelf_"):
			out[piece + "_above_bed"] = raw[k]
		else:
			out[piece + "_above_floor"] = maxf(0.0, float(raw[k]) - FLOOR0)
	return out


static func migrate_file(path: String) -> void:
	var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	if not raw is Dictionary or not raw.keys().any(func(k: String) -> bool: return k.ends_with("_y")):
		return
	FileAccess.open(path, FileAccess.WRITE).store_string(JSON.stringify(migrate(raw)))


# What a dog on the floor walks around: switched-on pieces reaching below FLOOR_REACH, and the wheel arches.
func floor_obstacles() -> Array[AABB]:
	var out: Array[AABB] = []
	out.assign(boxes().values().filter(func(b: AABB) -> bool: return b.position.y < floor_y + FLOOR_REACH) + bed.arch_obstacles())
	return out


# The cargo floor from the B-pillar line to the rear sill; the cab is left out.
func walkable_floor() -> Dictionary:
	return {"x0": 0.0, "x1": floor_length, "half": Bed.half_width(profile, floor_y + 0.1), "y": floor_y}


# Pairs that overlap by more than touching, with how far the shallower axis goes in.
static func overlaps(b: Dictionary, ignore: Array) -> Array:
	var out := []
	var names := b.keys()
	for i in names.size():
		for j in range(i + 1, names.size()):
			if ignore.has([names[i], names[j]]) or ignore.has([names[j], names[i]]):
				continue
			var cut: AABB = b[names[i]].intersection(b[names[j]])
			var depth := minf(cut.size.x, minf(cut.size.y, cut.size.z))
			if depth > TOUCH:
				out.append("%s / %s %.2f m" % [names[i], names[j], depth])
	return out


# Pieces through the side walls or roof (from the cross-section), out past the rear sill, or into a wheel arch (the
# bed spans them and the corridor cabinets are notched around them). A piece in the wall or roof is as deep in as
# the shallower way out, sideways or down, so a corner in the rounded roof shoulder isn't measured across it.
static func wall_clashes(b: Dictionary, p_profile: Array[Vector2], rear: float, arches: Array = [], outlines: Dictionary = {}) -> Array:
	var out := []
	var roof: float = p_profile[-1].x
	for name in b:
		var box: AABB = b[name]
		for arch: AABB in arches:
			var cut := box.intersection(arch)
			var depth := minf(cut.size.x, minf(cut.size.y, cut.size.z))
			if depth > SHELL_SLACK and not name in ["bed"] + CORRIDOR:
				out.append("%s %.2f m into the wheel arch" % [name, depth])
		var corners := PackedVector2Array([Vector2(box.position.z, box.position.y), Vector2(box.end.z, box.position.y),
				Vector2(box.position.z, box.end.y), Vector2(box.end.z, box.end.y)])
		var worst := Vector2(-INF, -INF)
		for c: Vector2 in outlines.get(name, corners):
			var sideways := INF if c.y >= roof else absf(c.x) - Bed.half_width(p_profile, c.y)
			var down := c.y - Bed.roof_at(p_profile, absf(c.x))
			if minf(sideways, down) > minf(worst.x, worst.y):
				worst = Vector2(sideways, down)
		var deep := minf(worst.x, worst.y)
		if deep > SHELL_SLACK:
			out.append("%s %.2f m %s" % [name, deep, "into the roof" if worst.y < worst.x else "through the wall"])
		if box.end.x - rear > SHELL_SLACK:
			out.append("%s %.2f m out of the rear doors" % [name, box.end.x - rear])
	return out


# Where each switched-on CAD piece's (z, y) outline is now; pieces without one are checked by their box.
func outlines() -> Dictionary:
	var out := {}
	for name in PIECES:
		if on(name):
			var t := transform_of(name)
			out[name] = PackedVector2Array(Array(pieces[name].outline).map(func(p: Vector2) -> Vector2:
				var w := t * Vector3(0, p.y, p.x)
				return Vector2(w.z, w.y)))
	return out


func clashes() -> Array:
	var b := boxes()
	return overlaps(b, INSIDE) + wall_clashes(b, profile, floor_length, bed.arch_obstacles(), outlines())


# The pieces each clash line names: the longest name that starts it, or either side of " / ".
static func clashing(lines: Array, names: Array) -> Array:
	var hit := {}
	for line: String in lines:
		for part in line.split(" / "):
			var best := ""
			for n: String in names:
				if (part == n or part.begins_with(n + " ")) and n.length() > best.length():
					best = n
			if best:
				hit[best] = true
	return names.filter(func(n: String) -> bool: return hit.has(n))


# Red edges round each named piece's box, so a clash shows where it is.
func mark(names: Array) -> void:
	for c in marks.get_children():
		c.queue_free()
	var b := boxes()
	for name in names:
		var box: AABB = b[name]
		for axis in 3:
			for i in 4:
				var size := Vector3.ONE * EDGE
				size[axis] = box.size[axis]
				var at := box.position
				at[axis] += box.size[axis] / 2
				at[(axis + 1) % 3] += box.size[(axis + 1) % 3] * (i % 2)
				at[(axis + 2) % 3] += box.size[(axis + 2) % 3] * (i / 2)
				var m := MeshInstance3D.new()
				var mesh := BoxMesh.new()
				mesh.size = size
				m.mesh = mesh
				m.material_override = Materials.clash()
				m.position = at
				marks.add_child(m)


func status() -> Dictionary:
	var clashes := clashes()
	var b := boxes()
	var out := {"clashes": "; ".join(clashes) if clashes else "none"}
	var blocked := CORRIDOR.filter(func(n: String) -> bool: return lid_open(n) and b.has(n) and b.has("board") and b[n].position.x < b.board.end.x and b[n].end.x > b.board.position.x)
	if not blocked.is_empty():
		out.lids = "%s lid opens into the pulled-out board" % " and ".join(blocked)
	return out


func lid_open(name: String) -> bool:
	var lid := "%s_lid" % PIECES[name][0]
	return van.doors.list.any(func(d: Dictionary) -> bool: return d.mesh.name == lid and d.angle > 0.05)
