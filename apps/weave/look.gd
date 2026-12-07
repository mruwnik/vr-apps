class_name WeaveLook
extends RefCounted
# Basalt at night: a gorge of hexagonal basalt columns under a moon, all cool slate, indigo and teal, so the one hot
# hue, ember (amber into orange-red), belongs to everything that can hurt you: bullets, enemy eyes, the hazard edges
# of bars and walls. Your own guns and shots are mint; wisps (targets that never fire) are pale lilac.

const BASALT := Color(0.09, 0.1, 0.16)
const BASALT_TOP := Color(0.17, 0.2, 0.29)
const SLATE := Color(0.26, 0.31, 0.42)
const SHADE := Color(0.05, 0.06, 0.14)
const MOON := Color(0.78, 0.85, 1.0)
const TEAL := Color(0.18, 0.75, 0.78)
const OBSIDIAN := Color(0.07, 0.07, 0.1)
const EMBER := Color(1.0, 0.45, 0.08)
const HOT := Color(1.0, 0.86, 0.5)
const MINT := Color(0.35, 1.0, 0.72)
const ICE := Color(0.45, 0.85, 1.0)
const LILAC := Color(0.78, 0.66, 1.0)
const CREAM := Color(0.95, 0.95, 1.0)

const SURFACE := preload("res://weave/basalt.gdshader")

static var cache := {}


# The one lit surface: faceted, two moonlight bands over a cool shadow side, a rim for silhouettes; `glow` adds light.
static func mat(albedo: Color, glow := Color.BLACK, energy := 0.0, rim := 0.35, rim_tint := Color.BLACK) -> ShaderMaterial:
	var key := [albedo, glow, energy, rim, rim_tint]
	if cache.has(key):
		return cache[key]
	var m := ShaderMaterial.new()
	m.shader = SURFACE
	m.set_shader_parameter("albedo", albedo)
	m.set_shader_parameter("glow", glow)
	m.set_shader_parameter("energy", energy)
	m.set_shader_parameter("rim", rim)
	m.set_shader_parameter("shade", SHADE)
	m.set_shader_parameter("rim_tint", rim_tint)
	cache[key] = m
	return m


# A material of its own, for glows the beat or a hit drives.
static func live(albedo: Color, glow: Color, energy: float, rim_tint := Color.BLACK) -> ShaderMaterial:
	return mat(albedo, glow, energy, 0.35, rim_tint).duplicate()


# Light that ignores the moon: colours above 1 bloom where glow is on.
static func unshaded(colour: Color, additive := false, hdr := 1.0) -> StandardMaterial3D:
	var key := [colour, additive, hdr]
	if cache.has(key):
		return cache[key]
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(colour.r * hdr, colour.g * hdr, colour.b * hdr, colour.a)
	m.disable_fog = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if additive or colour.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	if additive:
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	cache[key] = m
	return m


static func part(mesh: Mesh, material: Material, at := Vector3.ZERO, basis := Basis.IDENTITY) -> MeshInstance3D:
	var n := MeshInstance3D.new()
	n.mesh = mesh
	n.material_override = material
	n.transform = Transform3D(basis, at)
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return n


static func box(size: Vector3, material: Material, at := Vector3.ZERO, basis := Basis.IDENTITY) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	return part(mesh, material, at, basis)


# A prism of `sides` facets along Y, r_bottom at -h/2 and r_top at +h/2; six sides is a basalt column.
static func prism(sides: int, r_bottom: float, r_top: float, h: float) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.radial_segments = sides
	m.rings = 1
	m.bottom_radius = r_bottom
	m.top_radius = r_top
	m.height = h
	return m


static func gem(r: float, sides := 6, rings := 3) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = r
	m.height = 2.0 * r
	m.radial_segments = sides
	m.rings = rings
	return m
