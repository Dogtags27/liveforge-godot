extends Node
## *Patch Day* entry point (main scene: res://demo/patch_day/main.tscn): title → room 1 → results.
##
## Experiment events (exact names from experiments/onboarding/PREREGISTRATION.md):
##   room_1_complete         when the player exits room 1 alive (first clear of the session only)
##   room_1_time (value)     seconds from the first input to the exit
##   quit_before_room_1      the session ends before room_1_complete (window close, Esc, bot quit)
##   room_1_death (value)    optional extra: running death count
## Bot mode: `-- --bot [--bot-speed=4] [--bot-max-seconds=240]` (see bot_runner.gd, bots/crowd.py).
## QA only: `-- --patch-day-onboarding=guided|learn_by_doing` forces a style and disables the exposure.

const C := preload("res://demo/patch_day/pd_const.gd")
const InputSetup := preload("res://demo/patch_day/input_setup.gd")
const RoomScene := preload("res://demo/patch_day/room_1.tscn")
const Room := preload("res://demo/patch_day/room_1.gd")
const Title := preload("res://demo/patch_day/title.gd")
const Results := preload("res://demo/patch_day/results.gd")
const BotRunner := preload("res://demo/patch_day/bot_runner.gd")

var bot_mode := false
var room: Room

var _screen: Node
var _bot: BotRunner
var _completed := false
var _quit_tracked := false
var _closing := false
var _room_seconds := -1.0
var _deaths := 0


func _ready() -> void:
	InputSetup.ensure_actions()
	_setup_display()
	RenderingServer.set_default_clear_color(C.INK)
	get_tree().auto_accept_quit = false
	bot_mode = C.has_user_flag("--bot")
	if bot_mode:
		_bot = BotRunner.new()
		_bot.name = "BotRunner"
		add_child(_bot)
		_bot.session_over.connect(_on_bot_session_over)
		_bot.configure()
		_start_room()
	else:
		_tag_cohort()
		_show_title()


## Pre-registration: real players carry `cohort=human` (bots get `cohort=bot` from bots/crowd.py,
## editor previews `cohort=preview`). Debug builds are the team's own test runs: `cohort=dev`.
## A cohort given on the command line or by a preview persona is kept.
func _tag_cohort() -> void:
	if not Liveforge.get_traits().has("cohort"):
		Liveforge.set_trait("cohort", "dev" if OS.is_debug_build() else "human")


func _setup_display() -> void:
	var win := get_window()
	var desktop := not OS.has_feature("web") and not OS.has_feature("mobile")
	var embedded := Engine.is_embedded_in_editor()
	win.content_scale_size = C.BASE_SIZE
	win.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	win.content_scale_stretch = Window.CONTENT_SCALE_STRETCH_INTEGER if desktop and not embedded else Window.CONTENT_SCALE_STRETCH_FRACTIONAL
	get_viewport().canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	if desktop and not embedded and DisplayServer.get_name() != "headless" and win.mode == Window.MODE_WINDOWED:
		var usable := DisplayServer.screen_get_usable_rect(win.current_screen)
		var k := maxi(1, mini(int(usable.size.x * 0.9) / C.BASE_SIZE.x, int(usable.size.y * 0.9) / C.BASE_SIZE.y))
		win.size = C.BASE_SIZE * k
		win.move_to_center()


# --- Flow ---------------------------------------------------------------------------------------------------

func _show_title() -> void:
	_clear_screen()
	var t := Title.new()
	t.start_requested.connect(_start_room, CONNECT_ONE_SHOT)
	_screen = t
	add_child(t)


func _start_room() -> void:
	_clear_screen()
	if room:
		room.queue_free()
	room = RoomScene.instantiate()
	room.practice = _completed
	room.completed.connect(_on_room_completed)
	room.player_died.connect(_on_player_died)
	add_child(room)
	if bot_mode:
		_bot.attach(room)


func _clear_screen() -> void:
	if _screen:
		_screen.queue_free()
		_screen = null


func _on_room_completed(seconds: float, deaths: int) -> void:
	var counted := not room.practice and not _completed
	if counted:
		_completed = true
		_room_seconds = seconds
		_deaths = deaths
		Liveforge.track("room_1_complete")
		Liveforge.track("room_1_time", snappedf(seconds, 0.01))
		Liveforge.flush()
	if bot_mode:
		_bot.finish("complete")
		return
	await get_tree().create_timer(0.9).timeout
	var r := Results.new()
	r.seconds = seconds
	r.deaths = deaths
	r.again_requested.connect(_start_room, CONNECT_ONE_SHOT)
	_screen = r
	add_child(r)


func _on_player_died(deaths: int) -> void:
	_deaths = deaths
	if not room.practice and not _completed:
		Liveforge.track("room_1_death", deaths)


func _track_quit() -> void:
	if _completed or _quit_tracked:
		return
	_quit_tracked = true
	Liveforge.track("quit_before_room_1")


# --- Quitting -----------------------------------------------------------------------------------------------

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_request_quit()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE and not OS.has_feature("web"):
		_request_quit()


func _request_quit() -> void:
	if _closing:
		return
	if bot_mode:
		_bot.finish("closed")
		return
	_closing = true
	_track_quit()
	await Liveforge.drain(3.0)
	get_tree().quit()


func _on_bot_session_over(outcome: String, code: int) -> void:
	if _closing:
		return
	_closing = true
	if outcome != "complete":
		_track_quit()
	var drained: bool = await Liveforge.drain(10.0)
	var status: Dictionary = Liveforge.get_status()
	var result := _bot.summary()
	result["outcome"] = outcome
	result["seconds"] = snappedf(_room_seconds if _completed else _bot.session_time, 0.01)
	result["deaths"] = _deaths
	result["live"] = bool(status.get("live", false))
	result["drained"] = drained
	result["exit_code"] = code
	print("[bot] RESULT " + JSON.stringify(result))
	get_tree().quit(code)
