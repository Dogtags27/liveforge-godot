extends Node
## Touch QA for Patch Day: runs the real game with `--touch` and sends the touch events a phone would
## (Input.parse_input_event, in window pixels), then checks the results:
##   tap dismisses room 1's guided panel · the stick moves the hero · DASH dashes · the pause button
##   pauses · RESUME counts down 3-2-1 then unpauses · RESTART ROOM starts the room over.
## Run with movie maker to also get frames (use a non-experiment environment):
##   godot --path . --write-movie out/f.png --quit-after 1500 res://test/visual/touch_check.tscn -- --touch \
##     --liveforge-env-key=<Playtest key> --liveforge-identity=qa-touch --patch-day-save=user://qa.cfg

const C := preload("res://demo/patch_day/pd_const.gd")
const MainScene := preload("res://demo/patch_day/main.tscn")
const Story := preload("res://demo/patch_day/story.gd")
const TouchControls := preload("res://demo/patch_day/touch_controls.gd")

var _main: Node
var _ok := true


func _ready() -> void:
	_main = MainScene.instantiate()
	add_child(_main)
	await _wait(1.5)
	_main.get("_screen").emit_signal("start_requested")
	await _wait(0.5)
	if _main.get("_screen") is Story:
		_main.get("_screen").call("_skip")
	await _wait(4.0)   # room 1: flags wait, then onboarding
	var room: Node = _main.get("room")
	_check(room != null, "room 1 is up")
	if int(room.get("state")) == 1:   # ONBOARDING (guided panel): a tap dismisses it
		_tap(Vector2(320, 300))
		await _wait(0.4)
	_check(int(room.get("state")) == 2, "a tap starts play (state %d)" % int(room.get("state")))
	var player: Node2D = room.get("player")
	var start := player.position
	# Drag the stick to the right for a second.
	_touch(0, Vector2(110, 260), true)
	await _wait(0.1)
	_drag(0, Vector2(150, 262))
	await _wait(1.0)
	_check(player.position.x > start.x + 60.0, "the stick moves the hero right (%.0f → %.0f)" % [start.x, player.position.x])
	# Dash while still holding the stick (multi-touch).
	_touch(1, TouchControls.DASH_POS, true)
	await _wait(0.05)
	_check(player.call("is_dashing") or not player.call("dash_ready"), "DASH dashes")
	_touch(1, TouchControls.DASH_POS, false)
	_touch(0, Vector2(150, 262), false)
	await _wait(0.6)
	_check(player.get("last_input") == Vector2.ZERO, "releasing the stick stops the hero")
	# Pause button.
	_tap(TouchControls.PAUSE_RECT.get_center())
	await _wait(0.3)
	_check(get_tree().paused and _main.get("_pause") != null, "the pause button pauses")
	await _wait(0.8)
	_main.get("_pause").emit_signal("resumed")
	await _wait(1.0)
	_check(get_tree().paused and _main.get("_countdown") != null, "RESUME counts down while still paused")
	await _wait(2.8)
	_check(not get_tree().paused and _main.get("_countdown") == null, "play resumes after 3-2-1")
	# Restart.
	var before: Node = _main.get("room")
	_main.call("_open_pause")
	await _wait(0.5)
	_main.get("_pause").emit_signal("restart_pressed")
	await _wait(0.5)
	_check(_main.get("room") != before and not get_tree().paused, "RESTART ROOM starts room 1 over")
	await _wait(1.5)
	print("[touch] %s" % ("PASS" if _ok else "FAIL"))
	get_tree().quit(0 if _ok else 1)


func _check(cond: bool, what: String) -> void:
	print("[touch] %s %s" % ["ok  " if cond else "FAIL", what])
	_ok = _ok and cond


func _wait(sec: float) -> void:
	await get_tree().create_timer(sec, true, false, true).timeout


## Base (640 x 360) position → window pixels, matching the KEEP-aspect content scale.
func _win(p: Vector2) -> Vector2:
	var ws := Vector2(get_window().size)
	var k := minf(ws.x / C.BASE_SIZE.x, ws.y / C.BASE_SIZE.y)
	return p * k + (ws - Vector2(C.BASE_SIZE) * k) * 0.5


func _touch(index: int, p: Vector2, pressed: bool) -> void:
	var ev := InputEventScreenTouch.new()
	ev.index = index
	ev.position = _win(p)
	ev.pressed = pressed
	Input.parse_input_event(ev)


func _drag(index: int, p: Vector2) -> void:
	var ev := InputEventScreenDrag.new()
	ev.index = index
	ev.position = _win(p)
	Input.parse_input_event(ev)


func _tap(p: Vector2) -> void:
	_touch(0, p, true)
	await get_tree().process_frame
	_touch(0, p, false)
