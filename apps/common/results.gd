class_name Results
extends Node3D
# The end-of-song board every rhythm game shares: what ended it, the song, the score against the best for its song and
# difficulty (Best), accuracy with the on/early/late/miss counts, max combo, and the kcal and time the workout layer
# saw. It hangs above the GameFlow prompt, so it follows the head with it, clear of the wands' hints and readout, and
# goes when play starts again or stops.

const GAP := 0.04

var game: GameFlow
var best_path: String
# The session's kcal so far: the workout layer's in an app.
var kcal: Callable
var kcal_at := 0.0
var label := Label3D.new()
var plate := HowToCard.plate()
var last := {}


func _init(p_game: GameFlow, p_best_path: String, p_kcal: Callable) -> void:
	game = p_game
	best_path = p_best_path
	kcal = p_kcal
	var m: StandardMaterial3D = plate.material_override
	m.no_depth_test = true
	m.disable_fog = true
	# Over the game's own no-depth markers (a target's ring) as well as its scenery.
	m.render_priority = 20
	label.position.z = 0.005
	label.no_depth_test = true
	label.render_priority = 21
	label.font_size = 48
	label.pixel_size = 0.0016
	label.outline_size = 8
	label.modulate = Color(1.0, 0.97, 0.88)
	add_child(plate)
	add_child(label)
	visible = false
	game.started.connect(begin)
	game.stopped.connect(hide)


# In an app's _ready after GameFlow.adopt; bests go to user://<app>_best.json.
static func adopt(app: App, flow: GameFlow) -> Results:
	var board := Results.new(flow, "user://%s_best.json" % app.scene_file_path.get_file().get_basename(),
			func() -> float: return app.workout.effort.kcal if app.workout else 0.0)
	flow.prompt.add_child(board)
	return board


func begin() -> void:
	kcal_at = kcal.call()
	hide()


# r: {headline, slug, song, difficulty, score, timings: {on, early, late}, misses, max_combo, seconds, [full_combo],
# [note: the app's own last line(s), such as advice]}.
# Shows the board, ends the game and returns r with accuracy, full_combo, best, new_best and kcal.
func finish(r: Dictionary) -> Dictionary:
	last = complete(r, best_path, maxf(kcal.call() - kcal_at, 0.0))
	label.text = text(last)
	game.finish("", "success" if last.new_best else "down")
	var below := (game.plate.mesh as QuadMesh).size.y / 2.0 + game.plate.position.y
	position.y = below + GAP + HowToCard.fit(plate, label).y / 2.0
	show()
	return last


static func complete(r: Dictionary, path: String, kcal_spent: float) -> Dictionary:
	var hits: int = r.timings.on + r.timings.early + r.timings.late
	var key := "%s:%s" % [r.slug, r.difficulty]
	var best := Best.of(path, key)
	var new_best := Best.offer(path, key, r.score)
	return r.merged({"accuracy": float(hits) / maxi(hits + r.misses, 1), "full_combo": r.misses == 0 and hits > 0,
			"best": maxi(best, r.score), "new_best": new_best, "kcal": kcal_spent})


static func text(r: Dictionary) -> String:
	var t: Dictionary = r.timings
	return "%s\n%s · %s\nscore %d   %s\naccuracy %d%%   max combo %d%s\non %d · early %d · late %d · miss %d\n%.1f kcal · %d:%02d" % [
		r.headline, r.song, r.difficulty, r.score, "NEW BEST" if r.new_best else "best %d" % r.best,
		roundi(r.accuracy * 100.0), r.max_combo, "   FULL COMBO" if r.full_combo else "",
		t.on, t.early, t.late, r.misses, r.kcal, int(r.seconds) / 60, int(r.seconds) % 60] + ("\n" + r.note if r.get("note", "") != "" else "")
