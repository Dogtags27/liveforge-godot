extends CanvasLayer
## After every room: the room stays visible behind a small card with three stars (earned one by one),
## what each star is for, the time, and two buttons. Nothing starts until the player presses NEXT.

signal next_pressed
signal home_pressed

const C := preload("res://demo/patch_day/pd_const.gd")
const UI := preload("res://demo/patch_day/ui.gd")
const Art := preload("res://demo/patch_day/art.gd")
const Sfx := preload("res://demo/patch_day/sfx.gd")
const STAR_GAP := 0.32

## Set before add_child.
var room_title := ""
var seconds := 0.0
## Three {"label": String, "earned": bool} (rooms.gd star_rules).
var rules: Array = []
var new_best := false
var last_room := false

var _t := 0.0
var _stars: Control
var _revealed := 0
var _next_at := 0.35


func _ready() -> void:
	layer = 40
	add_child(UI.dim(0.55))
	var card := UI.card(Vector4(26, 16, 26, 16))
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	var head := UI.pixel("ROOM CLEARED!", 16, C.GOLD, 4)
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(head)
	var subtitle := C.label(room_title, 13, C.STONE_LIGHT)
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(subtitle)
	_stars = Control.new()
	_stars.custom_minimum_size = Vector2(300, 86)
	_stars.draw.connect(_draw_stars)
	col.add_child(_stars)
	var time_row := HBoxContainer.new()
	time_row.alignment = BoxContainer.ALIGNMENT_CENTER
	time_row.add_theme_constant_override("separation", 10)
	time_row.add_child(UI.pixel("TIME %s" % _fmt(seconds), 10, C.SAND_LIGHT, 0))
	if new_best:
		var chip := PanelContainer.new()
		chip.add_theme_stylebox_override("panel", C.panel_style(C.PINK, C.INK, 1, 3, Vector4(6, 2, 6, 2)))
		chip.add_child(UI.pixel("NEW BEST!", 8, C.INK))
		time_row.add_child(chip)
	col.add_child(time_row)
	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 12)
	var next := UI.button("FINISH" if last_room else "NEXT ROOM", "primary", 150)
	next.pressed.connect(func() -> void: next_pressed.emit())
	var home := UI.button("HOME", "secondary", 110)
	home.pressed.connect(func() -> void: home_pressed.emit())
	buttons.add_child(next)
	buttons.add_child(home)
	col.add_child(buttons)
	card.add_child(col)
	add_child(card)
	UI.center(card)
	card.pivot_offset = card.size * 0.5
	card.scale = Vector2(0.85, 0.85)
	card.modulate.a = 0.0
	var tw := card.create_tween().set_parallel(true)
	tw.tween_property(card, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(card, "modulate:a", 1.0, 0.15)
	next.focus_neighbor_right = next.get_path_to(home)
	home.focus_neighbor_left = home.get_path_to(next)
	next.grab_focus.call_deferred()


func _process(delta: float) -> void:
	_t += delta
	if _revealed < rules.size() and _t >= _next_at:
		var earned: bool = (rules[_revealed] as Dictionary).get("earned", false)
		Sfx.play("star" if earned else "star_miss", 1.0 + _revealed * 0.12)
		_revealed += 1
		_next_at = _t + STAR_GAP
	_stars.queue_redraw()


func _draw_stars() -> void:
	var font := ThemeDB.fallback_font
	for i in rules.size():
		var rule: Dictionary = rules[i]
		var cx := _stars.size.x * (i + 0.5) / rules.size()
		var shown := i < _revealed
		var earned: bool = shown and rule.get("earned", false)
		var pop := 1.0
		if shown:
			var age := _t - (0.35 + i * STAR_GAP)
			pop = 1.0 + 0.35 * maxf(0.0, 1.0 - age * 5.0)
		var r := (24.0 if i == 1 else 20.0) * pop
		Art.star(_stars, Vector2(cx, 34 - (6 if i == 1 else 0)), r, earned, 0.6 + 0.4 * sin(_t * 3.0))
		var label := str(rule.get("label", ""))
		_stars.draw_string(font, Vector2(cx - 60, 80), label, HORIZONTAL_ALIGNMENT_CENTER, 120, 11,
				C.SAND_LIGHT if earned else Color(C.STONE, 0.8))


static func _fmt(s: float) -> String:
	return "%d:%04.1f" % [int(s) / 60, fmod(s, 60.0)]
