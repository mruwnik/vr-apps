extends Node3D

# The base stations are literally called lighthouses, so show them as such: a lantern where
# SteamVR's lighthouse db says each one sits, and its two laser fans sweeping the room, slowed from the
# rotor's ~50 Hz to a pace an eye can follow.
const SWEEP_HZ := 0.25
const FAN_LENGTH := 5.0
const FAN_HALF_ANGLE := deg_to_rad(55.0)
const FAN_TILT := deg_to_rad(30.0)
const WARM := Color(1.0, 0.8, 0.4)

const RELOAD_EVERY := 1.0
const SWEEP_THICKNESS := 0.08

signal swept(target: Node3D)

var targets: Array[Node3D] = []
var fans: Array[Node3D] = []
var hits := {}

var rotors: Array[Node3D] = []
var loaded_at := 0
var since_check := 0.0
var shown: Array = []

func _ready() -> void:
	load_lighthouses()

# Station poses in stage space. A target_pose is quaternion x y z w then position, station to universe; the
# universe is the reference station's frame, so that one has the identity pose with no variance.
static func stations(bases: Array, universe_to_stage: Transform3D) -> Array:
	return bases.map(func(b: Dictionary) -> Dictionary:
		var v: Array = b.target_pose.pose
		var pose := Transform3D(Basis(Quaternion(v[0], v[1], v[2], v[3])), Vector3(v[4], v[5], v[6]))
		return {"serial": int(b.base_serial_number), "pose": universe_to_stage * pose,
				"reference": pose.is_equal_approx(Transform3D.IDENTITY) and b.target_pose.variance == 0})

static func current() -> Array:
	var db: Array = SteamVR.load_json(SteamVR.LIGHTHOUSE_DB).get("known_universes", [])
	var id: String = SteamVR.universe(SteamVR.load_json(SteamVR.CHAPERONE), SteamVR.known_universes()).get("universeID", "")
	for k in db:
		if k.id == id or id == "":
			return stations(k.base_stations, SteamVR.standing())
	return []

func load_lighthouses() -> void:
	loaded_at = FileAccess.get_modified_time(SteamVR.expand(SteamVR.LIGHTHOUSE_DB))
	shown = current()
	if shown.is_empty():
		push_warning("no lighthouse db")
	for s in shown:
		add_lighthouse(s)

func summary() -> String:
	return ", ".join(shown.map(func(s: Dictionary) -> String: return "%d%s" % [s.serial, " (reference)" if s.reference else ""]))

func _process(delta: float) -> void:
	for r in rotors:
		r.rotate_y(delta * TAU * SWEEP_HZ)
	for fan in fans:
		check_fan(fan)
	since_check += delta
	if since_check < RELOAD_EVERY:
		return
	since_check = 0.0
	# SteamVR's driver rewrites the db when it re-solves the base stations.
	if FileAccess.get_modified_time(SteamVR.expand(SteamVR.LIGHTHOUSE_DB)) == loaded_at:
		return
	for c in get_children():
		c.queue_free()
	rotors.clear()
	fans.clear()
	hits.clear()
	load_lighthouses()

# A target counts as swept on the frame it enters the fan's plane; the plane lingers for several frames.
func check_fan(fan: Node3D) -> void:
	var normal := fan.global_basis.x
	var forward := -fan.global_basis.z
	var now := {}
	for t in targets:
		var rel := t.global_position - fan.global_position
		if rel.length() >= FAN_LENGTH or rel.dot(forward) <= 0.0 or absf(rel.dot(normal)) >= SWEEP_THICKNESS:
			continue
		now[t] = true
		if not hits.get(fan, {}).has(t):
			swept.emit(t)
	hits[fan] = now

# A station looks along its -Z, its Y up.
func add_lighthouse(s: Dictionary) -> void:
	var station := Node3D.new()
	station.transform = s.pose
	add_child(station)

	var body := CylinderMesh.new()
	body.top_radius = 0.05
	body.bottom_radius = 0.08
	body.height = 0.35
	part(station, body, Vector3(0, -0.25, 0), Color(0.85, 0.85, 0.8))
	var roof := CylinderMesh.new()
	roof.top_radius = 0.0
	roof.bottom_radius = 0.09
	roof.height = 0.1
	part(station, roof, Vector3(0, 0.12, 0), Color(0.6, 0.2, 0.2))
	var lantern := SphereMesh.new()
	lantern.radius = 0.06
	lantern.height = 0.12
	part(station, lantern, Vector3.ZERO, WARM, true)

	var light := OmniLight3D.new()
	light.light_color = WARM
	light.light_energy = 1.5
	light.omni_range = 4.0
	station.add_child(light)

	var label := Label3D.new()
	label.text = "base station" + ("\n(reference)" if s.reference else "")
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.pixel_size = 0.002
	label.font_size = 32
	label.position = Vector3(0, -0.55, 0)
	station.add_child(label)

	var rotor := Node3D.new()
	station.add_child(rotor)
	rotors.append(rotor)
	for i in 2:
		var fan := MeshInstance3D.new()
		fan.mesh = fan_mesh()
		fan.material_override = fan_material()
		fan.basis = Basis(Vector3.UP, PI * i) * Basis(Vector3.FORWARD, FAN_TILT * (1 - 2 * i))
		rotor.add_child(fan)
		fans.append(fan)
		var spot := SpotLight3D.new()
		spot.spot_angle = 70.0
		spot.spot_range = 6.0
		spot.light_energy = 0.8
		spot.light_color = WARM
		fan.add_child(spot)

func part(parent: Node3D, m: Mesh, pos: Vector3, color: Color, glow := false) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.position = pos
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	if glow:
		mat.emission_enabled = true
		mat.emission = color
		mat.emission_energy_multiplier = 2.0
	mi.material_override = mat
	parent.add_child(mi)

# A thin wedge in the rotor's Y/-Z plane: a faint hint at the apex, fading quadratically to nothing at the rim.
func fan_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 12
	var mid := 0.35
	var rim := func(a: float, r: float, alpha: float) -> void:
		st.set_color(Color(WARM, alpha))
		st.add_vertex(r * Vector3(0, sin(a), -cos(a)))
	for i in n:
		var a0 := lerpf(-FAN_HALF_ANGLE, FAN_HALF_ANGLE, float(i) / n)
		var a1 := lerpf(-FAN_HALF_ANGLE, FAN_HALF_ANGLE, float(i + 1) / n)
		for v in [[0.0, 0.0, 0.007], [a0, mid * FAN_LENGTH, 0.007], [a1, mid * FAN_LENGTH, 0.007],
				[a0, mid * FAN_LENGTH, 0.007], [a0, FAN_LENGTH, 0.0], [a1, FAN_LENGTH, 0.0],
				[a0, mid * FAN_LENGTH, 0.007], [a1, FAN_LENGTH, 0.0], [a1, mid * FAN_LENGTH, 0.007]]:
			rim.call(v[0], v[1], v[2])
	return st.commit()

func fan_material() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.vertex_color_use_as_albedo = true
	return mat
