extends Testing


# A card whose text changes step by step (icefall's coach) keeps its plate around the text.
func test_set_text_refits_the_plate() -> void:
	var card := HowToCard.new("short")
	var narrow: float = card.back_plate.mesh.size.x
	card.set_text("a much longer line of how-to text\nand a second line")
	assert_true(card.back_plate.mesh.size.x > narrow * 2.0 and card.back_plate.mesh.size.y > 0.15, "plate %s" % card.back_plate.mesh.size)
	card.free()


# Any board can sit on a dark plate that follows its text, turns with it if it's a billboard and is drawn just behind.
func test_back_keeps_a_plate_fitted_to_a_board() -> void:
	var board := Label3D.new()
	board.no_depth_test = true
	board.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	var p := HowToCard.back(board)
	board.text = "score 12\nwave 3"
	p._process(0.0)
	var size: Vector2 = p.mesh.size
	board.text = "GAME OVER  score 120  wave 7"
	p._process(0.0)
	var m := p.material_override as StandardMaterial3D
	assert_true(p.mesh.size.x > size.x and p.mesh.size.y < size.y, "refit %s -> %s" % [size, p.mesh.size])
	assert_true(m.no_depth_test and m.billboard_mode == BaseMaterial3D.BILLBOARD_ENABLED and p.position.z < 0.0, "drawn with the board")
	board.text = ""
	p._process(0.0)
	assert_true(not p.visible, "no text, no plate")
	board.free()


# In a game played facing the targets, the card shows only between games and stays away once one is finished.
func test_a_card_between_games_hides_in_play_and_once_learned() -> void:
	var path := "user://test_howto_card.json"
	DirAccess.remove_absolute(path)
	var settings := Settings.new([HowToCard.SETTING], path)
	var game := GameFlow.new(null)
	var card := HowToCard.new("HOW TO PLAY")
	card.follow(settings, game)
	card._process(0.0)
	assert_true(card.visible, "idle: shown")
	game.state = "playing"
	card._process(0.0)
	assert_true(not card.visible, "in play: out of the way")
	assert_true(card.process_mode == Node.PROCESS_MODE_ALWAYS, "gone through the start's count-in, which pauses the app too")
	game.state = "over"
	card.learned()
	card._process(0.0)
	assert_true(not card.visible and not settings.values.howto, "a finished game: gone until the HUD toggle")
	DirAccess.remove_absolute(path)
	for n in [card, game]:
		n.free()
