extends CanvasLayer
## Settings card (home screen gear, pause menu): sound, full screen, and on the public demo the
## Live Ops dashboard, which opens in a new window and changes this game live.

signal closed

const C := preload("res://demo/patch_day/pd_const.gd")
const UI := preload("res://demo/patch_day/ui.gd")
const Sfx := preload("res://demo/patch_day/sfx.gd")
const Web := preload("res://demo/patch_day/web.gd")

var _sound: Button
var _full: Button


func _ready() -> void:
	layer = 65
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(UI.dim(0.6))
	var card := UI.card(Vector4(26, 16, 26, 16))
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	var head := UI.pixel("SETTINGS", 16, C.GOLD, 4)
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(head)
	var buttons: Array = []
	if Web.has_live_ops():
		var live := UI.button("LIVE OPS DASHBOARD", "primary", 220)
		live.tooltip_text = "Opens in a new window: live players, the A/B test, and controls that change this game."
		live.pressed.connect(func() -> void: Web.open_live_ops())
		buttons.append(live)
	_sound = UI.button("", "secondary", 220)
	_sound.pressed.connect(func() -> void:
		Sfx.set_muted(not Sfx.is_muted())
		_update())
	buttons.append(_sound)
	if Web.can_fullscreen():
		_full = UI.button("", "secondary", 220)
		_full.pressed.connect(func() -> void:
			Web.set_fullscreen(not Web.is_fullscreen())
			_full.text = "EXIT FULL SCREEN" if _full.text == "FULL SCREEN" else "FULL SCREEN")
		buttons.append(_full)
	var back := UI.button("BACK", "secondary", 220)
	back.pressed.connect(_close)
	buttons.append(back)
	_update()
	for b: Button in buttons:
		col.add_child(b)
	if Web.has_live_ops():
		var note := C.label("The dashboard changes this game live.", 11, C.STONE_LIGHT)
		note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(note)
	card.add_child(col)
	add_child(card)
	UI.center(card)
	UI.chain_focus(buttons)


func _update() -> void:
	_sound.text = "SOUND: OFF" if Sfx.is_muted() else "SOUND: ON"
	if _full:
		_full.text = "EXIT FULL SCREEN" if Web.is_fullscreen() else "FULL SCREEN"


func _close() -> void:
	closed.emit()
	queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_close()
		get_viewport().set_input_as_handled()
