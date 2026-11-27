extends GutTest
## The bot observation exposes exactly the on-screen state the pre-registration describes, and the
## two onboarding styles put the documented text on screen. The room is forced to a style so these
## tests never read the flag or record an exposure.

const RoomScene := preload("res://demo/patch_day/room_1.tscn")
const Room := preload("res://demo/patch_day/room_1.gd")
const BotApi := preload("res://demo/patch_day/bot_api.gd")
const Onboarding := preload("res://demo/patch_day/onboarding.gd")
const InputSetup := preload("res://demo/patch_day/input_setup.gd")

const OBS_KEYS := ["bounds", "player", "player_visible", "boss", "crystal", "portal", "portal_open",
	"hazards", "walls", "hp", "max_hp", "has_key", "ui"]
const UI_KEYS := ["modal_open", "modal_text", "prompts", "toasts"]


func _sorted(a: Array) -> Array:
	var b := a.duplicate()
	b.sort()
	return b


func before_each() -> void:
	InputSetup.ensure_actions()


func _room(style: String) -> Room:
	var room: Room = RoomScene.instantiate()
	room.forced_style = style
	add_child_autofree(room)
	return room


func test_observation_has_expected_keys() -> void:
	var room := _room("guided")
	var api: BotApi = autofree(BotApi.new())
	add_child(api)
	api.attach(room)
	await wait_until(func() -> bool: return room.state != Room.State.LOADING, 5.0)
	await wait_process_frames(3)
	assert_true(api.is_attached())
	var obs := api.get_observation()
	assert_eq(_sorted(obs.keys()), _sorted(OBS_KEYS))
	var ui: Dictionary = obs["ui"]
	assert_eq(_sorted(ui.keys()), _sorted(UI_KEYS))
	assert_typeof(ui["modal_open"], TYPE_BOOL)
	assert_typeof(ui["modal_text"], TYPE_STRING)
	assert_typeof(ui["prompts"], TYPE_ARRAY)
	assert_typeof(obs["player"], TYPE_VECTOR2)
	assert_typeof(obs["boss"], TYPE_VECTOR2)
	assert_typeof(obs["crystal"], TYPE_VECTOR2)
	assert_typeof(obs["portal_open"], TYPE_BOOL)
	assert_eq(obs["hp"], 3)
	assert_false(obs["portal_open"])
	assert_false(obs["has_key"])
	assert_gt((obs["walls"] as Array).size(), 0)
	assert_gt((obs["hazards"] as Array).size(), 0)
	assert_true(ui["modal_open"], "guided shows the panel")
	assert_string_contains(ui["modal_text"], "HOW TO PLAY")
	assert_true(room.style_forced)
	assert_false(room.exposed, "a forced style never records an exposure")


func test_learn_by_doing_shows_move_prompt_and_no_panel() -> void:
	var room := _room("learn_by_doing")
	var api: BotApi = autofree(BotApi.new())
	add_child(api)
	api.attach(room)
	await wait_until(func() -> bool: return room.state == Room.State.PLAYING, 5.0)
	await wait_seconds(0.4)
	var ui: Dictionary = api.get_observation()["ui"]
	assert_false(ui["modal_open"])
	assert_eq(ui["modal_text"], "")
	assert_has(ui["prompts"], Onboarding.P_MOVE)


func test_guided_panel_mentions_dash_only_when_enabled() -> void:
	var on: Onboarding = add_child_autofree(Onboarding.new())
	on.show_guided(true)
	assert_true(on.modal_open)
	assert_string_contains(on.modal_text.to_lower(), "dash")
	var words := on.modal_text.replace("\n", " ").split(" ", false).size()
	assert_between(words, 35, 55, "the panel is about 40 words")
	var off: Onboarding = add_child_autofree(Onboarding.new())
	off.show_guided(false)
	assert_false(off.modal_text.to_lower().contains("dash"))
