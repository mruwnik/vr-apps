class_name BeatshotLook
extends RefCounted
# Mesa: a sunlit toy desert. Warm sand and terracotta for the world, turquoise and gold for the player's two guns,
# indigo bodies with magenta for everything that wants you dead (enemies, their bolts, their telegraphs), so danger
# is one hue the world never uses.

const SAND := Color(0.93, 0.62, 0.36)
const CLAY := Color(0.78, 0.3, 0.18)
const ROCK := Color(0.62, 0.27, 0.22)
const CREAM := Color(1.0, 0.93, 0.8)
const SHADE := Color(0.36, 0.24, 0.5)
const TEAL := Color(0.1, 0.85, 0.8)
const GOLD := Color(1.0, 0.72, 0.15)
const INDIGO := Color(0.17, 0.16, 0.42)
const MAGENTA := Color(1.0, 0.14, 0.55)
const STEEL := Color(0.22, 0.22, 0.28)
const SUN := Color(1.0, 0.9, 0.62)

const CHUNKY := preload("res://beatshot/chunky.gdshader")

static var cache := {}


# rim_colour defaults to the albedo; a dark body needs a light one to read.
static func mat(albedo: Color, glow := Color.BLACK, energy := 0.0, rim := 0.25, rim_colour := Color.TRANSPARENT) -> ShaderMaterial:
	var key := [albedo, glow, energy, rim, rim_colour]
	if cache.has(key):
		return cache[key]
	var m := ShaderMaterial.new()
	m.shader = CHUNKY
	m.set_shader_parameter("albedo", albedo)
	m.set_shader_parameter("glow", glow)
	m.set_shader_parameter("energy", energy)
	m.set_shader_parameter("rim", rim)
	m.set_shader_parameter("rim_color", albedo if rim_colour.a == 0.0 else rim_colour)
	m.set_shader_parameter("shade", SHADE)
	cache[key] = m
	return m


# A material of its own, for things whose glow the beat drives.
static func live(albedo: Color, glow: Color, energy: float) -> ShaderMaterial:
	var m: ShaderMaterial = mat(albedo, glow, energy).duplicate()
	return m


static func unshaded(colour: Color, additive := false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = colour
	m.disable_fog = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if additive or colour.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	if additive:
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	return m


static func part(mesh: Mesh, material: Material, at := Vector3.ZERO, basis := Basis.IDENTITY) -> MeshInstance3D:
	var n := MeshInstance3D.new()
	n.mesh = mesh
	n.material_override = material
	n.transform = Transform3D(basis, at)
	return n


static func box(size: Vector3, material: Material, at := Vector3.ZERO, basis := Basis.IDENTITY) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	return part(mesh, material, at, basis)


# A prism of `sides` facets along Y, `r_top` at +h/2 and `r_bottom` at -h/2 (0 for a point).
static func prism(sides: int, r_bottom: float, r_top: float, h: float) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.radial_segments = sides
	m.rings = 1
	m.bottom_radius = r_bottom
	m.top_radius = r_top
	m.height = h
	return m


# A faceted ball: `sides` around, `rings` from pole to pole.
static func gem(r: float, sides := 6, rings := 3) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = r
	m.height = 2.0 * r
	m.radial_segments = sides
	m.rings = rings
	return m
