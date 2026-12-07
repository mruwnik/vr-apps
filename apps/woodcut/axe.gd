class_name WoodcutAxe
extends Node3D

# Hatchet in one fist, felling axe through two. The frame is -Z along the handle toward the head, +Y the plane
# the blade cuts in, the bit toward -X; the lead wand's roll through `grip` sets the plane.
signal struck(result: Dictionary)
signal calibrated(grip: Basis)

const JUMP_M := 0.5
const PERSIST_S := 0.3
const GLIDE_S := 0.1
const EURO_BETA := 10.0
# A swing lasts 0.2 s, so the speed estimate that opens the filter must follow within a frame or two.
const EURO_D_CUTOFF := 30.0
const HISTORY := 4
const PULSE_S := 0.08
const MIN_GAP_M := 0.05
const RELEASE_M := 0.05
# Uncalibrated, the wand is held like the axe's handle with the trigger side forward: the haft runs up the wand's
# handle (Controls.VIVE_GRIP's -Z) and the bit leads on the trigger side (its -Y), so the blade cuts in the plane of
# handle and swing.
const DEFAULT_GRIP := Controls.VIVE_GRIP.basis * Basis(Vector3.BACK, PI / 2.0)

var rig: Node3D
var sim: WoodcutSim
var pref := "auto"
var lead := "right"
var haptics := true
var grip := DEFAULT_GRIP
var calibrate_on_impact := false
var stuck := {}
var mode := "none"
var rear := ""
var filters := {"left": Filters.Settled.new(), "right": Filters.Settled.new()}
var history: Array[Vector3] = []
var frame := Basis.IDENTITY
var origin := Vector3.ZERO
var handle := Vector3.FORWARD
var vel := Vector3.ZERO


static func handle_m(m: String) -> float:
	return WoodcutSim.HANDLE_FELLING_M if m == "felling" else WoodcutSim.HANDLE_HATCHET_M


# The middle of the cutting edge in the axe frame; the edge runs along the handle from there.
static func bit_local(length: float) -> Vector3:
	return Vector3(-WoodcutSim.BIT_M, 0.0, -length)


func bit() -> Vector3:
	return origin + frame * bit_local(handle_m(mode))


static func hatchet_frame(wand: Basis, p_grip: Basis) -> Basis:
	return (wand * p_grip).orthonormalized()


static func felling_frame(p_handle: Vector3, wand: Basis, p_grip: Basis) -> Basis:
	return WoodcutSim.axe_basis(p_handle, (wand * p_grip).y)


func _init() -> void:
	for f: Filters.Settled in filters.values():
		f.euro.beta = EURO_BETA
		f.euro.d_cutoff = EURO_D_CUTOFF


func _ready() -> void:
	top_level = true


func hand_of(side: String) -> XRController3D:
	return rig.left if side == "left" else rig.right


func held(side: String) -> bool:
	return rig.tracking(hand_of(side)) and rig.pressed(hand_of(side), "trigger_click")


func choose_mode() -> String:
	var both: bool = held("left") and held("right")
	var one: bool = held("left") or held("right")
	if pref == "felling":
		return "felling" if both else "none"
	if pref == "hatchet":
		return "hatchet" if one else "none"
	return "felling" if both else ("hatchet" if one else "none")


func other(side: String) -> String:
	return "left" if side == "right" else "right"


func set_mode(m: String) -> void:
	mode = m
	rear = ""
	history.clear()
	for f: Filters.Settled in filters.values():
		f.started = false
	build()


func ring(side: String, delta: float) -> Vector3:
	return filters[side].update(hand_of(side).global_position, delta, JUMP_M, PERSIST_S, GLIDE_S)


func pose_hatchet(delta: float) -> Basis:
	var side := lead if held(lead) else other(lead)
	origin = ring(side, delta)
	var wand := hand_of(side).global_basis
	frame = hatchet_frame(wand, grip)
	handle = -frame.z
	return wand


func pose_felling(delta: float) -> Basis:
	var lead_ring := ring(lead, delta)
	var rear_ring := ring(other(lead), delta)
	var gap := lead_ring - rear_ring
	if gap.length() > MIN_GAP_M:
		handle = gap.normalized()
	var wand := hand_of(lead).global_basis
	frame = felling_frame(handle, wand, grip)
	origin = rear_ring
	return wand


func _physics_process(delta: float) -> void:
	var m := choose_mode()
	if m != mode:
		set_mode(m)
	if mode == "none":
		return
	var wand := pose_hatchet(delta) if mode == "hatchet" else pose_felling(delta)
	history.push_back(bit())
	if history.size() > HISTORY:
		history.pop_front()
	if history.size() < 2:
		return
	vel = WoodcutSim.fit_velocity(history, delta)
	if vel.length() < WoodcutSim.MIN_STRIKE_MPS:
		return
	var result := sim.strike(history[-2], history[-1], vel, handle, WoodcutSim.mass_of(mode), handle_m(mode))
	if result.is_empty():
		return
	stuck = {"at": result.edge_at, "into": result.into} if result.has("edge_at") else {}
	if calibrate_on_impact:
		calibrate_on_impact = false
		grip = WoodcutSim.calibrated_grip(wand, handle, vel)
		calibrated.emit(grip)
	if haptics:
		for side in (["left", "right"] if mode == "felling" else [lead if held(lead) else other(lead)]):
			rig.pulse(hand_of(side), 1.0, PULSE_S)
	struck.emit(result)


# After a bite the drawn axe stays in the cut, however far the hands follow through, until they pull it back out.
func _process(_delta: float) -> void:
	visible = mode != "none"
	if not visible:
		stuck = {}
		return
	var over: float = (bit() - stuck.at).dot(stuck.into) if not stuck.is_empty() else 0.0
	if over < -RELEASE_M:
		stuck = {}
	global_transform = Transform3D(frame, origin - (stuck.into * over if over > 0.0 else Vector3.ZERO))


func build() -> void:
	for c in get_children():
		c.queue_free()
	if mode != "none":
		add_child(WoodcutAxeLook.build(handle_m(mode)))
