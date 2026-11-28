extends CanvasLayer
## HUD: hearts and the key slot (top-left), elapsed time (top-centre), patch-note toasts (top-right).
## Exposes what it displays (`shown_hp`, `shown_key`, `toast_texts()`) for the bot observation.

const C := preload("res://demo/patch_day/pd_const.gd")
const Sfx := preload("res://demo/patch_day/sfx.gd")
const HEART := [".XX.XX.", "XXXXXXX", "XXXXXXX", ".XXXXX.", "..XXX..", "...X..."]
const MAX_TOASTS := 3
const TOAST_SECONDS := 4.0

var shown_hp := 3
var max_hp := 3
var shown_key := false

var _hearts: Control
var _time_label: Label
var _toasts: VBoxContainer
var _loading: Label
var _crystal_box: PanelContainer
var _crystal_label: Label
var _room_label: Label
var _pop := 0.0
var _lost_index := -1


func _init() -> void:
	layer = 10
	name = "Hud"


func _ready() -> void:
	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override("panel", C.panel_style(Color(C.INK, 0.88), Color(C.STONE_LIGHT, 0.5), 1, 4, Vector4(6, 3, 6, 3)))
	bar.position = Vector2(8, 8)
	_hearts = Control.new()
	_hearts.custom_minimum_size = Vector2(3 * 18 + 24, 16)
	_hearts.draw.connect(_draw_hearts)
	bar.add_child(_hearts)
	add_child(bar)

	var time_box := PanelContainer.new()
	time_box.add_theme_stylebox_override("panel", C.panel_style(Color(C.INK, 0.88), Color(C.STONE_LIGHT, 0.5), 1, 4, Vector4(8, 1, 8, 2)))
	_time_label = C.label("0:00.0", 13, C.SAND_LIGHT)
	_time_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_time_label.custom_minimum_size = Vector2(52, 0)
	time_box.add_child(_time_label)
	time_box.position = Vector2(C.BASE_SIZE.x * 0.5 - 35, 8)
	add_child(time_box)

	_toasts = VBoxContainer.new()
	_toasts.add_theme_constant_override("separation", 4)
	_toasts.alignment = BoxContainer.ALIGNMENT_BEGIN
	_toasts.position = Vector2(C.BASE_SIZE.x - 40 - 220, 8)   # leaves room for the pause button
	_toasts.custom_minimum_size = Vector2(220, 0)
	add_child(_toasts)

	_loading = C.label("Connecting…", 12, C.STONE_LIGHT, 4)
	_loading.position = Vector2(C.BASE_SIZE.x * 0.5 - 40, C.BASE_SIZE.y * 0.5 + 40)
	_loading.visible = false
	add_child(_loading)

	# Rooms 2+ only (room 1 never calls set_crystals / set_room, so its HUD is unchanged). Both sit on
	# the border wall rows, which every layout keeps solid, so they never cover play.
	_crystal_box = PanelContainer.new()
	_crystal_box.add_theme_stylebox_override("panel", C.panel_style(Color(C.INK, 0.88), Color(C.CYAN, 0.5), 1, 4, Vector4(6, 2, 6, 3)))
	_crystal_box.position = Vector2(104, 8)
	_crystal_label = C.label("", 11, C.CYAN)
	_crystal_box.add_child(_crystal_label)
	_crystal_box.visible = false
	add_child(_crystal_box)
	_room_label = C.label("", 10, C.SAND_LIGHT, 4)
	_room_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_room_label.size = Vector2(320, 14)
	_room_label.position = Vector2(C.BASE_SIZE.x * 0.5 - 160, C.BASE_SIZE.y - 24)
	_room_label.visible = false
	add_child(_room_label)


func set_crystals(have: int, need: int) -> void:
	_crystal_box.visible = need > 1
	_crystal_label.text = "Crystals %d / %d" % [have, need]


func set_room(text: String) -> void:
	_room_label.visible = not text.is_empty()
	_room_label.text = text


func set_hp(hp: int, max_value: int) -> void:
	if hp < shown_hp:
		_lost_index = hp
		_pop = 1.0
	shown_hp = hp
	max_hp = max_value
	_hearts.queue_redraw()


func set_key(held: bool) -> void:
	if held and not shown_key:
		_pop = 1.0
		_lost_index = -2
	shown_key = held
	_hearts.queue_redraw()


func set_time(seconds: float) -> void:
	var m := int(seconds) / 60
	var s := fmod(seconds, 60.0)
	_time_label.text = "%d:%04.1f" % [m, s]


func show_loading(on: bool) -> void:
	_loading.visible = on


func toast(text: String) -> void:
	while _toasts.get_child_count() >= MAX_TOASTS:
		var old := _toasts.get_child(0)
		_toasts.remove_child(old)
		old.queue_free()
	Sfx.play("patch")
	var panel := PanelContainer.new()
	var sb := C.panel_style(Color(C.NAVY, 0.94), C.GOLD, 0, 3, Vector4(10, 4, 8, 5))
	sb.border_width_left = 3
	panel.add_theme_stylebox_override("panel", sb)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var tag := C.label("PATCH", 9, C.GOLD)
	tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(tag)
	var body := C.label(text.trim_prefix("Patch: "), 11, C.STONE_LIGHT)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.custom_minimum_size = Vector2(170, 0)
	row.add_child(body)
	panel.add_child(row)
	panel.set_meta("text", text)
	panel.modulate.a = 0.0
	_toasts.add_child(panel)
	var tw := panel.create_tween()
	tw.tween_property(panel, "modulate:a", 1.0, 0.18)
	tw.tween_interval(TOAST_SECONDS)
	tw.tween_property(panel, "modulate:a", 0.0, 0.4)
	tw.tween_callback(panel.queue_free)


func toast_texts() -> Array[String]:
	var out: Array[String] = []
	for p in _toasts.get_children():
		if not p.is_queued_for_deletion() and p.modulate.a > 0.35:
			out.append(str(p.get_meta("text", "")))
	return out


func _process(delta: float) -> void:
	if _pop > 0.0:
		_pop = maxf(0.0, _pop - delta * 3.0)
		_hearts.queue_redraw()


func _draw_hearts() -> void:
	for i in max_hp:
		var full := i < shown_hp
		var origin := Vector2(i * 18, 2)
		var s := 2.0
		if i == _lost_index and _pop > 0.0:
			origin.y -= _pop * 3.0
		_draw_pattern(origin, s, C.INK, true)
		_draw_pattern(origin, s, C.RED if full else C.NAVY, false)
		if full:
			_hearts.draw_rect(Rect2(origin + Vector2(1, 1) * s, Vector2(s, s)), C.PINK)
			_hearts.draw_rect(Rect2(origin + Vector2(2, 1) * s, Vector2(s, s)), Color(C.WHITE, 0.8))
	# Key slot.
	var k := Vector2(3 * 18 + 10, 8)
	var lift := (_pop * 3.0) if _lost_index == -2 else 0.0
	var pts := PackedVector2Array([k + Vector2(0, -7 - lift), k + Vector2(5, -1 - lift), k + Vector2(0, 7 - lift), k + Vector2(-5, -1 - lift)])
	if shown_key:
		_hearts.draw_circle(k, 10.0, Color(C.CYAN, 0.18))
		_hearts.draw_colored_polygon(pts, C.CYAN)
	else:
		_hearts.draw_colored_polygon(pts, Color(C.SLATE, 0.6))
	_hearts.draw_polyline(pts + PackedVector2Array([pts[0]]), C.INK if shown_key else C.SLATE, 1.5)


func _draw_pattern(origin: Vector2, s: float, color: Color, outline: bool) -> void:
	for y in HEART.size():
		var row: String = HEART[y]
		for x in row.length():
			if row[x] != "X":
				continue
			var p := origin + Vector2(x, y) * s
			if outline:
				_hearts.draw_rect(Rect2(p - Vector2(1, 1), Vector2(s + 2, s + 2)), color)
			else:
				_hearts.draw_rect(Rect2(p, Vector2(s, s)), color)
