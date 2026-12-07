class_name RifleAction
extends RefCounted
# The magazine and chamber. Bolt: every shot leaves a spent case until the bolt is worked (open past OPEN, closed
# under SHUT), which ejects it and feeds the next round. Semi: the action cycles itself.

const CAPACITY := {"bolt": 5, "semi": 10}
const OPEN := 0.9
const SHUT := 0.1

var kind := "bolt"
var mag := 0
var chambered := false
var bolt := 0.0
var opened := false
# A fired case still in the chamber (bolt action): a refill leaves it for the bolt to clear.
var spent := false
# What the last work() did, for the view and haptics: "", "eject", "feed".
var did := ""


func _init(p_kind := "bolt") -> void:
	kind = p_kind
	refill()


func capacity() -> int:
	return CAPACITY[kind]


func refill() -> void:
	mag = capacity()
	if not chambered and not spent and bolt < SHUT:
		feed()


func feed() -> void:
	if mag > 0:
		mag -= 1
		chambered = true


func ready() -> bool:
	return chambered and bolt < SHUT


func fire() -> bool:
	if not ready():
		return false
	chambered = false
	spent = kind == "bolt"
	if kind == "semi":
		feed()
	return true


# The bolt's travel, 0 shut to 1 fully back.
func work(at: float) -> void:
	did = ""
	bolt = clampf(at, 0.0, 1.0)
	if bolt > OPEN and not opened:
		opened = true
		chambered = false
		spent = false
		did = "eject"
	elif bolt < SHUT and opened:
		opened = false
		feed()
		did = "feed" if chambered else ""


func rounds() -> int:
	return mag + (1 if chambered else 0)
