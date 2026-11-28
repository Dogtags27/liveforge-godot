extends CanvasLayer
## Pause menu (Esc or P during a room): the game freezes behind it, including room timers.

signal resumed
signal home_pressed

const C := preload("res://demo/patch_day/pd_const.gd")
const UI := preload("res://demo/patch_day/ui.gd")
const Sfx := preload("res://demo/patch_day/sfx.gd")

var _sound: Button


func _ready() -> void:
	layer = 60
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(UI.dim(0.6))
	var card := UI.card(Vector4(26, 18, 26, 18))
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	var head := UI.pixel("PAUSED", 16, C.GOLD, 4)
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(head)
	var resume := UI.button("RESUME", "primary", 180)
	resume.pressed.connect(func() -> void: resumed.emit())
	_sound = UI.button("", "secondary", 180)
	_sound.pressed.connect(func() -> void:
		Sfx.set_muted(not Sfx.is_muted())
		_update())
	_update()
	var home := UI.button("HOME", "secondary", 180)
	home.pressed.connect(func() -> void: home_pressed.emit())
	for b: Button in [resume, _sound, home]:
		col.add_child(b)
	card.add_child(col)
	add_child(card)
	UI.center(card)
	UI.chain_focus([resume, _sound, home])


func _update() -> void:
	_sound.text = "SOUND: OFF" if Sfx.is_muted() else "SOUND: ON"


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") or (event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_P):
		resumed.emit()
		get_viewport().set_input_as_handled()
