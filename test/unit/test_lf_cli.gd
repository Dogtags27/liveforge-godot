extends GutTest
## The pure parts of the headless CLI (addons/liveforge/cli.gd): argument parsing, typed values,
## row building, table output, the EditorSettings key lookup and redaction.

const Cli := preload("res://addons/liveforge/cli.gd")


func _parse(args: Array) -> Dictionary:
	return Cli.parse_args(PackedStringArray(args))


func test_parses_command_options_and_positionals() -> void:
	var p := _parse(["set", "player_speed", "250", "--enabled", "false", "--json", "--env-key=abc", "--project", "3"])
	assert_true(p["ok"], str(p["error"]))
	assert_eq(p["command"], "set")
	assert_eq(p["args"], ["player_speed", "250"])
	assert_eq(p["options"]["enabled"], false)
	assert_eq(p["options"]["json"], true)
	assert_eq(p["options"]["env-key"], "abc")
	assert_eq(p["options"]["project"], "3")


func test_bare_enabled_means_true_and_does_not_eat_other_tokens() -> void:
	var p := _parse(["create", "dash", "--enabled", "--value", "-5"])
	assert_true(p["ok"], str(p["error"]))
	assert_eq(p["options"]["enabled"], true)
	assert_eq(p["options"]["value"], "-5", "a value may start with a single dash")
	assert_eq(p["args"], ["dash"])
	assert_eq(_parse(["create", "dash", "--enabled=TRUE"])["options"]["enabled"], true)


func test_set_accepts_enabled_without_a_value() -> void:
	var p := _parse(["set", "new_rooms", "--enabled", "true"])
	assert_true(p["ok"], str(p["error"]))
	assert_eq(p["args"], ["new_rooms"])
	assert_false(_parse(["set", "new_rooms"])["ok"], "set needs a value or --enabled")


func test_double_dash_ends_options() -> void:
	var p := _parse(["set", "motd", "--", "--not-an-option"])
	assert_true(p["ok"], str(p["error"]))
	assert_eq(p["args"], ["motd", "--not-an-option"])


func test_help_forms() -> void:
	assert_eq(_parse(["help"])["command"], "help")
	assert_eq(_parse(["--help"])["command"], "help")
	assert_true(_parse(["flags", "-h"])["options"].has("help"))


func test_usage_errors() -> void:
	for bad: Array in [
		[],
		["deploy"],
		["flags", "extra"],
		["create"],
		["set", "a", "b", "c"],
		["flags", "--value", "3"],
		["status", "--bogus"],
		["status", "--json=yes"],
		["status", "--project=0"],
		["status", "--project=abc"],
		["status", "--api-url="],
		["codegen", "--out"],
		["set", "x", "--enabled=maybe"],
		["create", "  "],
	]:
		var p := _parse(bad)
		assert_false(p["ok"], "should be a usage error: %s" % [bad])
		assert_false(str(p["error"]).is_empty(), "explains %s" % [bad])


func test_typed_values_keep_flagsmith_types() -> void:
	assert_eq(Cli.typed_value("250"), 250)
	assert_eq(Cli.typed_value("-3"), -3)
	assert_eq(Cli.typed_value("true"), true)
	assert_eq(Cli.typed_value("false"), false)
	assert_eq(typeof(Cli.typed_value("1.5")), TYPE_STRING, "Flagsmith has no float type")
	assert_eq(typeof(Cli.typed_value("007")), TYPE_STRING, "non-canonical numbers stay text")
	assert_eq(typeof(Cli.typed_value("True")), TYPE_STRING)
	assert_eq(typeof(Cli.typed_value("99999999999")), TYPE_STRING, "beyond a 32-bit integer")
	assert_eq(Cli.typed_value("250", true), "250", "--string")


func test_flag_rows_from_the_sdk_flags_array() -> void:
	var payload := [
		{"feature": {"id": 2, "name": "player_speed", "type": "STANDARD"}, "enabled": true, "feature_state_value": 220.0},
		{"feature": {"id": 1, "name": "dash_enabled", "type": "STANDARD"}, "enabled": false, "feature_state_value": null},
		{"feature": {"id": 3, "name": "onboarding_style", "type": "MULTIVARIATE"}, "enabled": true, "feature_state_value": "guided"},
	]
	var rows := Cli.flag_rows(payload)
	assert_eq(rows.size(), 3)
	assert_eq(rows[0], {"name": "dash_enabled", "type": "STANDARD", "enabled": false, "value": null})
	assert_eq(rows[1]["name"], "onboarding_style", "sorted by name")
	assert_eq(rows[2]["value"], 220, "whole numbers come back as ints")
	assert_eq(typeof(rows[2]["value"]), TYPE_INT)
	assert_eq(Cli.flag_rows({"flags": payload}).size(), 3, "identities payloads work too")
	assert_eq(Cli.flag_rows(null), [])


func test_experiment_rows() -> void:
	var rows := Cli.experiment_rows({"results": [
		{"id": 6.0, "name": "Onboarding", "status": "running", "feature": {"id": 5, "name": "onboarding_style"}},
		{"id": 7, "name": "Old", "status": "completed", "feature": 9},
		"junk",
	]})
	assert_eq(rows.size(), 2)
	assert_eq(rows[0], {"id": 6, "name": "Onboarding", "feature": "onboarding_style", "status": "running"})
	assert_eq(rows[1]["feature"], "9")


func test_cells_are_single_line_and_bounded() -> void:
	assert_eq(Cli.cell(null), "")
	assert_eq(Cli.cell(220), "220")
	assert_eq(Cli.cell(true), "true")
	assert_eq(Cli.cell(["hall", "keep"]), "[\"hall\",\"keep\"]")
	assert_eq(Cli.cell("a\nb"), "a b")
	var long := Cli.cell("x".repeat(500))
	assert_eq(long.length(), Cli.MAX_CELL)
	assert_true(long.ends_with("..."))


func test_format_table_aligns_columns() -> void:
	var out := Cli.format_table(PackedStringArray(["NAME", "ON", "VALUE"]), [["player_speed", "yes", 220], ["x", "no", null]])
	var lines := out.split("\n")
	assert_eq(lines.size(), 3)
	assert_eq(lines[0], "NAME          ON   VALUE")
	assert_eq(lines[1], "player_speed  yes  220")
	assert_eq(lines[2], "x             no", "no trailing spaces")


func test_admin_key_from_editor_settings() -> void:
	var tres := "[gd_resource type=\"EditorSettings\" format=3]\n\n[resource]\ninterface/editor/x = 1\nliveforge/admin_api_key = \"abcd1234.secretsecret\"\n"
	assert_eq(Cli.admin_key_from_editor_settings(tres), "abcd1234.secretsecret")
	assert_eq(Cli.admin_key_from_editor_settings(tres.replace("\n", "\r\n")), "abcd1234.secretsecret", "CRLF files")
	assert_eq(Cli.admin_key_from_editor_settings("[resource]\nother = 1\n"), "")
	assert_eq(Cli.admin_key_from_editor_settings("[sub_resource]\nliveforge/admin_api_key = \"nope\"\n"), "", "only [resource]")
	assert_eq(Cli.admin_key_from_editor_settings("[resource]\nliveforge/admin_api_key = Object(Node)\n"), "", "only string literals")


func test_redact_and_production_names() -> void:
	assert_eq(Cli.redact("HTTP 401 for key abcd1234.secretsecret", ["abcd1234.secretsecret", ""]), "HTTP 401 for key <redacted>")
	assert_eq(Cli.redact("short abc stays", ["abc"]), "short abc stays", "too short to be a key")
	assert_true(Cli.is_production("Production"))
	assert_true(Cli.is_production("eu-prod"))
	assert_false(Cli.is_production("Playtest"))
