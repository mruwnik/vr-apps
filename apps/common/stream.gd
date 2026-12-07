class_name Stream
extends Node

# MJPEG (multipart/x-mixed-replace) of the spectator view. The spectator renders only while someone watches, at HZ,
# and its pixels come back through an async readback and are encoded on a worker, so the headset's frame never waits
# on the GPU or the encoder. A client too slow for a frame skips it rather than queueing.

const HZ := 24.0
const BOUNDARY := "frame"

var rig: Node3D
var clients: Array[Dictionary] = []
# Readback and encoding take a few frames, so up to MAX_IN_FLIGHT frames overlap; `shown` drops one that overtook.
const MAX_IN_FLIGHT := 3
var in_flight := 0
var taken := 0
var shown := 0
var since := 0.0
var delivered := 0
var fps := 0.0
var window := 0.0


func _init(p_rig: Node3D) -> void:
	rig = p_rig


func add(peer: StreamPeerTCP) -> void:
	peer.put_data(("HTTP/1.1 200 OK\r\nContent-Type: multipart/x-mixed-replace; boundary=%s\r\n" % BOUNDARY
			+ "Cache-Control: no-store\r\nConnection: close\r\n\r\n").to_utf8_buffer())
	clients.append({"peer": peer, "out": PackedByteArray()})


func _process(delta: float) -> void:
	clients = clients.filter(flush)
	window += delta
	if window >= 1.0:
		fps = delivered / window
		delivered = 0
		window = 0.0
	since += delta
	if clients.is_empty() or in_flight >= MAX_IN_FLIGHT or since < 1.0 / HZ:
		return
	# Carrying the remainder keeps the average rate at HZ whatever the frame rate.
	since = minf(since - 1.0 / HZ, 1.0 / HZ)
	in_flight += 1
	taken += 1
	var n := taken
	rig.aim_spectator()
	rig.view.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var tex := RenderingServer.texture_get_rd_texture(rig.view.get_texture().get_rid())
	var size: Vector2i = rig.view.size
	var err := RenderingServer.get_rendering_device().texture_get_data_async(tex, 0, func(data: PackedByteArray) -> void:
		WorkerThreadPool.add_task(encode.bind(data, size, n)))
	if err != OK:
		in_flight -= 1


func encode(data: PackedByteArray, size: Vector2i, n: int) -> void:
	var img := Image.create_from_data(size.x, size.y, false, Image.FORMAT_RGBA8, data)
	img.convert(Image.FORMAT_RGB8)
	deliver.call_deferred(img.save_jpg_to_buffer(0.7), n)


func deliver(jpeg: PackedByteArray, n: int) -> void:
	in_flight -= 1
	if n < shown:
		return
	shown = n
	delivered += 1
	var part := ("--%s\r\nContent-Type: image/jpeg\r\nContent-Length: %d\r\n\r\n" % [BOUNDARY, jpeg.size()]).to_utf8_buffer()
	part.append_array(jpeg)
	part.append_array("\r\n".to_utf8_buffer())
	for c in clients:
		if c.out.is_empty():
			c.out = part


# Sends what the socket takes now; false drops the client.
func flush(c: Dictionary) -> bool:
	var peer: StreamPeerTCP = c.peer
	peer.poll()
	if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		return false
	if c.out.is_empty():
		return true
	var sent: Array = peer.put_partial_data(c.out)
	if sent[0] != OK:
		return false
	c.out = c.out.slice(sent[1])
	return true
