extends Node
## *Patch Day* entry point (main scene: res://demo/patch_day/main.tscn).
##
## Flow:
##   home screen → story "intro" (first time only) → room 1 → ROOM CLEARED (press NEXT)
##     → story for the next room (first time) → room → … → story "ending" → results → home
## Esc / P / the on-screen button pauses any room (also automatic when the app loses focus or a
## phone turns upright); Resume counts down 3-2-1. Nothing starts without a button press.
## Phones and tablets get on-screen controls (touch_controls.gd) and a full-screen offer
## (mobile_shell.gd); room 1 then names the touch controls in both onboarding styles.
##
## Experiment events (exact names from experiments/onboarding/PREREGISTRATION.md):
##   room_1_complete         when the player exits room 1 alive (first clear of the session only)
##   room_1_time (value)     seconds from the first input to the exit
##   quit_before_room_1      the session ends before room_1_complete (window close, quit, bot quit)
##   room_1_death (value)    optional extra: running death count
## Bot mode: `-- --bot [--bot-speed=4] [--bot-max-seconds=240]` (see bot_runner.gd, bots/crowd.py) goes
## straight to room 1 and ends there: no menus, stories or later rooms.
## QA only: `-- --patch-day-onboarding=guided|learn_by_doing` forces a style and disables the exposure.
##
## After room 1 (rooms.gd, all served by Flagsmith): if `new_rooms` is on for this player (staged
## rollout), the rooms in `room_order` follow, re-read at every transition so a room can be pulled
## mid-run. `story_enabled` switches the story slides. Events for future experiments:
##   room_complete (value)   a later room cleared; value = room number
##   death (value)           a death in a later room; value = room number
##   run_complete (value)    every room cleared; value = total seconds
## Trait `runs_completed` (saved locally, progress.gd) drives the `veterans` segment ("hard").

const C := preload("res://demo/patch_day/pd_const.gd")
const InputSetup := preload("res://demo/patch_day/input_setup.gd")
const RoomScene := preload("res://demo/patch_day/room_1.tscn")
const Room := preload("res://demo/patch_day/room_1.gd")
const Title := preload("res://demo/patch_day/title.gd")
const Results := preload("res://demo/patch_day/results.gd")
const BotRunner := preload("res://demo/patch_day/bot_runner.gd")
const NewRoom := preload("res://demo/patch_day/room.gd")
const Rooms := preload("res://demo/patch_day/rooms.gd")
const RoomClear := preload("res://demo/patch_day/room_clear.gd")
const Story := preload("res://demo/patch_day/story.gd")
const Pause := preload("res://demo/patch_day/pause.gd")
const Progress := preload("res://demo/patch_day/progress.gd")
const Sfx := preload("res://demo/patch_day/sfx.gd")
const Web := preload("res://demo/patch_day/web.gd")
const TouchControls := preload("res://demo/patch_day/touch_controls.gd")
const Countdown := preload("res://demo/patch_day/countdown.gd")
const MobileShell := preload("res://demo/patch_day/mobile_shell.gd")
const Onboarding := preload("res://demo/patch_day/onboarding.gd")

var bot_mode := false
var room: Room

var _screen: Node
var _bot: BotRunner
var _completed := false
var _quit_tracked := false
var _closing := false
var _room_seconds := -1.0
var _deaths := 0
## The run in progress: one entry per room played ({number, title, seconds, deaths, crystals, stars}).
var _run: Array = []
var _played: Array[String] = []
var _stage: Node
var _pause: Node
var _countdown: Node
var _touch: TouchControls
var _shell: MobileShell
## The later room being played (for RESTART ROOM).
var _current_id := ""
var _current_number := 0
var _stats: Dictionary = {}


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
		add_child(Sfx.new())
		_shell = MobileShell.new()
		_shell.portrait_changed.connect(func(upright: bool) -> void:
			if upright and _playing():
				_open_pause())
		add_child(_shell)
		_touch = TouchControls.new()
		_touch.visible = false
		_touch.pause_pressed.connect(func() -> void:
			if _playing():
				_open_pause())
		add_child(_touch)
		if Web.is_web():
			# The Live Ops dashboard (public demo) asks open games to pick up a change at once.
			var nudge := Timer.new()
			nudge.wait_time = 0.5
			nudge.autostart = true
			nudge.timeout.connect(func() -> void:
				if Web.take_refresh():
					Liveforge.refresh())
			add_child(nudge)
		_tag_cohort()
		_load_progress()
		_show_title()


## Pre-registration: real players carry `cohort=human` (bots get `cohort=bot` from bots/crowd.py,
## editor previews `cohort=preview`). Debug builds are the team's own test runs: `cohort=dev`.
## A cohort given on the command line or by a preview persona is kept.
func _tag_cohort() -> void:
	if not Liveforge.get_traits().has("cohort"):
		# Browsers driven by automation (headless test tools, crawlers) report navigator.webdriver:
		# they are tagged `automated`, so the human cohort only holds real players.
		var cohort := "dev" if OS.is_debug_build() else ("automated" if Web.is_automated() else "human")
		Liveforge.set_trait("cohort", cohort)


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


# --- Screens --------------------------------------------------------------------------------------------

func _show_title() -> void:
	_clear_all()
	var t := Title.new()
	t.stats = _stats
	t.start_requested.connect(_begin_run, CONNECT_ONE_SHOT)
	t.quit_requested.connect(_request_quit)
	_screen = t
	add_child(t)
	if _shell:
		_shell.offer_fullscreen()


func _begin_run() -> void:
	Web.keep_awake()   # PLAY is a tap, which browsers require for this
	_clear_screen()
	_play_story("intro", _start_room)


## Shows a story chapter (if `story_enabled`), then calls `then`. The chapters between rooms and the
## ending play on every run (SKIP is always on screen); the intro before room 1 plays once per device,
## because room 1 hosts the onboarding experiment.
func _play_story(chapter: String, then: Callable) -> void:
	_clear_screen()
	var first_time := Progress.first_time_story(_stats, chapter)
	if not Liveforge.is_enabled("story_enabled", true) or not Story.has_chapter(chapter) \
			or (chapter == "intro" and not first_time):
		then.call()
		return
	Progress.save_stats(_stats)
	var s := Story.new()
	s.chapter = chapter
	var done := func(_skipped: bool) -> void:
		_clear_screen()
		then.call()
	s.finished.connect(done, CONNECT_ONE_SHOT)
	_screen = s
	add_child(s)


func _start_room() -> void:
	_clear_all()
	_run.clear()
	_played.clear()
	Onboarding.touch = not bot_mode and Web.touch_mode()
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


func _clear_stage() -> void:
	if _stage:
		_stage.queue_free()
		_stage = null


func _clear_all() -> void:
	_resume()
	_clear_screen()
	_clear_stage()
	if room:
		room.queue_free()
		room = null


func _go_home() -> void:
	_clear_all()
	_show_title()


# --- Room 1 (the onboarding experiment) ----------------------------------------------------------------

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
	var hits := int(room.hits)
	_played.clear()
	_record_room(Rooms.ROOM_1_ID, 1, Rooms.ROOM_1_TITLE, seconds, deaths, hits, 1, "normal")
	var finished_room := room
	await get_tree().create_timer(0.9).timeout
	if room == finished_room and room != null:   # still here (not sent home meanwhile)
		_show_room_clear()


func _on_player_died(deaths: int) -> void:
	_deaths = deaths
	if not room.practice and not _completed:
		Liveforge.track("room_1_death", deaths)


func _track_quit() -> void:
	if _completed or _quit_tracked:
		return
	_quit_tracked = true
	Liveforge.track("quit_before_room_1")


# --- Rooms after room 1 ----------------------------------------------------------------------------------

## The next room this run: the first room in Flagsmith's current `room_order` not yet played, if
## `new_rooms` is on for this player. "" ends the run.
func _next_room_id() -> String:
	if not Liveforge.is_enabled("new_rooms", false):
		return ""
	for id in Rooms.sequence(Liveforge.get_json("room_order", Rooms.DEFAULT_ORDER)):
		if not _played.has(id):
			return id
	return ""


## Stars, progress and the run entry for a cleared room.
func _record_room(id: String, number: int, title: String, seconds: float, deaths: int, hits: int, crystals: int, difficulty: String) -> void:
	var rules := Rooms.star_rules(seconds, hits, Rooms.par_for(id, Liveforge.get_json("room_tuning", {})))
	var stars := Rooms.stars_of(rules)
	var improved := Progress.record_room(_stats, id, stars, deaths, crystals)
	Progress.save_stats(_stats)
	_run.append({"id": id, "number": number, "title": title, "seconds": seconds, "deaths": deaths,
			"crystals": crystals, "stars": stars, "rules": rules, "new_best": improved, "difficulty": difficulty})


func _show_room_clear() -> void:
	var last: Dictionary = _run[-1]
	var rc := RoomClear.new()
	rc.room_title = str(last["title"])
	rc.seconds = float(last["seconds"])
	rc.rules = last["rules"]
	rc.new_best = bool(last["new_best"]) and int(last["stars"]) > 1
	rc.last_room = _next_room_id().is_empty()
	rc.next_pressed.connect(_advance, CONNECT_ONE_SHOT)
	rc.home_pressed.connect(_go_home, CONNECT_ONE_SHOT)
	_clear_screen()
	_screen = rc
	add_child(rc)


func _advance() -> void:
	_clear_screen()
	var id := _next_room_id()
	if id.is_empty():
		_finish_run()
		return
	_play_story(id, func() -> void: _start_new_room(id, _run.size() + 1))


func _start_new_room(id: String, number: int) -> void:
	_resume()
	_current_id = id
	_current_number = number
	if room:
		room.queue_free()
		room = null
	_clear_stage()
	var r := NewRoom.new()
	r.room_id = id
	r.room_number = number
	r.stats = _stats
	r.completed.connect(func(seconds: float, deaths: int, crystals: int) -> void:
		_on_new_room_completed(r, id, number, seconds, deaths, crystals))
	r.player_died.connect(func(_d: int) -> void: Liveforge.track("death", number))
	_stage = r
	add_child(r)


func _on_new_room_completed(r: Node, id: String, number: int, seconds: float, deaths: int, crystals: int) -> void:
	_played.append(id)
	Liveforge.track("room_complete", number)
	_record_room(id, number, str(r.get("title")), seconds, deaths, int(r.get("hits")), crystals, str(r.get("difficulty")))
	await get_tree().create_timer(0.9).timeout
	if r == _stage:
		_show_room_clear()


func _finish_run() -> void:
	if _run.size() <= 1:
		# Only room 1 (no new rooms for this player): back home, where Play starts again.
		_go_home()
		return
	var difficulty := "normal"
	for e: Variant in _run:
		if str((e as Dictionary).get("difficulty", "")) == "hard":
			difficulty = "hard"
	var total := Results.total_seconds(_run)
	Liveforge.track("run_complete", snappedf(total, 0.01))
	var event: Dictionary = preload("res://demo/patch_day/live_event.gd").current()
	var mult := float(event.get("crystal_multiplier", 1.0)) if not event.is_empty() else 1.0
	var best := Progress.record_run(_stats, total, Results.score(_run, mult))
	Progress.save_stats(_stats)
	if Liveforge.preview_persona().is_empty():
		Liveforge.set_trait("runs_completed", int(_stats["runs_completed"]))
	Liveforge.flush()
	var run := _run.duplicate()
	_play_story("ending", func() -> void: _show_results(run, difficulty, best))


func _show_results(run: Array, difficulty: String, best: Dictionary) -> void:
	_clear_screen()
	var res := Results.new()
	res.rooms = run
	res.difficulty = difficulty
	res.best_time = bool(best.get("best_time", false))
	res.best_score = bool(best.get("best_score", false))
	res.again_requested.connect(_begin_run, CONNECT_ONE_SHOT)
	res.home_requested.connect(_go_home, CONNECT_ONE_SHOT)
	_screen = res
	add_child(res)


## `runs_completed` is kept on this device and sent as a trait, so Flagsmith's `veterans` segment can
## target returning players. A value given on the command line or by a preview persona is kept.
func _load_progress() -> void:
	_stats = Progress.load_stats()
	if not Liveforge.get_traits().has("runs_completed"):
		Liveforge.set_trait("runs_completed", int(_stats["runs_completed"]))


# --- Pause ------------------------------------------------------------------------------------------------

func _playing() -> bool:
	if _screen != null or _pause != null or _countdown != null:
		return false
	return (room != null and room.state == Room.State.PLAYING) or (_stage != null and int(_stage.get("state")) == NewRoom.State.PLAYING)


func _open_pause() -> void:
	get_tree().paused = true
	if _touch:
		_touch.visible = false   # main's _process is paused too, so hide them here
	var p := Pause.new()
	p.resumed.connect(_resume_with_countdown)
	p.restart_pressed.connect(_restart_room)
	p.home_pressed.connect(_go_home)
	_pause = p
	add_child(p)


func _resume() -> void:
	get_tree().paused = false
	if _pause:
		_pause.queue_free()
		_pause = null
	if _countdown:
		_countdown.queue_free()
		_countdown = null


## RESUME: close the menu, count 3-2-1 over the frozen room, then let it run.
func _resume_with_countdown() -> void:
	if _pause:
		_pause.queue_free()
		_pause = null
	if _shell and _shell.portrait:
		_open_pause()   # still upright: stay paused
		return
	var c := Countdown.new()
	c.finished.connect(_resume, CONNECT_ONE_SHOT)
	_countdown = c
	add_child(c)


## RESTART ROOM: the room starts over (room 1 shows its onboarding again; it was already exposed).
func _restart_room() -> void:
	_resume()
	if room != null:
		_start_room()
	elif _stage != null and not _current_id.is_empty():
		_start_new_room(_current_id, _current_number)


## The on-screen controls show only while a room is being played.
func _process(_delta: float) -> void:
	if _touch == null:
		return
	var active := _screen == null and _pause == null and (room != null or _stage != null)
	_touch.visible = active
	_touch.touch = Web.touch_mode()
	_touch.player = room.player if room != null else (_stage.get("player") if _stage != null else null)


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch and not Web.touch_seen and not bot_mode:
		Web.touch_seen = true


# --- Quitting -----------------------------------------------------------------------------------------------

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_request_quit()
	elif (what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED) and not bot_mode and _playing():
		_open_pause()   # a call, a tab switch, the home button: never lose a run to it


func _unhandled_input(event: InputEvent) -> void:
	if bot_mode or not (event is InputEventKey) or not event.pressed or event.echo:
		return
	if (event.keycode == KEY_ESCAPE or event.keycode == KEY_P) and _playing():
		_open_pause()
		get_viewport().set_input_as_handled()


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
