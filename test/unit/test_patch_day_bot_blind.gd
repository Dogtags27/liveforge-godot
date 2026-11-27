extends GutTest
## Variant-blindness guard for the Patch Day bot crowd (Track 1 integrity). The bot controller and
## everything it loads live in demo/patch_day/bots/. None of it may mention the flag, the experiment
## SDK or the experiment arm, or reach outside the observation it is handed (scene tree, engine
## singletons, files). If this test fails, the bots are no longer blind: fix the bot, not the test.

const BOT_DIR := "res://demo/patch_day/bots/"
## Case-insensitive substrings.
const FORBIDDEN_TEXT := ["liveforge", "onboarding_style", "aa_check", "variant", "flagsmith", "/root", "learn_by_doing", "guided"]
## Whole-word identifiers (case-sensitive): anything that could read state other than the observation.
const FORBIDDEN_API := [
	"get_tree", "get_node", "get_node_or_null", "has_node", "find_child", "get_parent", "get_viewport",
	"get_window", "Engine", "OS", "Input", "InputMap", "ProjectSettings", "ClassDB", "FileAccess",
	"DirAccess", "ResourceLoader", "load", "JavaScriptBridge", "HTTPRequest", "HTTPClient",
]


func _bot_sources() -> Dictionary:
	var out := {}
	var dir := DirAccess.open(BOT_DIR)
	assert_not_null(dir, "bot folder exists")
	if dir == null:
		return out
	for f in dir.get_files():
		if f.ends_with(".gd"):
			out[BOT_DIR + f] = FileAccess.get_file_as_string(BOT_DIR + f)
	return out


func test_bot_controller_exists() -> void:
	var sources := _bot_sources()
	assert_has(sources, BOT_DIR + "bot_player.gd")
	assert_gt(sources.size(), 0)


func test_bot_sources_never_mention_the_experiment() -> void:
	for path: String in _bot_sources():
		var src: String = _bot_sources()[path].to_lower()
		for word: String in FORBIDDEN_TEXT:
			assert_false(src.contains(word), "%s must not contain '%s'" % [path, word])


func test_bot_sources_use_only_the_observation() -> void:
	for path: String in _bot_sources():
		var src: String = _bot_sources()[path]
		for api: String in FORBIDDEN_API:
			var re := RegEx.create_from_string("\\b" + api + "\\b")
			assert_null(re.search(src), "%s must not use %s" % [path, api])


func test_bot_preloads_stay_inside_the_bot_folder() -> void:
	var re := RegEx.create_from_string("preload\\(\\s*\"([^\"]+)\"")
	for path: String in _bot_sources():
		for m in re.search_all(_bot_sources()[path]):
			assert_true(m.get_string(1).begins_with(BOT_DIR), "%s preloads %s" % [path, m.get_string(1)])


## The A/A flag is exposed next to the real one but never read: across the game, "aa_check" appears
## only in room_1.gd (its AA_FEATURE constant and a doc comment), and AA_FEATURE is used only once,
## as Liveforge.expose(AA_FEATURE). Nothing can branch on it.
func test_aa_check_is_exposed_but_never_read() -> void:
	var literal := 0
	var constant := 0
	var exposes := 0
	for path: String in _gd_files("res://demo/patch_day/"):
		var src := FileAccess.get_file_as_string(path)
		if not path.ends_with("/room_1.gd"):
			assert_false(src.contains("aa_check") or src.contains("AA_FEATURE"), path)
			continue
		literal = src.count("aa_check")
		constant = src.count("AA_FEATURE")
		exposes = src.count("Liveforge.expose(AA_FEATURE)")
	assert_eq(literal, 2, "constant value + doc comment")
	assert_eq(constant, 2, "declaration + one expose call")
	assert_eq(exposes, 1)


func _gd_files(dir_path: String) -> Array[String]:
	var out: Array[String] = []
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return out
	for f in dir.get_files():
		if f.ends_with(".gd"):
			out.append(dir_path + f)
	for d in dir.get_directories():
		out.append_array(_gd_files(dir_path + d + "/"))
	return out
