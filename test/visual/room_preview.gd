extends Node
## Visual QA for Patch Day rooms 2+ without playing through room 1: loads one room, wakes its enemies
## after a moment (as if the player had moved) and lets them act on an idle player, so chasing,
## bolts, the Warden's slam ring, damage and respawn all run. Capture it with movie maker:
##   godot --path . --write-movie out/f.png --quit-after 420 res://test/visual/room_preview.tscn -- --room=keep
## `--view=N` holds the camera on screen N of a wide room (0 = the left chamber) instead of following
## the idle hero, to check each chamber's art (`--view-row=N` picks the height in a tall room). `--walk` holds RIGHT instead (enemies then wake as the
## hero nears them, as in play), to watch the camera scroll and the boost pads carry him.

const InputSetup := preload("res://demo/patch_day/input_setup.gd")
const NewRoom := preload("res://demo/patch_day/room.gd")
const Sfx := preload("res://demo/patch_day/sfx.gd")
const C := preload("res://demo/patch_day/pd_const.gd")


func _ready() -> void:
	InputSetup.ensure_actions()
	RenderingServer.set_default_clear_color(C.INK)
	get_window().content_scale_size = C.BASE_SIZE
	get_window().content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	add_child(Sfx.new())
	var r := NewRoom.new()
	r.room_id = C.user_arg("--room", "hall")
	r.room_number = 2
	if C.has_user_flag("--tips"):
		r.stats = preload("res://demo/patch_day/progress.gd").blank()
	r.completed.connect(func(s: float, d: int, c: int) -> void: print("[room_preview] completed %.2f s, %d deaths, %d crystals" % [s, d, c]))
	r.player_died.connect(func(d: int) -> void: print("[room_preview] death %d" % d))
	add_child(r)
	var view := C.user_arg("--view")
	if not view.is_empty():
		var bounds: Rect2 = r.level.bounds()
		r.follow = false
		r.view_x = clampf(C.BASE_SIZE.x * (0.5 + int(view)), C.BASE_SIZE.x * 0.5, bounds.size.x - C.BASE_SIZE.x * 0.5)
		var row := int(C.user_arg("--view-row", "-1"))
		if row >= 0:
			r.view_y = clampf(176.0 + 340.0 * row, 176.0, bounds.size.y - 176.0)
		r.camera.position = Vector2(r.view_x, r.view_y)
	await get_tree().create_timer(0.5).timeout
	if C.has_user_flag("--walk"):
		Input.action_press(C.A_RIGHT)
		return
	r.started = true
	for e in r.enemies:
		e.call("wake", 0.0)
	print("[room_preview] %s: %d enemies, %d crystals, layout %s, difficulty %s" % [r.room_id, r.enemies.size(), r.crystals.size(), r.layout_source, r.difficulty])
