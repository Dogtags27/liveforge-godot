extends GutTest
## Bot profiles are sampled deterministically from the identity (seed = hash(identity)), stay inside
## their pre-registered ranges, and the reading model behaves as documented in bot_player.gd.

const Profiles := preload("res://demo/patch_day/bots/bot_profiles.gd")
const BotPlayer := preload("res://demo/patch_day/bots/bot_player.gd")


func test_same_identity_gives_same_profile() -> void:
	for i in 50:
		var identity := "bot-%08x-test-%d" % [hash(str(i)), i]
		assert_eq(Profiles.sample(identity), Profiles.sample(identity), identity)
		assert_eq(BotPlayer.new(identity).profile, Profiles.sample(identity), "controller uses the same draw")


func test_seed_is_hash_of_identity() -> void:
	assert_eq(Profiles.seed_for("bot-1234"), hash("bot-1234"))


func test_profiles_cover_all_kinds_within_ranges() -> void:
	var counts := {"novice": 0, "casual": 0, "expert": 0}
	var n := 1000
	for i in n:
		var p := Profiles.sample("bot-sample-%d" % i)
		counts[p["name"]] += 1
		var ranges: Dictionary = Profiles.RANGES[p["name"]]
		for key: String in Profiles.PARAMS:
			var lo_hi: Array = ranges[key]
			assert_between(float(p[key]), float(lo_hi[0]) - 0.001, float(lo_hi[1]) + 0.001, "%s.%s" % [p["name"], key])
	for name: String in counts:
		var share := float(counts[name]) / n
		assert_almost_eq(share, float(Profiles.SHARE[name]), 0.06, "share of %s" % name)


func test_different_identities_differ() -> void:
	var seen := {}
	for i in 20:
		seen[JSON.stringify(Profiles.sample("bot-distinct-%d" % i))] = true
	assert_eq(seen.size(), 20)


func _obs(modal_open: bool, modal_text: String, prompts: Array = []) -> Dictionary:
	return {
		"bounds": Rect2(0, 0, 640, 352), "player": Vector2(48, 176), "player_visible": true,
		"boss": Vector2(500, 176), "crystal": Vector2(300, 140), "portal": Vector2(592, 176),
		"portal_open": false, "hazards": [], "walls": [Rect2(0, 0, 640, 32)], "hp": 3, "max_hp": 3,
		"has_key": false,
		"ui": {"modal_open": modal_open, "modal_text": modal_text, "prompts": prompts, "toasts": []},
	}


## Steps a bot on an open panel until it confirms or quits; returns [action, seconds].
func _run_panel(bot: BotPlayer, text: String) -> Array:
	var dt := 1.0 / 60.0
	for i in 60 * 120:
		var act: Dictionary = bot.step(_obs(true, text), dt)
		if act["confirm"] or act["quit"]:
			return ["confirm" if act["confirm"] else "quit", bot.clock]
	return ["none", bot.clock]


func test_panel_is_read_then_confirmed_or_quit_by_patience() -> void:
	var text := "Press SPACE to dash. " + " ".join(PackedStringArray(range(36).map(func(i: int) -> String: return "word")))
	var words := BotPlayer.words(text)
	var confirmed := 0
	var quit := 0
	for i in 40:
		var bot := BotPlayer.new("bot-panel-%d" % i)
		var p := bot.profile
		var need: float = words / float(p["reading_speed"])
		var res := _run_panel(bot, text)
		if need < float(p["patience"]) - 0.1:
			assert_eq(res[0], "confirm", "reads %.1fs < patience %.1fs" % [need, p["patience"]])
			assert_almost_eq(float(res[1]), need + float(p["reaction_delay"]), 0.1)
			assert_true(bot.knows_dash, "text mentioning dash teaches the dash")
			confirmed += 1
		elif need > float(p["patience"]) + 0.1:
			assert_eq(res[0], "quit", "reads %.1fs > patience %.1fs" % [need, p["patience"]])
			assert_false(bot.knows_dash)
			quit += 1
	assert_gt(confirmed, 0)


func test_prompt_teaches_dash_only_once_read() -> void:
	var bot := BotPlayer.new("bot-prompt")
	var dt := 1.0 / 60.0
	bot.step(_obs(false, "", ["SPACE to dash"]), dt)
	assert_false(bot.knows_dash, "not read yet")
	for i in 60 * 5:
		bot.step(_obs(false, "", ["SPACE to dash"]), dt)
	assert_true(bot.knows_dash)
	var other := BotPlayer.new("bot-prompt-2")
	for i in 60 * 5:
		other.step(_obs(false, "", ["Grab the crystal"]), dt)
	assert_false(other.knows_dash, "unrelated text teaches nothing")


## Steps `bot` on the same play-time observation for `seconds`.
func _hold(bot: BotPlayer, obs: Dictionary, seconds: float) -> void:
	for i in int(seconds * 60.0):
		bot.step(obs, 1.0 / 60.0)


func test_knows_goal_starts_false_and_flips_only_after_reading_goal_text() -> void:
	var bot := BotPlayer.new("bot-goal")
	assert_false(bot.knows_goal, "nothing read at spawn")
	_hold(bot, _obs(false, ""), 3.0)
	assert_false(bot.knows_goal, "seeing the crystal is not reading about it")
	_hold(bot, _obs(false, "", ["SPACE to dash"]), 4.0)
	assert_false(bot.knows_goal, "unrelated text teaches nothing about the goal")
	assert_true(bot.knows_dash)
	# A goal prompt that vanishes before it is read teaches nothing.
	var need := BotPlayer.words("Grab the crystal") / float(bot.profile["reading_speed"])
	_hold(bot, _obs(false, "", ["Grab the crystal"]), maxf(0.0, need * 0.5))
	_hold(bot, _obs(false, ""), 1.0)
	assert_false(bot.knows_goal, "glimpsed, not read")
	_hold(bot, _obs(false, "", ["Grab the crystal"]), need + 1.0)
	assert_true(bot.knows_goal, "read the goal prompt")
	var guided := BotPlayer.new("bot-goal-panel")
	_hold(guided, _obs(true, "HOW TO PLAY\nGrab the crystal key to open the portal on the right.\nStart"), 30.0)
	assert_true(guided.knows_goal, "the guided panel's goal line teaches the goal once read")


func test_exploring_is_not_progress() -> void:
	for i in 10:
		var bot := BotPlayer.new("bot-explore-%d" % i)
		var obs := _obs(false, "")
		var quit_at := -1.0
		for t in 60 * 90:
			var act: Dictionary = bot.step(obs, 1.0 / 60.0)
			if act["quit"]:
				quit_at = bot.clock
				assert_eq(act["reason"], "patience")
				break
		assert_false(bot.knows_goal)
		var expected := float(bot.profile["patience"]) + float(bot.profile["reaction_delay"])
		assert_almost_eq(quit_at, expected, 0.1, "explores, never progresses, quits on patience")


func test_actions_are_deterministic_per_identity() -> void:
	var a := BotPlayer.new("bot-same")
	var b := BotPlayer.new("bot-same")
	for i in 60 * 12:
		var obs := _obs(false, "", ["Grab the crystal"] if i > 300 else [])
		obs["player"] = Vector2(48 + i % 200, 176)
		assert_eq(var_to_str(a.step(obs, 1.0 / 60.0)), var_to_str(b.step(obs.duplicate(true), 1.0 / 60.0)))
	assert_eq(a.heading, b.heading)
	assert_eq(a.knows_goal, b.knows_goal)


func test_json_mirrors_the_profiles() -> void:
	var path := "res://experiments/onboarding/bot_profiles.json"
	assert_true(FileAccess.file_exists(path))
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	assert_typeof(data, TYPE_DICTIONARY)
	if not (data is Dictionary):
		return
	assert_eq(int(data["version"]), Profiles.VERSION)
	assert_true(Array(data["params"]) == Profiles.PARAMS, "params")
	for name: String in Profiles.ORDER:
		var p: Dictionary = data["profiles"][name]
		assert_almost_eq(float(p["share"]), float(Profiles.SHARE[name]), 0.0001, name)
		for key: String in Profiles.PARAMS:
			var want: Array = Profiles.RANGES[name][key]
			var got: Array = p["ranges"][key]
			assert_almost_eq(float(got[0]), float(want[0]), 0.0001, "%s.%s lo" % [name, key])
			assert_almost_eq(float(got[1]), float(want[1]), 0.0001, "%s.%s hi" % [name, key])
	var shared: Dictionary = data["shared"]
	assert_true(Array(shared["explore_retarget_sec"]).map(func(x: Variant) -> float: return float(x)) == Profiles.SHARED["explore_retarget_sec"])
	assert_almost_eq(float(shared["progress_px"]), float(Profiles.SHARED["progress_px"]), 0.0001)
	assert_true(Array(shared["goal_words"]) == Profiles.SHARED["goal_words"], "goal words")
	assert_true(Array(shared["dash_words"]) == Profiles.SHARED["dash_words"], "dash words")
	for key: String in Profiles.PARAMS:
		assert_true(str(data["rationale"].get(key, "")).length() > 10, "rationale for " + key)
