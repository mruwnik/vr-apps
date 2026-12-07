extends Testing


func test_a_passes() -> void:
	assert_true(true)


func test_helper_takes(x: int) -> int:
	return x


func test_spins_forever() -> void:
	while true:
		pass
