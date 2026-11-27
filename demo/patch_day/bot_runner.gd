extends Node
## Bot mode (`-- --bot`): runs room 1 with the blind controller in bots/bot_player.gd.
## The runner only plumbs observations (bot_api.gd) to the controller and its actions back; the
## controller gets the session identity solely as its random seed.
##   --bot-speed=4         Engine.time_scale (physics ticks scale with it, so each step stays 1/60 s)
##   --bot-max-seconds=240 session cap in game seconds (then the session ends as "timeout")
## main.gd ends the session: track, drain events, print one `[bot] RESULT {json}` line, quit(code).

signal session_over(outcome: String, code: int)

const C := preload("res://demo/patch_day/pd_const.gd")
const BotApi := preload("res://demo/patch_day/bot_api.gd")
const BotPlayer := preload("res://demo/patch_day/bots/bot_player.gd")
const EXIT_CODES := {"complete": 0, "quit_modal": 10, "quit_patience": 10, "timeout": 11, "closed": 12}

var speed := 4.0
var max_seconds := 240.0
var identity := ""
var session_time := 0.0
var finished := false
var outcome := ""
var events_accepted := 0
var event_failures: Array[String] = []
var sync_failures := 0

var api: BotApi
var bot: BotPlayer


func configure() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_physics_priority = -100
	speed = clampf(float(C.user_arg("--bot-speed", "4")), 0.25, 16.0)
	max_seconds = maxf(10.0, float(C.user_arg("--bot-max-seconds", "240")))
	Engine.time_scale = speed
	Engine.physics_ticks_per_second = int(round(60.0 * speed))
	Engine.max_physics_steps_per_frame = maxi(8, ceili(8.0 * speed))
	if DisplayServer.get_name() == "headless":
		Engine.max_fps = 60
	identity = Liveforge.get_identity()
	Liveforge.events_delivered.connect(func(n: int) -> void: events_accepted += n)
	Liveforge.events_failed.connect(func(code: int, msg: String) -> void: event_failures.append("%d %s" % [code, msg]))
	Liveforge.sync_failed.connect(func(_msg: String) -> void: sync_failures += 1)
	bot = BotPlayer.new(identity)
	print("[bot] identity=%s profile=%s speed=%.1fx cap=%.0fs" % [identity, bot.profile["name"], speed, max_seconds])


func attach(room: Node2D) -> void:
	if api == null:
		api = BotApi.new()
		api.name = "BotApi"
		add_child(api)
	api.attach(room)


func _physics_process(delta: float) -> void:
	if finished or api == null or not api.is_attached():
		return
	session_time += delta
	var act: Dictionary = bot.step(api.get_observation(), delta)
	api.apply_action(act["move"], act["dash"], act["confirm"])
	api.tick(delta)
	if act["quit"]:
		finish("quit_" + str(act["reason"]))
	elif session_time >= max_seconds:
		finish("timeout")


func finish(why: String) -> void:
	if finished:
		return
	finished = true
	outcome = why
	if api:
		api.release_all()
	session_over.emit(why, int(EXIT_CODES.get(why, 1)))


func summary() -> Dictionary:
	return {
		"identity": identity,
		"profile": bot.profile["name"] if bot else "",
		"knows_goal": bot.knows_goal if bot else false,
		"knows_dash": bot.knows_dash if bot else false,
		"session_seconds": snappedf(session_time, 0.01),
		"events_accepted": events_accepted,
		"event_failures": event_failures,
		"sync_failures": sync_failures,
	}
