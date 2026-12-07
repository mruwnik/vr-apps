class_name Grabbers
extends RefCounted

# One trigger, two modes: in "edit" a grab resizes (the knobs), in "use" it works the van (doors, the bed board).
# Each grab goes to the first grabber of the current mode that takes it; its release goes back to that one.
# A grabber has grab(side) -> bool and release(side).

const MODES := ["use", "edit"]

var mode := "use"
var by_mode := {}
var holding := {}


func add(m: String, grabber: Object) -> void:
	by_mode.get_or_add(m, []).append(grabber)


func on_grab(side: String, closed: bool) -> void:
	if not closed:
		if holding.has(side):
			holding[side].release(side)
			holding.erase(side)
		return
	for g: Object in by_mode.get(mode, []):
		if g.grab(side):
			holding[side] = g
			return


# A rebuilt grabber takes the old one's place, including any grab it was holding.
func swap(old: Object, new: Object) -> void:
	for m in by_mode:
		by_mode[m] = by_mode[m].map(func(g: Object) -> Object: return new if g == old else g)
	for side in holding:
		if holding[side] == old:
			holding[side] = new
