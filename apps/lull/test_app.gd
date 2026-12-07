extends Testing

# The app's flow between scenes: the campaign start, what a death says, where a free-play clear leads.

const RIG := preload("res://common/rig.tscn")
const SAVE := "user://test_lull_app_progress.json"


func make() -> LullApp:
	var app := LullApp.new()
	var rig: Node3D = RIG.instantiate()
	rig.left = XRController3D.new()
	rig.right = XRController3D.new()
	rig.camera = XRCamera3D.new()
	app.rig = rig
	app.game = GameFlow.new(rig, "play")
	app.game.started.connect(app.again)
	app.save_path = SAVE
	return app


func dispose(app: LullApp) -> void:
	for n in [app.rig.left, app.rig.right, app.rig.camera, app.rig, app.game, app.veil, app.meter, app.board, app.howto, app.lit, app]:
		n.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))


func test_starting_the_campaign_after_it_ended_puts_the_game_back_in_play() -> void:
	var app := make()
	app.game.finish("EMBER HOUR")
	app.play(LullCampaign.names()[0])
	assert_true(app.game.status().game == "playing" and not app.game.prompt.visible, "flow: %s" % app.game.status())
	assert_true(app.run != null and app.run.index == 0 and app.veil.busy(), "the campaign wipes to its first scene")
	dispose(app)


func test_free_play_leaves_the_campaign_for_the_level_setting() -> void:
	var app := make()
	app.play(LullCampaign.names()[0])
	app.veil.plan = {}
	app.play(LullApp.FREE_PLAY)
	assert_true(app.run == null and app.veil.busy() and app.game.status().game == "playing", "back to free play")
	assert_true(LullApp.FREE_PLAY in LullApp.play_options(), "the HUD offers it")
	dispose(app)


func test_a_free_play_clear_of_the_starter_leads_into_the_campaign() -> void:
	var app := make()
	var l := LullLevel.read(LullApp.LEVEL_DIR.path_join(LullApp.STARTER + ".json"))
	l.file = LullApp.STARTER
	app.world.load_level(l)
	app.world.over = "clear"
	app.again()
	assert_true(app.run != null and app.run.index == 0, "both triggers after First Light start the campaign")
	dispose(app)


# The last clear: the beacon lamp lights, and the score table stands ahead, above the restart prompt.
func test_the_last_clear_lights_the_lamp_and_shows_the_scores_ahead() -> void:
	var app := make()
	app.play(LullCampaign.names()[0])
	app.run.unlocked = app.run.size()
	app.run.start(app.run.size() - 1)
	var l := LullLevel.read(app.run.path())
	l.file = app.run.scene().level
	app.world.load_level(l)
	app.veil.plan = {}
	app.world.over = "clear"
	for i in 3:
		app.settle(0.5)
	assert_true(app.run.finished() and app.lit.visible, "the lamp is lit: %s" % app.lit.visible)
	var lines := 12
	var at := LullApp.board_spot(l, true, lines)
	var bottom := at.y - lines * LullApp.LINE_M / 2.0
	assert_true(absf(at.x) < 0.3 and at.z < -1.0 and bottom > 1.9, "scores ahead, their bottom above the prompt: %s, bottom %.2f" % [at, bottom])
	dispose(app)


# A threat pings only where the player isn't looking: behind, to the far side, or high above.
func test_only_threats_out_of_view_ping() -> void:
	var head := Transform3D(Basis.IDENTITY, Vector3(0, 1.6, 0))
	for c in [[Vector3(0, 1.5, -5), false], [Vector3(1, 1.5, -5), false], [Vector3(0, 1.5, 5), true],
			[Vector3(-5, 1.5, 0), true], [Vector3(-1, 4.5, -1.5), true]]:
		assert_true(LullApp.out_of_view(head, c[0]) == c[1], "%s: %s" % [c[0], c[1]])


# The line on the wipe after a death: what struck, and from where, relative to where the head faces.
func test_a_death_names_the_blow_and_its_direction() -> void:
	var head := Transform3D(Basis.IDENTITY, Vector3(0, 1.6, 0))
	for c in [
		[{"by": "shot", "from": Vector3(0, 1.6, -5)}, "shot from ahead"],
		[{"by": "shot", "from": Vector3(0, 1.6, 5)}, "shot from behind"],
		[{"by": "swing", "from": Vector3(-1, 0, 0)}, "struck from the left"],
		[{"by": "shot", "from": Vector3(0.5, 4.5, 2.5)}, "shot from above"],
		[{"by": "swing", "from": Vector3(1, 0, 0)}, "struck from the right"],
	]:
		assert_true(LullApp.death_line(c[0], head) == c[1], "%s: %s" % [c[1], LullApp.death_line(c[0], head)])
	var turned := Transform3D(Basis(Vector3.UP, PI / 2), head.origin)
	assert_true(LullApp.death_line({"by": "shot", "from": Vector3(0, 1.6, -5)}, turned) == "shot from the right", "turned left, a shot from -Z is on the right")


# The safety net: from the third death in a scene on, its enemies aim 1.3x slower per death, up to a cap.
func test_aim_ease_grows_from_the_third_death_and_is_capped() -> void:
	for c in [[0, 1.0], [2, 1.0], [3, 1.3], [4, 1.69], [40, LullApp.AIM_EASE_MAX]]:
		assert_near(LullApp.aim_ease(c[0]), c[1], 1e-6, "%d deaths" % c[0])
