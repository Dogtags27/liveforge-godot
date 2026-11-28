extends CanvasLayer
## Title screen. Deliberately shows no controls or goal: that information belongs to the onboarding
## being tested in room 1.

signal start_requested

const C := preload("res://demo/patch_day/pd_const.gd")
const LiveEvent := preload("res://demo/patch_day/live_event.gd")

var _t := 0.0
var _press: Label
var _art: Control
var _confirm_was_down := true
var _event_ribbon: PanelContainer
var _event_label: Label


func _ready() -> void:
	var bg := ColorRect.new()
	bg.color = C.NAVY
	bg.size = Vector2(C.BASE_SIZE)
	bg.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed:
			start_requested.emit())
	add_child(bg)
	_art = Control.new()
	_art.size = Vector2(C.BASE_SIZE)
	_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_art.draw.connect(_draw_art)
	add_child(_art)

	var title := C.label("PATCH DAY", 44, C.GOLD, 8)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.size = Vector2(C.BASE_SIZE.x, 60)
	title.position = Vector2(0, 92)
	add_child(title)
	var sub := C.label("Room 1  ·  a Liveforge demo", 13, C.STONE_LIGHT, 4)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.size = Vector2(C.BASE_SIZE.x, 20)
	sub.position = Vector2(0, 150)
	add_child(sub)
	_press = C.label("Press ENTER to play", 14, C.SAND_LIGHT, 4)
	_press.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_press.size = Vector2(C.BASE_SIZE.x, 20)
	_press.position = Vector2(0, 264)
	add_child(_press)
	var credit := C.label("Art: Kenney Tiny Dungeon (CC0)  ·  Live-ops: Liveforge on self-hosted Flagsmith  ·  M: sound on/off", 9, Color(C.STONE, 0.9))
	credit.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	credit.size = Vector2(C.BASE_SIZE.x, 14)
	credit.position = Vector2(0, C.BASE_SIZE.y - 20)
	add_child(credit)

	# Live event ribbon: its name only (see live_event.gd). Updates live when Flagsmith changes.
	_event_ribbon = PanelContainer.new()
	_event_ribbon.add_theme_stylebox_override("panel", C.panel_style(C.GOLD, C.INK, 2, 4, Vector4(10, 3, 10, 3)))
	_event_ribbon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_event_label = C.label("", 12, C.INK)
	_event_ribbon.add_child(_event_label)
	_event_ribbon.visible = false
	add_child(_event_ribbon)
	Liveforge.flags_ready.connect(_refresh_event)
	Liveforge.flags_updated.connect(_on_flags_updated)
	_refresh_event()
	_confirm_was_down = Input.is_action_pressed(C.A_CONFIRM)


func _on_flags_updated(changed: PackedStringArray) -> void:
	if changed.has(LiveEvent.FEATURE):
		_refresh_event()


func _refresh_event() -> void:
	var event := LiveEvent.current()
	_event_ribbon.visible = not event.is_empty()
	if event.is_empty():
		return
	_event_label.text = "LIVE EVENT  ·  %s" % event["title"]
	_event_ribbon.reset_size()
	_event_ribbon.position = Vector2(roundf((C.BASE_SIZE.x - _event_ribbon.size.x) * 0.5), 56)


func _process(delta: float) -> void:
	_t += delta
	_press.modulate.a = 0.55 + 0.45 * sin(_t * 3.5)
	_art.queue_redraw()
	var down := Input.is_action_pressed(C.A_CONFIRM)
	if down and not _confirm_was_down:
		start_requested.emit()
	_confirm_was_down = down


func _draw_art() -> void:
	var tex := C.TILES
	# A strip of dungeon floor with a brick wall above it.
	for x in range(0, C.BASE_SIZE.x, C.CELL):
		_art.draw_texture_rect_region(tex, Rect2(x, 186, C.CELL, C.CELL), C.tile_region(C.T_BRICK))
		_art.draw_texture_rect_region(tex, Rect2(x, 218, C.CELL, C.CELL), C.tile_region(C.T_FLOOR if (x / C.CELL) % 3 else C.T_FLOOR_SPECK))
	_art.draw_rect(Rect2(0, 182, C.BASE_SIZE.x, 4), C.STONE_LIGHT)
	_art.draw_rect(Rect2(0, 180, C.BASE_SIZE.x, 2), C.INK)
	_art.draw_rect(Rect2(0, 218, C.BASE_SIZE.x, 6), Color(C.INK, 0.25))
	_art.draw_rect(Rect2(0, 250, C.BASE_SIZE.x, 2), C.INK)
	# The hero, a crystal and the boss, gently bobbing.
	var bob := sin(_t * 4.0) * 2.0
	_art.draw_texture_rect_region(tex, Rect2(196, 204 + bob, 32, 32), C.tile_region(C.T_PLAYER))
	var o := Vector2(320, 214 - bob)
	var pts := PackedVector2Array([o + Vector2(0, -11), o + Vector2(7, -2), o + Vector2(0, 10), o + Vector2(-7, -2)])
	_art.draw_circle(o, 16.0, Color(C.CYAN, 0.14))
	_art.draw_colored_polygon(pts, C.CYAN)
	_art.draw_polyline(pts + PackedVector2Array([pts[0]]), C.INK, 2.0)
	_art.draw_texture_rect_region(tex, Rect2(404, 190 - bob * 0.5, 48, 48), C.tile_region(C.T_BOSS), Color.WHITE, false)
