class_name LullBody
extends RefCounted

# A body built from data (bodies/*.json): named points joined by capsule parts and stiffening braces. Alive it is
# posed kinematically (rest pose, gait swings, the arm aimed); dead it is a position-based ragdoll on the same points,
# stepped with the game clock. Severing a part gives its joint point a twin, so the part and everything beyond it
# come away. Nothing here knows what a human is.

const GRAVITY := Vector3(0, -9.8, 0)
const ITERATIONS := 12
const FRICTION := 10.0
const DAMPING := 0.4
const SHARE_OF_KICK := 0.3

var def: Dictionary
var index := {}
var rest := PackedVector3Array()
var pos := PackedVector3Array()
var vel := PackedVector3Array()
var radius := PackedFloat32Array()
var parts: Array[Dictionary] = []
var braces: Array = []
var links: Array[Dictionary] = []
var ragdoll := false
var posed := false


func _init(d: Dictionary) -> void:
	def = d
	for n in d.points:
		index[n] = rest.size()
		rest.append(LullGeom.vec3(d.points[n]))
	pos = rest.duplicate()
	vel.resize(rest.size())
	for p in d.parts:
		parts.append({"name": p.name, "a": index[p.a], "b": index[p.b], "r": p.r, "sever": p.get("sever", false), "cut": false})
	braces = d.get("braces", []).map(func(pair: Array) -> Array: return [index[pair[0]], index[pair[1]]])
	relink()


func relink() -> void:
	links.clear()
	for p in parts:
		links.append({"i": p.a, "j": p.b, "len": rest[p.a].distance_to(rest[p.b])})
	for pair in braces:
		links.append({"i": pair[0], "j": pair[1], "len": rest[pair[0]].distance_to(rest[pair[1]])})
	radius.resize(pos.size())
	radius.fill(0.02)
	for p in parts:
		radius[p.a] = maxf(radius[p.a], p.r)
		radius[p.b] = maxf(radius[p.b], p.r)


func part(name: String) -> int:
	return parts.find_custom(func(p: Dictionary) -> bool: return p.name == name)


func at(point: String) -> Vector3:
	return pos[index[point]]


func speed() -> float:
	return Array(vel).reduce(func(m: float, v: Vector3) -> float: return maxf(m, v.length()), 0.0)


# Points every severable part would carry away (the distal ends of their subtrees): braces may not use them.
static func severed_points(d: Dictionary) -> Dictionary:
	var out := {}
	var grow := true
	for p in d.get("parts", []):
		if p.get("sever", false):
			out[p.b] = true
	while grow:
		grow = false
		for p in d.get("parts", []):
			if out.has(p.a) and not out.has(p.b):
				out[p.b] = true
				grow = true
	return out


# Alive: the rest pose placed at `root` (feet at its origin, facing its -Z), limbs swung by the gait at `phase`
# (radians of the stride cycle) times `walking` (0 standing .. 1), the arm straightened toward `aim` if given.
func pose(root: Transform3D, phase: float, walking: float, aim: Variant, dt: float) -> void:
	var local := rest.duplicate()
	for s in def.gait.swings:
		var pivot: Vector3 = local[index[s.pivot]]
		var turn := Basis(Vector3.RIGHT, deg_to_rad(s.deg) * walking * sin(phase + deg_to_rad(s.get("phase", 0.0))))
		for n in s.points:
			local[index[n]] = pivot + turn * (local[index[n]] - pivot)
	var world := PackedVector3Array()
	for p in local:
		world.append(root * p)
	if aim != null:
		var chain: Array = [def.arm.pivot] + def.arm.points
		var dir: Vector3 = (aim - world[index[chain[0]]]).normalized()
		for k in range(1, chain.size()):
			world[index[chain[k]]] = world[index[chain[k - 1]]] + dir * rest[index[chain[k - 1]]].distance_to(rest[index[chain[k]]])
	for i in world.size():
		vel[i] = (world[i] - pos[i]) / dt if posed and dt > 0.0 else Vector3.ZERO
	pos = world
	posed = true


# Dead from here on: the hit part's points take `kick` (m/s), the rest a share of it.
func kill(hit_part: int, kick: Vector3) -> void:
	ragdoll = true
	for i in vel.size():
		vel[i] += kick * SHARE_OF_KICK
	for i in [parts[hit_part].a, parts[hit_part].b]:
		vel[i] += kick * (1.0 - SHARE_OF_KICK)


# Cuts `p` off at its joint; returns the parts that came away with it.
func sever(p: int) -> Array[int]:
	var joint: int = parts[p].a
	var twin := pos.size()
	pos.append(pos[joint])
	vel.append(vel[joint])
	rest.append(rest[joint])
	var away: Array[int] = [p]
	var points := {parts[p].b: true}
	var grow := true
	while grow:
		grow = false
		for i in parts.size():
			if i not in away and points.has(parts[i].a):
				away.append(i)
				points[parts[i].b] = true
				grow = true
	parts[p].a = twin
	parts[p].cut = true
	relink()
	return away


# `collide(point, radius) -> point` keeps a point out of the world (floor_only, or the level's obstacles too).
func step(dt: float, collide: Callable) -> void:
	if not ragdoll or dt <= 0.0:
		return
	var pred := PackedVector3Array()
	for i in pos.size():
		vel[i] += GRAVITY * dt
		pred.append(pos[i] + vel[i] * dt)
	var touched := PackedByteArray()
	touched.resize(pos.size())
	for k in ITERATIONS:
		for l in links:
			var d: Vector3 = pred[l.j] - pred[l.i]
			var n := d.length()
			if n < 1e-9:
				continue
			var fix: Vector3 = d * (0.5 * (n - l.len) / n)
			pred[l.i] += fix
			pred[l.j] -= fix
		for i in pred.size():
			var c: Vector3 = collide.call(pred[i], radius[i])
			if c != pred[i]:
				touched[i] = 1
				pred[i] = c
	var drag := exp(-DAMPING * dt)
	var grip := exp(-FRICTION * dt)
	for i in pos.size():
		var v := (pred[i] - pos[i]) / dt * drag
		if touched[i]:
			v *= grip
		vel[i] = v
		pos[i] = pred[i]


static func floor_only(p: Vector3, r: float) -> Vector3:
	return Vector3(p.x, maxf(p.y, r), p.z)
