extends Testing

const Archery := preload("res://archery/archery.gd")


func test_a_new_bow_or_arrow_type_brings_its_own_weight_draw_length_and_mass() -> void:
	var was := {"bow": "recurve", "arrow": "carbon_target"}
	var now := {"bow": "longbow", "arrow": "wood_feather"}
	assert_true(Archery.type_defaults(was, now) == {"peak_lb": 50.0, "draw_in": 28.0, "length_in": 72.0, "mass_gr": 550.0},
			"%s" % Archery.type_defaults(was, now))
	assert_true(Archery.type_defaults(was, was).is_empty(), "same types keep the tuned values")
	assert_true(Archery.type_defaults({}, now).is_empty(), "loading saved values keeps them")
