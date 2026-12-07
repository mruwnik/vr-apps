class_name SlashWorld
extends RefCounted

var notes: Array[Dictionary] = []
var bombs: Array[Dictionary] = []
var obstacles: Array[Dictionary] = []
var bpm := 120.0
var block_m := 3.0
var spd := 6.0
var wall_top := SlashSim.WALL_TOP
# z of the head plane the beat is timed to: blocks reach SlashSim.HIT_Z in front of it on the beat.
var stand_z := 0.0
# 0 is practice: nothing hurts and the game never ends.
var health_max := 10
var health := 10
var score := 0
var combo := 0
var max_combo := 0
var cuts := 0
var misses := 0
# Cuts by BeatJudge.timing (the cut's time against the block's), for the results board.
var timings := {"on": 0, "early": 0, "late": 0}
var over := false
var events: Array[Dictionary] = []
var next_note := 0
var next_bomb := 0
var next_obstacle := 0


func load_map(map: Dictionary, block_m_: float) -> void:
	bpm = map.bpm
	block_m = block_m_
	spd = SlashSim.speed(bpm, block_m)
	notes.assign(map.notes.map(func(n: Dictionary) -> Dictionary: return n.duplicate()))
	bombs.assign(map.bombs.map(func(n: Dictionary) -> Dictionary: return n.duplicate()))
	obstacles.assign(map.obstacles.map(func(n: Dictionary) -> Dictionary: return n.duplicate()))
	new_game()


func new_game() -> void:
	for item: Dictionary in notes + bombs + obstacles:
		item.done = false
		item.erase("slow")
	health = health_max
	score = 0
	combo = 0
	max_combo = 0
	cuts = 0
	misses = 0
	timings = {"on": 0, "early": 0, "late": 0}
	over = false
	next_note = 0
	next_bomb = 0
	next_obstacle = 0


# Stopped early: whatever is still on the track goes away without counting as missed.
func finish() -> void:
	for item: Dictionary in notes + bombs + obstacles:
		item.done = true


func depth(o: Dictionary) -> float:
	return maxf(SlashSim.SLAB_M, o.beats * block_m)


func note_center(n: Dictionary, now: float) -> Vector3:
	return Vector3(SlashSim.cell_x(n.col), SlashSim.ROW_Y[n.row], stand_z + SlashSim.note_z(n.t, now, spd))


func slab_front_z(o: Dictionary, now: float) -> float:
	return stand_z + SlashSim.slab_front_z(o.t, now, spd)


func step(now: float, dt: float, blades: Dictionary, head: Vector3) -> void:
	if over:
		return
	step_notes(now, dt, blades)
	step_bombs(now, dt, blades)
	step_obstacles(now, head)


# The blade's last-frame segment is moved into the block's frame: blocks travel toward the player.
func touch(m: Dictionary, center: Vector3, half: float, dt: float) -> float:
	var shift := Vector3(0.0, 0.0, spd * dt)
	return SlashSim.sweep(m.ring0 + shift, m.tip0 + shift, m.ring1, m.tip1, center, half)


func step_notes(now: float, dt: float, blades: Dictionary) -> void:
	while next_note < notes.size() and SlashSim.note_z(notes[next_note].t, now, spd) > SlashSim.PASSED_Z:
		var n := notes[next_note]
		next_note += 1
		if not n.done:
			n.done = true
			lose_note("miss", n, "too slow" if n.get("slow", false) else "miss")
	var i := next_note
	while i < notes.size() and SlashSim.note_z(notes[i].t, now, spd) >= -SlashSim.REACH_Z:
		var n := notes[i]
		i += 1
		if not n.done:
			slash(n, now, dt, blades)


func slash(n: Dictionary, now: float, dt: float, blades: Dictionary) -> void:
	for hand: String in blades:
		var m: Dictionary = blades[hand]
		var dist := touch(m, note_center(n, now), SlashSim.BOX_HALF, dt)
		if dist < 0.0:
			continue
		var verdict := SlashSim.judge(n, hand, m.vel, m.swing, dist)
		if verdict.kind == "none":
			n.slow = true
			continue
		n.done = true
		if verdict.kind == "bad":
			lose_note("bad", n, verdict.why)
			return
		cuts += 1
		timings[BeatJudge.timing(now - n.t)] += 1
		combo += 1
		max_combo = maxi(max_combo, combo)
		score += verdict.score
		events.append({"kind": "cut", "hand": hand, "score": verdict.score, "col": n.col, "row": n.row})
		return


# why: what the player is shown at the block ("wrong colour", "wrong way", "too slow", "miss").
func lose_note(kind: String, n: Dictionary, why: String) -> void:
	misses += 1
	combo = 0
	events.append({"kind": kind, "why": why, "col": n.col, "row": n.row})


func step_bombs(now: float, dt: float, blades: Dictionary) -> void:
	while next_bomb < bombs.size() and SlashSim.note_z(bombs[next_bomb].t, now, spd) > SlashSim.PASSED_Z:
		next_bomb += 1
	var i := next_bomb
	while i < bombs.size() and SlashSim.note_z(bombs[i].t, now, spd) >= -SlashSim.REACH_Z:
		var b := bombs[i]
		i += 1
		if b.done:
			continue
		for hand: String in blades:
			if touch(blades[hand], note_center(b, now), SlashSim.BOMB_HALF, dt) < 0.0:
				continue
			b.done = true
			hurt("bomb")
			break


func step_obstacles(now: float, head: Vector3) -> void:
	while next_obstacle < obstacles.size() and SlashSim.slab_front_z(obstacles[next_obstacle].t, now, spd) - depth(obstacles[next_obstacle]) > SlashSim.PASSED_Z:
		next_obstacle += 1
	var i := next_obstacle
	while i < obstacles.size() and SlashSim.slab_front_z(obstacles[i].t, now, spd) >= -SlashSim.REACH_Z:
		var o := obstacles[i]
		i += 1
		if not o.done and SlashSim.head_in_slab(o, now, spd, depth(o), wall_top, head - Vector3(0.0, 0.0, stand_z)):
			o.done = true
			hurt(o.kind)


func hurt(kind: String) -> void:
	combo = 0
	events.append({"kind": kind})
	if health_max == 0:
		return
	health -= 1
	over = health <= 0


# The song's numbers for the results board (Results.finish): a bad cut is a miss too.
func tally() -> Dictionary:
	return {"score": score, "timings": timings.duplicate(), "misses": misses, "max_combo": max_combo}


func state() -> Dictionary:
	return {"score": score, "combo": combo, "max_combo": max_combo, "health": health, "cuts": cuts, "misses": misses,
			"over": over, "notes": notes.size()}
