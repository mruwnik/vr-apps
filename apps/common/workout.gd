class_name Workout
extends Node

# Every app's workout layer (App.declare adds it): estimates effort from the head and wands (effort.gd), shows the
# zone and session kcal on the left wand, logs the session to user://workouts.jsonl when the app ends (shared by every
# app; tools/hub.py's /workouts reads it), shows the hub's circuit runner's "next:" and break countdown, and builds the
# HUD's workout tab (circuits, this week against the goal, body weight).
# Apps can report better than motion can: count(kind) (a punch, a stroke) and met_hint(met) (their own estimate).

const LOG := "user://workouts.jsonl"
# A running session, rewritten every CHECKPOINT seconds; an app that died without logging is logged by the next one.
const CURRENT := "user://workout_current.json"
const CHECKPOINT := 10.0
# Sessions with less movement than this (seconds out of idle) aren't logged: launches, tests, menus. A circuit's steps
# are logged whatever their length (split).
const MIN_MOVING := 30.0
const HINT_FRESH := 2.0
const HR_FRESH := 5.0
# The circuit banner shows this close to a step's end, and goes when the hub stops pushing for STALE seconds.
const WARN := 30.0
const STALE := 10.0
# The end of a circuit shows this long.
const DONE_SHOW := 30.0
const CIRCUITS := "res://common/circuits/"
const READOUT := "workout_readout"
# Guideline activity: 150 moderate-or-vigorous minutes a week (2018 Physical Activity Guidelines for Americans).
const GOAL := 150
const ZONE_COLOURS := {"idle": Color(0.75, 0.75, 0.75), "light": Color(0.55, 0.8, 1.0), "moderate": Color(1.0, 0.82, 0.35),
		"vigorous": Color(1.0, 0.45, 0.3)}

var app: Node
var rig: Node3D
var effort := Effort.new()
var start := Time.get_datetime_string_from_system()
var started := Time.get_ticks_msec() / 1000.0
var clock := 0.0
var since_sample := 0.0
var since_checkpoint := 0.0
var counts := {}
var hint := 0.0
var hint_at := -INF
var hr := {"bpm": 0, "at": -INF, "sum": 0.0, "n": 0, "peak": 0}
var circuit := {}
var circuit_at := -INF
var circuit_name := ""
var circuit_run := ""
var logged := false
# The HUD's workout tab: its live text, and what the hub said to the last button.
var tab_live: Label
var tab_running := false
var since_tab := 0.0
var hub_said := ""
var readout := Label3D.new()
var banner_label := Label3D.new()


const SCHEMA := [
	{"key": READOUT, "type": "bool", "default": true, "label": "wrist readout", "tab": "workout", "shared": true},
]


# Every circuit (tools/circuit.py's format): [{id, name, description, minutes, steps}], by id.
static func circuits() -> Array:
	var out := []
	for f in DirAccess.get_files_at(CIRCUITS):
		var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(CIRCUITS + f)) if f.ends_with(".json") else null
		if not d is Dictionary or not d.get("steps") is Array:
			continue
		var steps: Array = d.steps
		var minutes: float = steps.reduce(func(m: float, s: Dictionary) -> float: return m + float(s.get("minutes", 0)), 0.0)
		minutes += steps.slice(0, -1).reduce(func(m: float, s: Dictionary) -> float: return m + float(s.get("rest_s", 0)) / 60.0, 0.0)
		out.append({"id": f.get_basename(), "name": d.get("name", f.get_basename()), "description": d.get("description", ""),
				"minutes": minutes, "steps": steps})
	return out


# The last 7 days' active minutes (moderate and up) with `live_active_s` of the running session, today's, and the
# streak of days with an active minute, ending today or, while today has none yet, yesterday.
static func week(log_: Array, today: String, live_active_s: float) -> Dictionary:
	var day_s := {today: live_active_s}
	for s in log_:
		if s.get("type", "") == "circuit":
			continue
		var day: String = str(s.get("start", "")).left(10)
		day_s[day] = day_s.get(day, 0.0) + float(s.get("active_s", 0))
	var t := Time.get_unix_time_from_datetime_string(today)
	var date := func(i: int) -> String: return Time.get_date_string_from_unix_time(t - i * 86400)
	var minutes := 0.0
	for i in 7:
		minutes += day_s.get(date.call(i), 0.0) / 60.0
	var streak := 0
	var i := 0 if day_s[today] >= 60 else 1
	while day_s.get(date.call(i), 0.0) >= 60:
		streak += 1
		i += 1
	return {"minutes": minutes, "today": day_s[today] / 60.0, "goal": GOAL, "streak": streak}


static func append(path: String, record: Dictionary) -> void:
	var f := FileAccess.open(path, FileAccess.READ_WRITE) if FileAccess.file_exists(path) else FileAccess.open(path, FileAccess.WRITE)
	f.seek_end()
	f.store_line(JSON.stringify(record))


static func read(path: String) -> Array:
	if not FileAccess.file_exists(path):
		return []
	return Array(FileAccess.get_file_as_string(path).split("\n", false)).map(func(l: String) -> Variant: return JSON.parse_string(l)) \
			.filter(func(r: Variant) -> bool: return r is Dictionary)


# Logs the checkpoint of an app that ended without logging (crashed, killed), unless that app still runs.
static func recover(current: String, log_path: String) -> void:
	if not FileAccess.file_exists(current):
		return
	var saved: Variant = JSON.parse_string(FileAccess.get_file_as_string(current))
	if saved is Dictionary and DirAccess.dir_exists_absolute("/proc/%d" % int(saved.get("pid", 0))):
		return
	if saved is Dictionary and saved.get("session") is Dictionary:
		append(log_path, saved.session)
	DirAccess.remove_absolute(current)


static func clock_text(s: float) -> String:
	var t := maxi(ceili(s), 0)
	return "%d:%02d" % [t / 60, t % 60]


# The head-locked line for the hub's last push `c`, `since` seconds ago; "" when there is nothing to say.
static func banner(c: Dictionary, since: float) -> String:
	if c.get("phase") == "done":
		if since > DONE_SHOW:
			return ""
		return "%s %s · %s · %d kcal" % [c.name, "done" if c.completed == "1" else "stopped", clock_text(float(c.duration)),
				int(c.kcal)]
	if c.is_empty() or since > STALE:
		return ""
	var left: float = float(c.left) - since
	if c.phase == "rest":
		return "break %s · next: %s" % [clock_text(left), c.next]
	if left > WARN:
		return ""
	if c.next == "":
		return "last step: %s left" % clock_text(left)
	return "next: %s in %s" % [c.next, clock_text(left)]


# The wrist's circuit line.
static func circuit_line(c: Dictionary, since: float) -> String:
	if c.is_empty() or since > STALE or c.get("phase") == "done":
		return ""
	var left: float = float(c.left) - since
	if c.phase == "rest":
		return "break %s → %s" % [clock_text(left), c.next]
	return "step %s/%s · %s left" % [c.step, c.steps, clock_text(left)]


func _init(p_app: Node) -> void:
	app = p_app
	rig = app.rig
	name = "Workout"
	recover(CURRENT, LOG)
	for l in [readout, banner_label]:
		l.no_depth_test = true
		l.render_priority = 120
		l.outline_size = 8
		l.modulate = Color(0.85, 1.0, 0.85)
	readout.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	readout.font_size = 32
	readout.pixel_size = 0.0008
	readout.position = Vector3(0, 0.07, 0.03)
	rig.left.add_child(readout)
	banner_label.font_size = 56
	banner_label.pixel_size = 0.001
	banner_label.position = Vector3(0, 0.2, -1.0)
	rig.camera.add_child(banner_label)


# --- what apps call ---

func count(kind: String, n := 1) -> void:
	counts[kind] = counts.get(kind, 0) + n


# What the motion model alone says now, hinted or not: for an app blending it with its own estimate.
func motion_met() -> float:
	return effort.motion_met


# The app's own MET estimate (from a machine's power, a known exercise); holds for HINT_FRESH seconds.
func met_hint(met: float) -> void:
	hint = met
	hint_at = clock


func heart_rate(bpm: int) -> void:
	hr.bpm = bpm
	hr.at = clock


# --- framework ---

# A circuit command to the hub (POST /circuit/start?name=, /circuit/skip, /circuit/stop); its answer shows in the tab.
func hub(path: String) -> void:
	if Hud.hub_url() == "":
		hub_said = "no hub here: circuits run from the hub"
		rebuild_tab()
		return
	hub_said = "asking the hub…"
	var go := HTTPRequest.new()
	add_child(go)
	go.request_completed.connect(func(_r: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
		go.queue_free()
		var d: Variant = JSON.parse_string(body.get_string_from_utf8())
		hub_said = d.get("message", "") if d is Dictionary else "the hub didn't answer (%d)" % code
		rebuild_tab())
	go.request(Hud.hub_url() + path, ["Accept: application/json"], HTTPClient.METHOD_POST)
	rebuild_tab()


# Wall-clock time: a slow frame rate (a headless test instance) must not slow the session down.
func _process(_delta: float) -> void:
	var delta := Time.get_ticks_msec() / 1000.0 - clock - started
	clock += delta
	since_sample += delta
	if since_sample >= Effort.SAMPLE:
		sample(since_sample)
		since_sample = 0.0
	since_checkpoint += delta
	if since_checkpoint >= CHECKPOINT:
		since_checkpoint = 0.0
		checkpoint()
	refresh()
	refresh_tab(delta)


func sample(dt: float) -> void:
	effort.weight_kg = app.body.settings.values.weight_kg if app.body else effort.weight_kg
	var hands := {}
	for hand in [rig.left, rig.right]:
		if rig.tracking(hand):
			hands[rig.side(hand)] = hand.position
	effort.sample(dt, rig.camera.position, hands, hint if clock - hint_at < HINT_FRESH else 0.0)
	if clock - hr.at < HR_FRESH:
		hr.sum += hr.bpm * dt
		hr.n += dt
		hr.peak = maxi(hr.peak, hr.bpm)


func refresh() -> void:
	readout.visible = app.settings.values.get(READOUT, true)
	var zone := Effort.zone(effort.met)
	readout.modulate = ZONE_COLOURS[zone]
	var line := "%s  %d kcal  %s" % [zone, roundi(effort.kcal), clock_text(effort.seconds)]
	if clock - hr.at < HR_FRESH:
		line += "\n♥ %d" % hr.bpm
	var c := circuit_line(circuit, clock - circuit_at)
	if c != "":
		line += "\n" + c
	readout.text = line
	banner_label.text = banner(circuit, clock - circuit_at)
	banner_label.visible = banner_label.text != ""


func session() -> Dictionary:
	var s := effort.summary().merged({"app": app.http.app_name(), "start": start})
	if not counts.is_empty():
		s.counts = counts
	if hr.n > 0:
		s.hr_avg = roundi(hr.sum / hr.n)
		s.hr_peak = hr.peak
	if circuit_name != "":
		s.circuit = circuit_name
		s.circuit_run = circuit_run
	return s


# Ends a circuit step: logs the session so far, whatever its length, and starts a fresh one in the same app.
func split(step: int) -> Dictionary:
	var s := session().merged({"step": step})
	append(LOG, s)
	effort = Effort.new()
	counts = {}
	hr.merge({"sum": 0.0, "n": 0, "peak": 0}, true)
	start = Time.get_datetime_string_from_system()
	since_checkpoint = 0.0
	circuit_name = ""
	if FileAccess.file_exists(CURRENT):
		DirAccess.remove_absolute(CURRENT)
	return s


func checkpoint() -> void:
	if logged or effort.moving_s() < MIN_MOVING:
		return
	FileAccess.open(CURRENT, FileAccess.WRITE).store_string(JSON.stringify({"pid": OS.get_process_id(), "session": session()}))


func finish() -> void:
	if logged:
		return
	logged = true
	if effort.moving_s() >= MIN_MOVING:
		append(LOG, session())
	if FileAccess.file_exists(CURRENT):
		DirAccess.remove_absolute(CURRENT)


func _exit_tree() -> void:
	finish()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		finish()


func live() -> Dictionary:
	return {"zone": Effort.zone(effort.met), "met": snappedf(effort.met, 0.1), "kcal": snappedf(effort.kcal, 0.1),
			"minutes": snappedf(effort.seconds / 60.0, 0.1)}


# Where the current MET comes from: each term of the model, smoothed like the MET.
func parts() -> Dictionary:
	var out := {}
	for k in effort.parts:
		out[k] = snappedf(effort.parts[k], 0.01)
	return out


func add_routes(http: Node) -> void:
	http.route("/workout", func(_q: Dictionary) -> Dictionary:
		return {"live": live(), "parts": parts(), "session": session(), "heart_rate": hr.bpm if clock - hr.at < HR_FRESH else null,
				"circuit": circuit if clock - circuit_at < STALE else null, "log": read(LOG).slice(-20)})
	# A heart-rate strap's bridge (tools/hr.py) posts beats per minute here, about once a second.
	http.route("/workout/hr", func(q: Dictionary) -> Dictionary:
		heart_rate(int(q.get("bpm", 0)))
		return {"bpm": hr.bpm})
	# The hub's circuit runner (tools/circuit.py), every second: name, run, app, next, phase (work|rest), left (s), step,
	# steps; at the end phase=done with duration, kcal, completed. A break pauses the app; off=1 clears.
	http.route("/workout/circuit", func(q: Dictionary) -> Dictionary:
		var was: String = circuit.get("phase", "")
		circuit = {} if q.get("off") == "1" else q.merged({"left": q.get("left", "0"), "next": q.get("next", ""),
				"phase": q.get("phase", "work"), "step": q.get("step", "?"), "steps": q.get("steps", "?")}, true)
		circuit_at = clock
		if circuit.get("phase", "") not in ["", "done"]:
			circuit_name = q.get("name", circuit_name)
			circuit_run = q.get("run", circuit_run)
		if circuit.get("phase", "") != was:
			rest(circuit.get("phase", "") == "rest")
			rebuild_tab()
		return circuit)
	# The runner ends a step: this app logs it now (however short) and starts a fresh session.
	http.route("/workout/split", func(q: Dictionary) -> Dictionary: return split(int(q.get("step", 0))))


# A circuit's break pauses the app the way an open HUD does.
func rest(on: bool) -> void:
	if app.has_method("pause_for"):
		app.pause_for("rest", on)


# --- the HUD's workout tab ---

func running() -> bool:
	return circuit.get("phase", "") not in ["", "done"] and clock - circuit_at < STALE


func live_text() -> String:
	var w := week(read(LOG), Time.get_date_string_from_system(), effort.summary().active_s)
	var s := effort.summary()
	var text := ("now: %s %.1f MET · %d kcal · %s (active %s)\ntoday %d active min · last 7 days %d / %d min · streak %d day%s" %
			[Effort.zone(effort.met), effort.met, roundi(effort.kcal), clock_text(effort.seconds), clock_text(s.active_s),
			roundi(w.today), roundi(w.minutes), w.goal, w.streak, "" if w.streak == 1 else "s"])
	if running():
		text += "\n%s · %s · %s" % [circuit_name, circuit.app, circuit_line(circuit, clock - circuit_at)]
	return text


func build_tab(panel: HudPanel) -> void:
	tab_running = running()
	tab_live = panel.label(live_text())
	panel.body.add_child(tab_live)
	if running():
		var row := HFlowContainer.new()
		row.add_child(panel.button("skip this step", hub.bind("/circuit/skip")))
		row.add_child(panel.button("stop the circuit", hub.bind("/circuit/stop")))
		panel.body.add_child(row)
	else:
		for c in circuits():
			var steps: Array = c.steps.map(func(s: Dictionary) -> String: return "%s %s" % [s.app, clock_text(float(s.minutes) * 60)])
			panel.body.add_child(panel.button("%s · %d min" % [c.name, roundi(c.minutes)], hub.bind("/circuit/start?name=" + c.id.uri_encode())))
			panel.body.add_child(panel.label(" → ".join(steps) + ("\n" + c.description if c.description != "" else "")))
	if hub_said != "":
		panel.body.add_child(panel.label(hub_said))
	panel.body.add_child(panel.control(SCHEMA[0]))
	if app.body:
		panel.body.add_child(panel.control(app.body.settings.entry("weight_kg"), app.body.settings))


func rebuild_tab() -> void:
	if app.hud and app.hud.visible and app.hud.panel.tab == "workout":
		app.hud.panel.show_tab("workout")


# Once a second while the tab is open: the live text, or the whole tab when a circuit started or ended.
func refresh_tab(delta: float) -> void:
	since_tab += delta
	if since_tab < 1.0 or not is_instance_valid(tab_live) or not app.hud.visible or app.hud.panel.tab != "workout":
		return
	since_tab = 0.0
	if running() != tab_running:
		rebuild_tab()
		return
	tab_live.text = live_text()
	app.hud.panel.redraw.emit()
