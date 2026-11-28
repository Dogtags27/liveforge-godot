@tool
extends VBoxContainer
## Inspector panel: bind a node's exported properties to Flagsmith remote config, then tune the
## live value from here. Running builds pick it up on their next refresh (~2 s in debug builds).
## The scene keeps its authored value; the live value lives in Flagsmith.

const S := preload("res://addons/liveforge/runtime/lf_settings.gd")
const U := preload("res://addons/liveforge/runtime/lf_util.gd")
const BIND_META := &"_liveforge_bindings"
const SUPPORTED := [TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING, TYPE_COLOR, TYPE_VECTOR2]
const PUSH_DEBOUNCE_SEC := 0.25

var _node: Node
var _undo_redo: EditorUndoRedoManager
var _admin: Node
var _rows: VBoxContainer
var _header: Button
var _status: Label
var _push_timer: Timer
var _pending: Dictionary = {}     # feature → encoded value waiting to be pushed
var _expanded := true


## Exported script properties Liveforge can bind (bool/int/float/String/Color/Vector2).
## In the editor a non-@tool script runs as a placeholder whose exported properties lack
## PROPERTY_USAGE_SCRIPT_VARIABLE, so membership is also checked against the script's own property list.
static func bindable_properties(node: Node) -> Array:
	var out := []
	var declared := {}
	var script := node.get_script() as Script
	if script:
		for sp: Dictionary in script.get_script_property_list():
			declared[sp["name"]] = true
	for p: Dictionary in node.get_property_list():
		var usage: int = p["usage"]
		var from_script: bool = usage & PROPERTY_USAGE_SCRIPT_VARIABLE or declared.has(p["name"])
		if from_script and usage & PROPERTY_USAGE_EDITOR and int(p["type"]) in SUPPORTED:
			out.append(p)
	return out


static func bindings_of(node: Node) -> Dictionary:
	var m: Variant = node.get_meta(BIND_META) if node.has_meta(BIND_META) else {}
	return (m as Dictionary).duplicate() if m is Dictionary else {}


func setup(node: Node, undo_redo: EditorUndoRedoManager, admin: Node) -> void:
	_node = node
	_undo_redo = undo_redo
	_admin = admin


func _ready() -> void:
	var s := EditorInterface.get_editor_scale()
	add_theme_constant_override("separation", int(4 * s))
	_header = Button.new()
	_header.flat = true
	_header.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_header.icon = get_theme_icon("GuiTreeArrowDown", "EditorIcons")
	_header.add_theme_color_override("font_color", get_theme_color("accent_color", "Editor"))
	_header.pressed.connect(func() -> void:
		_expanded = not _expanded
		_rows.visible = _expanded
		_header.icon = get_theme_icon("GuiTreeArrowDown" if _expanded else "GuiTreeArrowRight", "EditorIcons"))
	add_child(_header)
	_rows = VBoxContainer.new()
	add_child(_rows)
	_status = Label.new()
	_status.add_theme_font_size_override("font_size", int(11 * s))
	_status.add_theme_color_override("font_color", get_theme_color("font_readonly_color", "Editor"))
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_status)
	add_child(HSeparator.new())
	_push_timer = Timer.new()
	_push_timer.one_shot = true
	_push_timer.timeout.connect(_flush_pushes)
	add_child(_push_timer)
	_rebuild()


func _rebuild() -> void:
	for c in _rows.get_children():
		c.queue_free()
	var props := bindable_properties(_node)
	var bound := bindings_of(_node)
	_header.text = "  Liveforge · %d live-tunable · %d bound to Flagsmith" % [props.size(), bound.size()]
	if not _admin.is_ready():
		_status.text = "Bind works offline. Live tuning needs your Flagsmith admin key (Editor Settings › Liveforge › Admin Api Key) and a project id (Project Settings › Liveforge)."
	for p: Dictionary in props:
		_rows.add_child(_make_row(p, bound))


func _make_row(p: Dictionary, bound: Dictionary) -> Control:
	var s := EditorInterface.get_editor_scale()
	var prop := str(p["name"])
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", int(6 * s))
	var name_label := Label.new()
	name_label.text = prop.capitalize()
	name_label.custom_minimum_size.x = 90 * s
	name_label.tooltip_text = "Scene value: %s" % U.encode_value(_node.get(prop))
	row.add_child(name_label)
	if not bound.has(prop):
		var spacer := Control.new()
		spacer.size_flags_horizontal = SIZE_EXPAND_FILL
		row.add_child(spacer)
		var bind := Button.new()
		bind.text = "Bind"
		bind.icon = get_theme_icon("Add", "EditorIcons")
		bind.tooltip_text = "Create a Flagsmith remote-config feature for this property so you can change it in shipped builds."
		bind.pressed.connect(_ask_bind.bind(prop))
		row.add_child(bind)
		return row
	var feature := str(bound[prop])
	var tag := Label.new()
	tag.text = "⚑ " + feature
	tag.add_theme_color_override("font_color", get_theme_color("accent_color", "Editor"))
	tag.tooltip_text = "Bound to Flagsmith feature '%s'. Disable the feature to fall back to the scene value." % feature
	row.add_child(tag)
	var live := _make_live_control(p, feature)
	live.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(live)
	var unbind := Button.new()
	unbind.flat = true
	unbind.icon = get_theme_icon("Remove", "EditorIcons")
	unbind.tooltip_text = "Unbind (the Flagsmith feature is kept)."
	unbind.pressed.connect(_set_binding.bind(prop, ""))
	row.add_child(unbind)
	return row


## A control that edits the LIVE value in Flagsmith (not the scene value).
func _make_live_control(p: Dictionary, feature: String) -> Control:
	var prop := str(p["name"])
	var current: Variant = _node.get(prop)
	var ctl: Control
	match int(p["type"]):
		TYPE_INT, TYPE_FLOAT:
			var spin := EditorSpinSlider.new()
			var bounds := _range_hint(p, float(current))
			spin.min_value = bounds[0]
			spin.max_value = bounds[1]
			spin.step = bounds[2] if int(p["type"]) == TYPE_FLOAT else maxf(1.0, bounds[2])
			spin.allow_greater = true
			spin.allow_lesser = true
			spin.set_value_no_signal(float(current))
			spin.value_changed.connect(func(v: float) -> void:
				_queue_push(feature, U.encode_value(int(v) if int(p["type"]) == TYPE_INT else v)))
			ctl = spin
		TYPE_BOOL:
			var check := CheckBox.new()
			check.text = "on"
			check.set_pressed_no_signal(bool(current))
			check.toggled.connect(func(on: bool) -> void: _queue_push(feature, U.encode_value(on)))
			ctl = check
		TYPE_COLOR:
			var picker := ColorPickerButton.new()
			picker.color = current
			picker.custom_minimum_size.x = 48 * EditorInterface.get_editor_scale()
			picker.color_changed.connect(func(c: Color) -> void: _queue_push(feature, U.encode_value(c)))
			ctl = picker
		_:
			var edit := LineEdit.new()
			edit.text = U.encode_value(current)
			edit.text_submitted.connect(func(t: String) -> void: _queue_push(feature, t))
			ctl = edit
	ctl.tooltip_text = "Live value in Flagsmith. Running builds update within ~2 s (debug) / 60 s (release)."
	_load_live_value(ctl, p, feature)
	return ctl


## [min, max, step] from @export_range, or a sensible span around the current value.
func _range_hint(p: Dictionary, current: float) -> Array:
	if int(p["hint"]) == PROPERTY_HINT_RANGE:
		var parts := str(p["hint_string"]).split(",")
		if parts.size() >= 2 and parts[0].is_valid_float() and parts[1].is_valid_float():
			var step := parts[2].to_float() if parts.size() >= 3 and parts[2].is_valid_float() else 0.01
			return [parts[0].to_float(), parts[1].to_float(), step]
	var span := maxf(10.0, absf(current) * 3.0)
	return [minf(0.0, current), span, 0.01]


func _load_live_value(ctl: Control, p: Dictionary, feature: String) -> void:
	if not _admin.is_ready():
		return
	var found: Dictionary = await _admin.ensure_feature(feature, U.encode_value(_node.get(str(p["name"]))), _description(str(p["name"])))
	if not found["ok"] or not is_instance_valid(ctl):
		return
	var st: Dictionary = await _admin.get_feature_state(str(S.get_value(S.ENVIRONMENT_KEY)), int(found["id"]))
	if not st["ok"] or not is_instance_valid(ctl):
		return
	var hit: Array = U.coerce(U.normalize_number(st["value"]), _node.get(str(p["name"])))
	if not hit[0]:
		return
	if ctl is Range:
		(ctl as Range).set_value_no_signal(float(hit[1]))
	elif ctl is CheckBox:
		(ctl as CheckBox).set_pressed_no_signal(bool(hit[1]))
	elif ctl is ColorPickerButton:
		(ctl as ColorPickerButton).color = hit[1]
	elif ctl is LineEdit:
		(ctl as LineEdit).text = U.encode_value(hit[1])


func _queue_push(feature: String, encoded: String) -> void:
	_pending[feature] = encoded
	_push_timer.start(PUSH_DEBOUNCE_SEC)


func _flush_pushes() -> void:
	if not _admin.is_ready():
		_status.text = "Live tuning needs your Flagsmith admin key (Editor Settings › Liveforge › Admin Api Key) and a project id."
		return
	var batch := _pending
	_pending = {}
	var env := str(S.get_value(S.ENVIRONMENT_KEY))
	for feature: String in batch:
		var found: Dictionary = await _admin.ensure_feature(feature, batch[feature], "Bound by Liveforge.")
		if not found["ok"]:
			_status.text = "Couldn't find '%s': %s" % [feature, found["error"]]
			continue
		var res: Dictionary = await _admin.set_feature_value(env, int(found["id"]), batch[feature], true)
		if is_instance_valid(_status):
			_status.text = ("Live: %s = %s · %s" % [feature, batch[feature], Time.get_time_string_from_system()]) if res["ok"] \
					else "Push failed for '%s': %s" % [feature, res["error"]]


func _description(prop: String) -> String:
	var scene := EditorInterface.get_edited_scene_root()
	var where := scene.scene_file_path if scene else "scene"
	return "Liveforge binding: %s → %s.%s" % [where, _node.name, prop]


func _ask_bind(prop: String) -> void:
	var dialog := ConfirmationDialog.new()
	dialog.title = "Bind to Flagsmith"
	var box := VBoxContainer.new()
	var hint := Label.new()
	hint.text = "Flagsmith feature name for %s.%s:" % [_node.name, prop]
	box.add_child(hint)
	var edit := LineEdit.new()
	edit.text = U.suggest_feature_name(str(_node.name), prop)
	edit.select_all_on_focus = true
	box.add_child(edit)
	dialog.add_child(box)
	dialog.confirmed.connect(func() -> void:
		var feature := U.sanitize_feature_name(edit.text)
		if not feature.is_empty():
			_set_binding(prop, feature)
		dialog.queue_free())
	dialog.canceled.connect(dialog.queue_free)
	EditorInterface.get_base_control().add_child(dialog)
	dialog.popup_centered(Vector2i(360, 120) * EditorInterface.get_editor_scale())
	edit.grab_focus()


## feature == "" removes the binding. Undoable; marks the scene as modified.
func _set_binding(prop: String, feature: String) -> void:
	var before := bindings_of(_node)
	var after := before.duplicate()
	if feature.is_empty():
		after.erase(prop)
	else:
		after[prop] = feature
	_undo_redo.create_action("Liveforge: %s %s.%s" % ["unbind" if feature.is_empty() else "bind", _node.name, prop], UndoRedo.MERGE_DISABLE, _node)
	if after.is_empty():
		_undo_redo.add_do_method(_node, "remove_meta", BIND_META)
	else:
		_undo_redo.add_do_method(_node, "set_meta", BIND_META, after)
	if before.is_empty():
		_undo_redo.add_undo_method(_node, "remove_meta", BIND_META)
	else:
		_undo_redo.add_undo_method(_node, "set_meta", BIND_META, before)
	_undo_redo.commit_action()
	_rebuild()
	if feature.is_empty() or not _admin.is_ready():
		return
	var res: Dictionary = await _admin.ensure_feature(feature, U.encode_value(_node.get(prop)), _description(prop))
	var msg := ("created Flagsmith feature '%s'" if res.get("created", false) else "linked existing feature '%s'") % feature if res["ok"] \
			else "bound locally; Flagsmith said: %s" % res["error"]
	EditorInterface.get_editor_toaster().push_toast("Liveforge: " + msg, EditorToaster.SEVERITY_INFO if res["ok"] else EditorToaster.SEVERITY_WARNING)
	_rebuild()
