extends CanvasLayer
## Pause menu (Esc / P, the on-screen pause button, or automatically when the app loses focus or
## the phone turns upright). The room freezes behind it, timers included. Resume runs a 3-2-1
## countdown (main.gd).

signal resumed
signal restart_pressed
signal home_pressed

const C := preload("res://demo/patch_day/pd_const.gd")
const UI := preload("res://demo/patch_day/ui.gd")
const Sfx := preload("res://demo/patch_day/sfx.gd")
const Web := preload("res://demo/patch_day/web.gd")

var _sound: Button
var _full: Button


func _ready() -> void:
	layer = 60
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(UI.dim(0.6))
	var card := UI.card(Vector4(26, 16, 26, 16))
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	var head := UI.pixel("PAUSED", 16, C.GOLD, 4)
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(head)
	var resume := UI.button("RESUME", "primary", 200)
	resume.pressed.connect(func() -> void: resumed.emit())
	var restart := UI.button("RESTART ROOM", "secondary", 200)
	restart.pressed.connect(func() -> void: restart_pressed.emit())
	_sound = UI.button("", "secondary", 200)
	_sound.pressed.connect(func() -> void:
		Sfx.set_muted(not Sfx.is_muted())
		_update())
	var buttons: Array = [resume, restart, _sound]
	if Web.can_fullscreen():
		_full = UI.button("", "secondary", 200)
		_full.pressed.connect(func() -> void:
			Web.set_fullscreen(not Web.is_fullscreen())
			# The browser applies it after this frame; show the new state optimistically.
			_full.text = "EXIT FULL SCREEN" if _full.text == "FULL SCREEN" else "FULL SCREEN")
		buttons.append(_full)
	var home := UI.button("HOME", "secondary", 200)
	home.pressed.connect(func() -> void: home_pressed.emit())
	buttons.append(home)
	_update()
	for b: Button in buttons:
		col.add_child(b)
	card.add_child(col)
	add_child(card)
	UI.center(card)
	UI.chain_focus(buttons)


func _update() -> void:
	_sound.text = "SOUND: OFF" if Sfx.is_muted() else "SOUND: ON"
	if _full:
		_full.text = "EXIT FULL SCREEN" if Web.is_fullscreen() else "FULL SCREEN"


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") or (event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_P):
		resumed.emit()
		get_viewport().set_input_as_handled()
