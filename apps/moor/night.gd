extends Node3D

const STAR_COUNT := 1500
const STAR_RADIUS := 60.0
const PLANE := 40.0
const MAP_PX := 512
const BRUSH_PX := 10
const MIN_STEP := 0.05
const UPLOAD_EVERY := 0.2
const SAVE_EVERY := 10.0
const SAVE_PATH := "user://visited.png"
const SIGN_POS := Vector3(0, 1.9, -2)
const SIGN_CHECK_EVERY := 1.0
const FLOOR_SHADER := """
shader_type spatial;
uniform sampler2D visited : filter_linear, repeat_disable;
uniform vec3 heather : source_color = vec3(0.10, 0.08, 0.13);
void fragment() {
	float v = texture(visited, UV).r;
	ALBEDO = heather * (0.12 + 0.88 * v);
	EMISSION = heather * v * 0.6;
	ROUGHNESS = 0.95;
}
"""

@onready var camera: XRCamera3D = $"../Rig".camera
@onready var ground: MeshInstance3D = $"../Floor"

var image: Image
var texture: ImageTexture
var last_mark := Vector3(INF, 0, INF)
var dirty_upload := false
var dirty_save := false
var since_upload := 0.0
var since_save := 0.0
var sign_label: Label3D
var board: MeshInstance3D
var journal_path := ""
# "this week: 92 of 150 active min" (moor sets it from the workout log).
var week := ""
# The board shows the welcome unless the dev journal's "Current state" was asked for (moor's "board" setting).
var journal := false
var journal_mtime := 0
var since_sign := 0.0

func _ready() -> void:
	add_child(make_stars())
	load_ground()
	make_sign()

func load_ground() -> void:
	image = Image.load_from_file(SAVE_PATH) if FileAccess.file_exists(SAVE_PATH) else null
	if image == null or image.get_size() != Vector2i(MAP_PX, MAP_PX):
		image = Image.create(MAP_PX, MAP_PX, false, Image.FORMAT_R8)
	image.convert(Image.FORMAT_R8)
	texture = ImageTexture.create_from_image(image)
	var shader := Shader.new()
	shader.code = FLOOR_SHADER
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("visited", texture)
	ground.material_override = mat

func _process(delta: float) -> void:
	var p := camera.global_position
	if Vector2(p.x - last_mark.x, p.z - last_mark.z).length() > MIN_STEP:
		last_mark = p
		paint(p)
	since_upload += delta
	if dirty_upload and since_upload >= UPLOAD_EVERY:
		since_upload = 0.0
		dirty_upload = false
		texture.update(image)
	since_sign += delta
	if since_sign >= SIGN_CHECK_EVERY:
		since_sign = 0.0
		refresh_sign()
	since_save += delta
	if dirty_save and since_save >= SAVE_EVERY:
		save_ground()

func _exit_tree() -> void:
	if dirty_save:
		save_ground()

# An app switch ends the process without exiting the tree (rig.shut_down).
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and dirty_save:
		save_ground()

func save_ground() -> void:
	since_save = 0.0
	dirty_save = false
	image.save_png(SAVE_PATH)

func forget() -> void:
	image.fill(Color.BLACK)
	texture.update(image)
	last_mark = Vector3(INF, 0, INF)
	dirty_upload = false
	dirty_save = false
	DirAccess.remove_absolute(SAVE_PATH)

# PlaneMesh UV: u grows with +x, v grows with +z, both 0..1 across the plane.
func paint(world: Vector3) -> void:
	var cx := (world.x / PLANE + 0.5) * MAP_PX
	var cy := (world.z / PLANE + 0.5) * MAP_PX
	for y in range(maxi(0, floori(cy) - BRUSH_PX), mini(MAP_PX, ceili(cy) + BRUSH_PX + 1)):
		for x in range(maxi(0, floori(cx) - BRUSH_PX), mini(MAP_PX, ceili(cx) + BRUSH_PX + 1)):
			var v := 1.0 - Vector2(x + 0.5 - cx, y + 0.5 - cy).length() / BRUSH_PX
			if v <= image.get_pixel(x, y).r:
				continue
			image.set_pixel(x, y, Color(v, v, v))
			dirty_upload = true
			dirty_save = true

func make_stars() -> MultiMeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = 0.12
	mesh.height = 0.24
	mesh.radial_segments = 6
	mesh.rings = 3
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mesh.material = mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = STAR_COUNT
	for i in STAR_COUNT:
		var dir := Vector3(randfn(0, 1), randfn(0, 1), randfn(0, 1)).normalized()
		dir.y = absf(dir.y)
		mm.set_instance_transform(i, Transform3D(Basis(), dir * STAR_RADIUS))
		mm.set_instance_color(i, Color(1, 1, 1) * randf_range(0.3, 1.0))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mmi

func make_sign() -> void:
	journal_path = ProjectSettings.globalize_path("res://").path_join("../journal.md").simplify_path()
	sign_label = Label3D.new()
	sign_label.font_size = 40
	sign_label.pixel_size = 0.002
	sign_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	sign_label.width = 1000
	# Bright, with an outline: it is the first thing read, at night, at the headset's low brightness.
	sign_label.modulate = Color(1.0, 0.96, 0.88)
	sign_label.outline_size = 8
	sign_label.outline_modulate = Color(0.02, 0.02, 0.03)
	sign_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	sign_label.position = SIGN_POS
	add_child(sign_label)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.06, 0.05, 0.07)
	var box := BoxMesh.new()
	box.material = mat
	board = MeshInstance3D.new()
	board.mesh = box
	add_child(board)
	refresh_sign(true)

func refresh_sign(force := false) -> void:
	var mtime := FileAccess.get_modified_time(journal_path)
	if mtime == journal_mtime and not force:
		return
	journal_mtime = mtime
	var room: Dictionary = $"../Rig".room
	sign_label.text = current_state(FileAccess.get_file_as_string(journal_path)) if journal else welcome(room.is_empty(), week)
	# Label3D's aabb is local to the label and centred on its text block.
	var box := sign_label.get_aabb()
	board.mesh.size = Vector3(box.size.x + 0.2, box.size.y + 0.2, 0.01)
	board.position = SIGN_POS + box.get_center() - Vector3(0, 0, 0.02 + box.size.z / 2.0 + 0.005)

static func welcome(no_room: bool, week_text: String) -> String:
	return "\n".join([
		"Welcome to the moor.",
		"",
		"Menu button (above the trackpad): the apps and settings. Point at them, pull the trigger to choose.",
		"Hold menu for a second: recenter, the world lines up with where you stand.",
		"Workouts: menu > workout. A circuit plays several games in a row for you, with breaks; or pick one app.",
		"Most games start when you hold both triggers.",
	] + ([week_text[0].to_upper() + week_text.substr(1) + " (a vigorous minute counts as two)."] if week_text != "" else []) + [
		"",
		"Here: walk about, the ground remembers where you've been. A trigger changes your lantern's colour.",
	] + (["", "No room is set up yet: menu > apps > Room setup marks your floor and walls so the games fit your space."] if no_room else []))


func current_state(journal_text: String) -> String:
	var lines: PackedStringArray = []
	var inside := false
	for line in journal_text.split("\n"):
		if line.begins_with("## "):
			inside = line.strip_edges() == "## Current state"
			continue
		if inside and not line.strip_edges().is_empty():
			lines.append(line.trim_prefix("- "))
	return "\n".join(lines)
