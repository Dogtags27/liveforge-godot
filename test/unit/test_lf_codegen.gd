extends GutTest
## Typed accessor generation from Flagsmith features (the generated file must also compile).

const Codegen := preload("res://addons/liveforge/editor/lf_codegen.gd")

const FEATURES := [
	{"name": "player_speed", "type": "STANDARD", "initial_value": "220", "description": "Player run speed."},
	{"name": "boss_speed", "type": "STANDARD", "initial_value": "1.5"},
	{"name": "dash_enabled", "type": "STANDARD", "initial_value": null},
	{"name": "welcome_text", "type": "STANDARD", "initial_value": "Hello \"hero\""},
	{"name": "onboarding_style", "type": "MULTIVARIATE", "initial_value": "guided",
		"multivariate_options": [{"id": 1, "key": "learn_by_doing", "string_value": "learn_by_doing"}]},
	{"name": "2fast", "type": "STANDARD", "initial_value": "true"},
	{"name": "class", "type": "STANDARD", "initial_value": null},
]


func test_identifiers() -> void:
	assert_eq(Codegen.identifier("boss.speed-v2"), "boss_speed_v2")
	assert_eq(Codegen.identifier("2fast"), "f_2fast")
	assert_eq(Codegen.identifier("class"), "class_flag")


func test_infer_types() -> void:
	assert_eq(Codegen.infer("220"), ["int", "220"])
	assert_eq(Codegen.infer("1.5"), ["float", "1.5"])
	assert_eq(Codegen.infer("true"), ["bool", "true"])
	assert_eq(Codegen.infer(null), ["", ""])
	assert_eq(Codegen.infer("hi"), ["String", "\"hi\""])


func test_generated_source_compiles_and_has_accessors() -> void:
	var src := Codegen.generate(FEATURES, "Patch Day", "2026-11-27T12:00:00")
	assert_string_contains(src, "class_name Flags")
	assert_string_contains(src, "static func player_speed(default: int = 220) -> int:")
	assert_string_contains(src, "static func boss_speed(default: float = 1.5) -> float:")
	assert_string_contains(src, "static func dash_enabled() -> bool:")
	assert_string_contains(src, "static func onboarding_style_variant() -> String:")
	assert_string_contains(src, "const ONBOARDING_STYLE_VARIANTS := [\"control\",\"learn_by_doing\"]")
	# Compile it (without class_name, to avoid clashing with a real generated file).
	var script := GDScript.new()
	script.source_code = src.replace("class_name Flags\n", "")
	assert_eq(script.reload(), OK, "generated flags.gd compiles")
