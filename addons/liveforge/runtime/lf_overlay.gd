extends CanvasLayer
## In-game Liveforge overlay (debug builds only, toggle with F10): sync state, identity, pending
## events and every flag with its value / variant / experiment enrolment. While previewing a persona
## from the editor's "View as", a small badge stays visible so recordings are never ambiguous.
## Updates only when flags change or (while visible) once a second, so it costs nothing when hidden.

const TOGGLE_KEY := KEY_F10
const MAX_ROWS := 24

var _lf: Node
var _panel: PanelContainer
var _text: RichTextLabel
var _badge: Label
var _tick: Timer


func setup(liveforge: Node) -> void:
	_lf = liveforge


func _ready() -> void:
	layer = 128
	process_mode = Node.PROCESS_MODE_ALWAYS
	_panel = PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.07, 0.09, 0.88)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(10)
	style.border_color = Color(0.45, 0.4, 1.0, 0.6)
	style.set_border_width_all(1)
	_panel.add_theme_stylebox_override("panel", style)
	_panel.position = Vector2(8, 8)
	_panel.visible = false
	_text = RichTextLabel.new()
	_text.bbcode_enabled = true
	_text.fit_content = true
	_text.scroll_active = false
	_text.custom_minimum_size = Vector2(360, 0)
	_text.add_theme_font_size_override("normal_font_size", 11)
	_text.add_theme_font_size_override("bold_font_size", 12)
	_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(_text)
	add_child(_panel)

	_badge = Label.new()
	_badge.add_theme_font_size_override("font_size", 11)
	_badge.add_theme_color_override("font_color", Color(1.0, 0.85, 0.35))
	_badge.add_theme_color_override("font_outline_color", Color.BLACK)
	_badge.add_theme_constant_override("outline_size", 4)
	_badge.anchor_left = 1.0
	_badge.anchor_right = 1.0
	_badge.offset_left = -330
	_badge.offset_right = -8
	_badge.offset_top = 6
	_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_badge)

	_tick = Timer.new()
	_tick.wait_time = 1.0
	_tick.timeout.connect(_render)
	add_child(_tick)
	_lf.flags_updated.connect(func(_c: PackedStringArray) -> void: _render())
	_lf.flags_ready.connect(_render)
	_render()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == TOGGLE_KEY:
		_panel.visible = not _panel.visible
		if _panel.visible:
			_tick.start()
			_render()
		else:
			_tick.stop()
		get_viewport().set_input_as_handled()


func _render() -> void:
	var st: Dictionary = _lf.get_status()
	var persona := str(st.get("preview", ""))
	_badge.text = ("Preview as '%s' · events off · F10 for flags" % persona) if not persona.is_empty() else ""
	if not _panel.visible:
		return
	var age := "never"
	if int(st["last_sync_ms"]) > 0:
		age = "%ds ago" % int((Time.get_unix_time_from_system() * 1000.0 - float(st["last_sync_ms"])) / 1000.0)
	var lines := PackedStringArray()
	lines.append("[b]Liveforge[/b]  %s  [color=#9aa]%s[/color]" % [
		"[color=#5c5]● live[/color]" if st["live"] else "[color=#cb5]○ cached/defaults[/color]", st["api_url"]])
	lines.append("[color=#9aa]identity[/color] %s   [color=#9aa]synced[/color] %s   [color=#9aa]pending events[/color] %d" % [
		st["identity"], age, int(st["pending_events"])])
	if not str(st["last_error"]).is_empty():
		lines.append("[color=#e66]%s[/color]" % st["last_error"])
	var flags: Dictionary = _lf.get_flags()
	var names := flags.keys()
	names.sort()
	for i in mini(names.size(), MAX_ROWS):
		var f: Dictionary = flags[names[i]]
		var state := "[color=#5c5]ON [/color]" if f["enabled"] else "[color=#777]off[/color]"
		var value := "" if f["value"] == null else str(f["value"]).left(32)
		if not str(f["variant"]).is_empty():
			value = "%s [color=#9aa](%s)[/color]" % [f["variant"], value]
		var exp := "  [color=#88f]⚗ exp #%d[/color]" % int(f["experiment_id"]) if f["in_experiment"] else ""
		lines.append("%s %s  %s%s" % [state, names[i], value, exp])
	if names.size() > MAX_ROWS:
		lines.append("[color=#9aa]… %d more[/color]" % (names.size() - MAX_ROWS))
	lines.append("[color=#666]F10 to hide[/color]")
	_text.text = "\n".join(lines)
