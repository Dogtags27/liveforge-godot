extends GutTest
## Value encoding (Godot → Flagsmith string) must round-trip through `coerce` (Flagsmith → Godot).

const U := preload("res://addons/liveforge/runtime/lf_util.gd")


func test_encode_round_trips_through_coerce() -> void:
	var cases := [140.0, 1.5, -3.25, 7, true, false, "hello", Color(1, 0.5, 0.25, 1), Vector2(3, -4), Vector3(1, 2, 3)]
	for v: Variant in cases:
		var encoded := U.encode_value(v)
		var back: Array = U.coerce(encoded, v)
		assert_true(back[0], "decodes %s" % encoded)
		if v is Color:
			# HTML colours are 8-bit per channel: allow half a step of quantisation.
			var c: Color = back[1]
			var ok := absf(c.r - v.r) < 0.5 / 255.0 + 1e-6 and absf(c.g - v.g) < 0.5 / 255.0 + 1e-6 \
					and absf(c.b - v.b) < 0.5 / 255.0 + 1e-6 and absf(c.a - v.a) < 0.5 / 255.0 + 1e-6
			assert_true(ok, "color %s within 8-bit quantisation" % encoded)
		else:
			assert_eq(back[1], v, "round trip of %s" % encoded)


func test_whole_floats_encode_as_ints() -> void:
	assert_eq(U.encode_value(140.0), "140")
	assert_eq(U.encode_value(0.25), "0.25")


func test_suggest_feature_name() -> void:
	assert_eq(U.suggest_feature_name("Boss", "speed"), "boss_speed")
	assert_eq(U.suggest_feature_name("PlayerCharacter", "dash_cooldown"), "player_character_dash_cooldown")
	assert_eq(U.suggest_feature_name("Enemy #2", "max HP"), "enemy_2_max_hp")


func test_sanitize_feature_name() -> void:
	assert_eq(U.sanitize_feature_name("  Boss Speed!! "), "boss_speed")
	assert_eq(U.sanitize_feature_name("__a__b__"), "a_b")
	assert_eq(U.sanitize_feature_name("ok_name_1"), "ok_name_1")
