extends Node

# Minimal HTTP server so the scene can be nudged from a phone/laptop.
# Apps add routes with route(path, handler, mime := ""):
#   handler(query: Dictionary) -> Variant; query values are Strings; handlers may await.
#   Dictionary/Array are sent as JSON. String and PackedByteArray are sent as-is with `mime`
#   (defaults: text/plain, application/octet-stream). null sends the rig state as JSON.
# An app panel (HTML fragment) set in `panel` replaces <!--APP--> in control.html.
const PAGE := "res://common/control.html"

@export var rig: Node3D

var port := int(OS.get_environment("VR_HTTP_PORT")) if OS.has_environment("VR_HTTP_PORT") else 8081
var panel := ""
var routes := {}
var server := TCPServer.new()
var pending: Array[StreamPeerTCP] = []
var stream: Stream

func _ready() -> void:
	var err := server.listen(port)
	if err != OK:
		push_error("http listen on %d failed: %s" % [port, err])
	route("/", func(_q: Dictionary) -> String: return page(), "text/html")
	route("/state", func(_q: Dictionary) -> Dictionary: return rig.state())
	route("/frame.jpg", func(_q: Dictionary) -> PackedByteArray: return await rig.frame(), "image/jpeg")
	route("/snap", snap, "image/jpeg")
	route("/eye", func(_q: Dictionary) -> PackedByteArray:
		var img: Image = await rig.eye()
		if img == null or img.is_empty():
			return PackedByteArray()
		img.convert(Image.FORMAT_RGBA8)
		return img.save_jpg_to_buffer(0.8), "image/jpeg")
	route("/trackers", func(_q: Dictionary) -> Dictionary: return rig.trackers())
	route("/jitter", func(q: Dictionary) -> Dictionary: return await rig.jitter(float(q.get("s", 1.0))))
	act("/bright", func(q: Dictionary) -> void: rig.set_brightness(float(q.get("v", 1))))
	act("/home", func(_q: Dictionary) -> void: rig.home())
	act("/recenter", func(_q: Dictionary) -> void: rig.on_home.call())
	route("/room", func(_q: Dictionary) -> Dictionary: return rig.room.merged({"path": Room.path(), "summary": Room.summary(rig.room)}))
	route("/quit", func(_q: Dictionary) -> Dictionary:
		rig.quit.call_deferred()
		return {"quitting": app_name()})
	route("/perf", func(_q: Dictionary) -> Dictionary: return perf())
	rig.puppet.add_routes(self)
	stream = Stream.new(rig)
	add_child(stream)

func route(path: String, handler: Callable, mime := "") -> void:
	routes[path] = {"handler": handler, "mime": mime}

# A route that changes the rig and answers with its new state.
func act(path: String, action: Callable) -> void:
	route(path, run_action.bind(action))

func run_action(q: Dictionary, action: Callable) -> Dictionary:
	action.call(q)
	return rig.state()

func app_name() -> String:
	return get_tree().current_scene.scene_file_path.get_file().get_basename()


func perf() -> Dictionary:
	var main := get_viewport().get_viewport_rid()
	var view: RID = rig.view.get_viewport_rid()
	for v in [main, view]:
		RenderingServer.viewport_set_measure_render_time(v, true)
	return {"fps": Engine.get_frames_per_second(), "main_gpu_ms": RenderingServer.viewport_get_measured_render_time_gpu(main),
			"main_cpu_ms": RenderingServer.viewport_get_measured_render_time_cpu(main),
			"view_gpu_ms": RenderingServer.viewport_get_measured_render_time_gpu(view), "stream_fps": stream.fps, "stream_clients": stream.clients.size()}


func snap(q: Dictionary) -> PackedByteArray:
	var cam: Vector3 = rig.camera.global_position
	var cam_yaw := rad_to_deg(rig.camera.global_basis.get_euler().y)
	# w, h: render at that size (e.g. 960x540 for an app's screenshot.jpg); clean=1: without the status label and the
	# chaperone grid.
	return await rig.snapshot(float(q.get("x", cam.x)), float(q.get("y", cam.y)), float(q.get("z", cam.z)),
			float(q.get("yaw", cam_yaw)), float(q.get("pitch", 0)), Vector2i(int(q.get("w", 0)), int(q.get("h", 0))),
			q.get("clean") == "1")

func page() -> String:
	var app := FileAccess.get_file_as_string(panel) if panel != "" else ""
	return FileAccess.get_file_as_string(PAGE).replace("<!--APP-->", app).replace("<title>vr</title>", "<title>%s</title>" % app_name())

func _process(_delta: float) -> void:
	while server.is_connection_available():
		pending.append(server.take_connection())
	for c in pending.duplicate():
		c.poll()
		if c.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			pending.erase(c)
			continue
		if c.get_available_bytes() == 0:
			continue
		var request: String = c.get_utf8_string(c.get_available_bytes())
		pending.erase(c)
		respond(c, request.get_slice("\n", 0).get_slice(" ", 1))

func respond(c: StreamPeerTCP, uri: String) -> void:
	if uri.get_slice("?", 0) == "/stream":
		stream.add(c)
		return
	var r: Dictionary = routes.get(uri.get_slice("?", 0), {})
	if r.is_empty():
		send(c, "404 Not Found", "text/plain", "not found".to_utf8_buffer())
		return
	var q := parse_query(uri.get_slice("?", 1) if "?" in uri else "")
	var out: Variant = await r.handler.call(q)
	match typeof(out):
		TYPE_NIL: send(c, "200 OK", "application/json", JSON.stringify(rig.state()).to_utf8_buffer())
		TYPE_DICTIONARY, TYPE_ARRAY: send(c, "200 OK", "application/json", JSON.stringify(out).to_utf8_buffer())
		TYPE_PACKED_BYTE_ARRAY: send(c, "200 OK", r.mime if r.mime else "application/octet-stream", out)
		_: send(c, "200 OK", r.mime if r.mime else "text/plain", str(out).to_utf8_buffer())

func parse_query(s: String) -> Dictionary:
	var d := {}
	for kv in s.split("&", false):
		d[kv.get_slice("=", 0).uri_decode()] = kv.get_slice("=", 1).uri_decode()
	return d

func send(c: StreamPeerTCP, status: String, mime: String, bytes: PackedByteArray) -> void:
	var head := "HTTP/1.1 %s\r\nContent-Type: %s\r\nContent-Length: %d\r\nConnection: close\r\nCache-Control: no-store\r\n\r\n"
	c.put_data((head % [status, mime, bytes.size()]).to_utf8_buffer())
	c.put_data(bytes)
	c.disconnect_from_host()
