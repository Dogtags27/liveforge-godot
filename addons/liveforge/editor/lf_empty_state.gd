@tool
extends VBoxContainer
## Centered empty / loading / error state for the Liveforge dock: icon, title, message and action
## buttons. `spinning` animates the editor's own progress icon.

const UI := preload("res://addons/liveforge/editor/lf_ui.gd")

var _icon: TextureRect
var _title: Label
var _body: Label
var _actions: HBoxContainer
var _spinner: Timer
var _frame := 0


func _init() -> void:
	alignment = BoxContainer.ALIGNMENT_CENTER
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", UI.px(6))
	_icon = TextureRect.new()
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon.custom_minimum_size = Vector2(UI.px(24), UI.px(24))
	_icon.modulate = Color(UI.color("font_readonly_color"), 0.9)
	add_child(_icon)
	_title = Label.new()
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UI.bold(_title)
	add_child(_title)
	_body = Label.new()
	_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.custom_minimum_size.x = UI.px(160)
	UI.muted(_body)
	add_child(_body)
	_actions = HBoxContainer.new()
	_actions.alignment = BoxContainer.ALIGNMENT_CENTER
	_actions.add_theme_constant_override("separation", UI.px(6))
	add_child(_actions)
	_spinner = Timer.new()
	_spinner.wait_time = UI.SPINNER_FRAME_SEC
	_spinner.timeout.connect(func() -> void:
		_frame = (_frame + 1) % UI.SPINNER_FRAMES
		_icon.texture = UI.icon("Progress%d" % (_frame + 1)))
	add_child(_spinner)


## actions: [{text, icon, tooltip, callback}]. `spinning` animates the editor's progress icon.
func show_state(icon_name: String, title: String, body: String, actions: Array = [], spinning := false) -> void:
	_icon.texture = UI.icon("Progress1" if spinning else icon_name)
	_title.text = title
	_title.visible = not title.is_empty()
	_body.text = body
	_body.visible = not body.is_empty()
	for c in _actions.get_children():
		c.queue_free()
	for a: Dictionary in actions:
		var b := Button.new()
		b.text = str(a.get("text", ""))
		b.icon = UI.icon(str(a.get("icon", "")))
		b.tooltip_text = str(a.get("tooltip", ""))
		b.pressed.connect(a["callback"])
		_actions.add_child(b)
	_actions.visible = not actions.is_empty()
	_frame = 0
	if spinning and is_inside_tree():
		_spinner.start()
	elif spinning:
		_spinner.autostart = true
	else:
		_spinner.autostart = false
		_spinner.stop()
	visible = true
