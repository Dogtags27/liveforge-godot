@tool
extends PanelContainer
## One flag in the Liveforge dock: an enabled switch (a lock instead while an experiment runs), the
## name, type and experiment badges, and an inline editor for simple values (bool, number, string).
## Rows only emit edits; the dock debounces them and writes through the Admin API.
##
## Model (set_model): {name, mv, served: {enabled, value, variant}, env: {} | {enabled, value},
##   experiment: {} | {id, name, status}, lock: "" | reason, readonly: "" | reason, who, env_name}

signal edited(flag_name: String, fields: Dictionary, delay: float)
signal experiment_pressed(experiment_id: int)

const UI := preload("res://addons/liveforge/editor/lf_ui.gd")
const TOGGLE_DEBOUNCE_SEC := 0.3
const VALUE_DEBOUNCE_SEC := 0.8
const LONG_TEXT_CHARS := 64
const NUMBER_LIMIT := 1.0e9
const EDITABLE_KINDS := ["bool", "int", "number", "text"]
## kind → [badge, description]
const KINDS := {
	"bool": ["bool", "Boolean value"],
	"int": ["int", "Integer value"],
	"number": ["num", "Decimal number (Flagsmith stores it as a string)"],
	"text": ["str", "String value"],
	"long": ["str", "Long string: edit it in the Flagsmith dashboard"],
	"json": ["json", "JSON remote config: edit it in the Flagsmith dashboard"],
	"none": ["flag", "On/off flag with no value"],
	"variant": ["a/b", "Multivariate flag: variants and weights are set in the Flagsmith dashboard"],
}

var flag_name := ""
var _model := {}
var _kind := ""
var _editor_kind := ""
var _busy := false
var _frame := 0

var _switch: CheckButton
var _lock: TextureRect
var _name: Label
var _type: PanelContainer
var _exp: Button
var _override: TextureRect
var _value_box: HBoxContainer
var _editor: Control
var _saving: TextureRect
var _spin_timer: Timer


func _init() -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0)
	style.border_color = Color(UI.color("font_color"), 0.07)
	style.border_width_bottom = maxi(1, UI.px(1))
	style.content_margin_left = UI.px(2)
	style.content_margin_right = UI.px(4)
	style.content_margin_top = UI.px(2)
	style.content_margin_bottom = UI.px(2)
	add_theme_stylebox_override("panel", style)
	mouse_filter = Control.MOUSE_FILTER_PASS

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UI.px(5))
	add_child(row)

	_switch = CheckButton.new()
	_switch.focus_mode = Control.FOCUS_NONE
	_switch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_switch.toggled.connect(func(on: bool) -> void:
		_dim(not on)
		edited.emit(flag_name, {"enabled": on}, TOGGLE_DEBOUNCE_SEC))
	row.add_child(_switch)
	_lock = _icon_rect("Lock")
	_lock.modulate = UI.color("warning_color")
	row.add_child(_lock)

	_name = Label.new()
	_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name.size_flags_stretch_ratio = 1.5
	_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_name.mouse_filter = Control.MOUSE_FILTER_PASS
	_name.custom_minimum_size.x = UI.px(60)
	row.add_child(_name)

	# Badges sit in a fixed-width, right-aligned group so names and values line up in columns.
	var badges := HBoxContainer.new()
	badges.alignment = BoxContainer.ALIGNMENT_END
	badges.add_theme_constant_override("separation", UI.px(3))
	badges.custom_minimum_size.x = UI.px(84)
	row.add_child(badges)
	_override = _icon_rect("Override")
	_override.modulate = UI.color("warning_color")
	badges.add_child(_override)
	_exp = UI.chip_button("EXP", UI.color("accent_color"), "")
	_exp.pressed.connect(func() -> void: experiment_pressed.emit(int(_model.get("experiment", {}).get("id", -1))))
	badges.add_child(_exp)
	_type = UI.chip("", UI.color("font_readonly_color"))
	_type.custom_minimum_size.x = UI.px(32)
	(_type.get_child(0) as Label).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	badges.add_child(_type)

	_value_box = HBoxContainer.new()
	_value_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_value_box.custom_minimum_size.x = UI.px(80)
	row.add_child(_value_box)
	_saving = _icon_rect("Progress1")
	_saving.visible = false
	_saving.tooltip_text = "Saving to Flagsmith…"
	row.add_child(_saving)
	_spin_timer = Timer.new()
	_spin_timer.wait_time = UI.SPINNER_FRAME_SEC
	_spin_timer.timeout.connect(func() -> void:
		_frame = (_frame + 1) % UI.SPINNER_FRAMES
		_saving.texture = UI.icon("Progress%d" % (_frame + 1)))
	add_child(_spin_timer)


func _ready() -> void:
	# Same footprint as the switch, so locked rows keep the columns aligned.
	_lock.custom_minimum_size.x = _switch.get_combined_minimum_size().x


func _icon_rect(icon_name: String) -> TextureRect:
	var t := TextureRect.new()
	t.texture = UI.icon(icon_name)
	t.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	t.mouse_filter = Control.MOUSE_FILTER_PASS
	return t


## The value the inline editor edits: the environment default when the Admin API is available,
## else what the current identity is served.
func _value(m: Dictionary) -> Variant:
	var env: Dictionary = m.get("env", {})
	return env["value"] if not env.is_empty() else m.get("served", {}).get("value")


func _enabled(m: Dictionary) -> bool:
	var env: Dictionary = m.get("env", {})
	return bool(env["enabled"]) if not env.is_empty() else bool(m.get("served", {}).get("enabled", false))


static func kind_of(value: Variant, multivariate: bool) -> String:
	if multivariate:
		return "variant"
	if value == null:
		return "none"
	if value is bool:
		return "bool"
	if value is int:
		return "int"
	if value is float:
		return "number"
	var s := str(value)
	var t := s.strip_edges()
	if (t.begins_with("{") or t.begins_with("[")) and JSON.parse_string(t) != null:
		return "json"
	if t.is_valid_float() and t == s:
		return "number"
	if s.length() > LONG_TEXT_CHARS or s.contains("\n"):
		return "long"
	return "text"


static func preview(value: Variant) -> String:
	if value == null:
		return "—"
	return str(value).replace("\n", " ")


func set_busy(busy: bool) -> void:
	_busy = busy
	_saving.visible = busy
	if busy:
		_spin_timer.start()
	else:
		_spin_timer.stop()


## Updates the row in place. Values the user is editing (focused or saving) are left alone unless
## `force` (used to revert a failed write).
func set_model(m: Dictionary, force := false) -> void:
	_model = m
	flag_name = str(m["name"])
	_name.text = flag_name
	var locked := not str(m.get("lock", "")).is_empty()
	var readonly := not str(m.get("readonly", "")).is_empty()
	var value: Variant = _value(m)
	var on := _enabled(m)
	_kind = kind_of(value, bool(m.get("mv", false)))

	_lock.visible = locked
	_switch.visible = not locked
	_switch.disabled = readonly
	if force or not _busy:
		_switch.set_pressed_no_signal(on)
		_dim(not on)

	UI.set_chip(_type, KINDS[_kind][0], UI.color("font_readonly_color"))
	_type.tooltip_text = KINDS[_kind][1]

	var e: Dictionary = m.get("experiment", {})
	_exp.visible = not e.is_empty()
	if not e.is_empty():
		var status := str(e.get("status", ""))
		var tint := UI.color({"running": "accent_color", "paused": "warning_color"}.get(status, "font_readonly_color"))
		for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			_exp.add_theme_color_override(state, tint)
		for state: String in ["normal", "hover", "pressed"]:
			(_exp.get_theme_stylebox(state) as StyleBoxFlat).bg_color = Color(tint, 0.28 if state == "hover" else 0.16)
		_exp.tooltip_text = "Experiment #%d '%s' is %s.\nClick to see its results in the Experiments tab." % [int(e.get("id", -1)), e.get("name", ""), status]

	var served: Dictionary = m.get("served", {})
	var env: Dictionary = m.get("env", {})
	var overridden := not env.is_empty() and not bool(m.get("mv", false)) and not served.is_empty() \
			and (bool(served.get("enabled")) != bool(env["enabled"]) or not _same(served.get("value"), env["value"]))
	_override.visible = overridden
	_override.tooltip_text = "%s is served %s by a segment or identity override.\nThe switch and value edit the %s default." % [
		str(m.get("who", "This identity")).capitalize(), _describe(bool(served.get("enabled")), served.get("value")), m.get("env_name", "environment")]

	var want := _kind if (not locked and not readonly and _kind in EDITABLE_KINDS) else "readonly"
	if want != _editor_kind or force or _editor == null:
		_rebuild_editor(want, value, m)
	elif not _busy and not _editor_has_focus():
		_update_editor(value)
	_update_tooltip(m, locked, readonly)


static func _same(a: Variant, b: Variant) -> bool:
	return typeof(a) == typeof(b) and a == b


static func _describe(on: bool, value: Variant) -> String:
	return ("ON" if on else "off") + ("" if value == null else " · " + preview(value).left(48))


func _dim(off: bool) -> void:
	if off:
		UI.muted(_name)
	else:
		_name.remove_theme_color_override("font_color")


func _editor_has_focus() -> bool:
	if _editor == null:
		return false
	var focused := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	return focused != null and (focused == _editor or _editor.is_ancestor_of(focused))


func _rebuild_editor(kind: String, value: Variant, m: Dictionary) -> void:
	if _editor:
		_editor.queue_free()
	_editor_kind = kind
	var hint := "Edits the %s default. Saved automatically." % m.get("env_name", "environment")
	match kind:
		"bool":
			var cb := CheckBox.new()
			cb.focus_mode = Control.FOCUS_NONE
			cb.tooltip_text = "Boolean value. " + hint
			cb.toggled.connect(func(v: bool) -> void:
				cb.text = "true" if v else "false"
				edited.emit(flag_name, {"feature_state_value": v}, TOGGLE_DEBOUNCE_SEC))
			_editor = cb
		"int", "number":
			var spin := EditorSpinSlider.new()
			spin.hide_slider = true
			spin.allow_greater = true
			spin.allow_lesser = true
			spin.min_value = -NUMBER_LIMIT
			spin.max_value = NUMBER_LIMIT
			spin.step = 1.0 if kind == "int" else _step_for(str(value))
			spin.editing_integer = kind == "int"
			spin.tooltip_text = "Drag or click to type. " + hint
			spin.value_changed.connect(func(v: float) -> void:
				var out: Variant = int(round(v)) if kind == "int" else String.num(v, _decimals(spin.step))
				edited.emit(flag_name, {"feature_state_value": out}, VALUE_DEBOUNCE_SEC))
			_editor = spin
		"text":
			# Text is committed on Enter or focus loss, never mid-typing, so players never get a
			# half-typed string.
			var edit := LineEdit.new()
			edit.select_all_on_focus = true
			edit.tooltip_text = "Press Enter (or click away) to save. Esc reverts. " + hint
			edit.text_submitted.connect(func(_t: String) -> void: edit.release_focus())
			edit.focus_exited.connect(func() -> void:
				if edit.text != str(_value(_model)):
					edited.emit(flag_name, {"feature_state_value": edit.text}, TOGGLE_DEBOUNCE_SEC))
			edit.gui_input.connect(func(event: InputEvent) -> void:
				if event.is_action_pressed("ui_cancel"):
					edit.text = str(_value(_model))
					edit.release_focus()
					edit.accept_event())
			_editor = edit
		_:
			var l := Label.new()
			l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			l.mouse_filter = Control.MOUSE_FILTER_PASS
			l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			UI.muted(l)
			_editor = l
	_editor.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_editor.custom_minimum_size.x = UI.px(60)
	_value_box.add_child(_editor)
	_update_editor(value)


func _update_editor(value: Variant) -> void:
	match _editor_kind:
		"bool":
			var cb := _editor as CheckBox
			cb.set_pressed_no_signal(bool(value))
			cb.text = "true" if bool(value) else "false"
		"int", "number":
			(_editor as Range).set_value_no_signal(float(str(value)) if value is String else float(value))
		"text":
			(_editor as LineEdit).text = str(value)
		_:
			var l := _editor as Label
			var served: Dictionary = _model.get("served", {})
			if _kind == "variant":
				var variant := str(served.get("variant", ""))
				l.text = (variant + " · " if not variant.is_empty() else "") + preview(served.get("value"))
				if bool(_model.get("experiment", {}).get("id", -1) >= 0):
					l.add_theme_color_override("font_color", UI.color("accent_color"))
			else:
				l.text = preview(value)
			l.tooltip_text = _readonly_tooltip(value)


func _readonly_tooltip(value: Variant) -> String:
	var why := str(_model.get("lock", ""))
	if why.is_empty():
		why = str(_model.get("readonly", ""))
	if why.is_empty():
		why = KINDS[_kind][1]
	var v := preview(value) if _kind != "variant" else "variant %s · %s" % [_model.get("served", {}).get("variant", ""), preview(_model.get("served", {}).get("value"))]
	return "%s\n\n%s" % [v.left(600), why]


func _update_tooltip(m: Dictionary, locked: bool, readonly: bool) -> void:
	var lines := PackedStringArray()
	lines.append("%s  (%s)" % [flag_name, KINDS[_kind][1].to_lower()])
	var env: Dictionary = m.get("env", {})
	if not env.is_empty():
		lines.append("%s default: %s" % [m.get("env_name", "Environment"), _describe(bool(env["enabled"]), env["value"])])
	var served: Dictionary = m.get("served", {})
	if not served.is_empty():
		var variant := str(served.get("variant", ""))
		lines.append("Served to %s: %s%s" % [m.get("who", "this identity"), _describe(bool(served.get("enabled")), served.get("value")),
				(" · variant " + variant) if not variant.is_empty() else ""])
	var e: Dictionary = m.get("experiment", {})
	if not e.is_empty():
		lines.append("Experiment #%d '%s' (%s)" % [int(e.get("id", -1)), e.get("name", ""), e.get("status", "")])
	if locked:
		lines.append("\n" + str(m["lock"]))
	elif readonly:
		lines.append("\n" + str(m["readonly"]))
	else:
		lines.append("\nThe switch turns the flag on or off for everyone in %s without an override." % m.get("env_name", "this environment"))
	var tip := "\n".join(lines)
	_name.tooltip_text = tip
	tooltip_text = tip
	if locked:
		_lock.tooltip_text = str(m["lock"])
	elif readonly:
		_switch.tooltip_text = str(m["readonly"])
	else:
		_switch.tooltip_text = "Enabled in %s (environment default). Click to turn it %s." % [m.get("env_name", "this environment"), "off" if _switch.button_pressed else "on"]


static func _step_for(s: String) -> float:
	var dot := s.find(".")
	var decimals := clampi(s.length() - dot - 1, 1, 4) if dot >= 0 else 0
	return pow(10.0, -decimals) if decimals > 0 else 1.0


static func _decimals(step: float) -> int:
	return clampi(roundi(-log(step) / log(10.0)), 0, 6)
