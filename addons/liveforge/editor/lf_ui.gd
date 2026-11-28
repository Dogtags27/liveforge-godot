@tool
extends RefCounted
## Theme helpers shared by the Liveforge dock panels. Every colour, icon, font and size comes from
## the editor theme and editor scale, so the dock follows light/dark themes, custom accent colours
## and HiDPI without shipping any assets.

const SPINNER_FRAMES := 8
const SPINNER_FRAME_SEC := 0.1


static func scale() -> float:
	return EditorInterface.get_editor_scale()


static func px(v: float) -> int:
	return int(round(v * scale()))


static func color(name: String) -> Color:
	return EditorInterface.get_editor_theme().get_color(name, "Editor")


static func icon(name: String) -> Texture2D:
	var t := EditorInterface.get_editor_theme()
	return t.get_icon(name, "EditorIcons") if t.has_icon(name, "EditorIcons") else null


static func font(name := "main") -> Font:
	return EditorInterface.get_editor_theme().get_font(name, "EditorFonts")


## The editor's main font size (already includes the editor scale and the user's font setting).
static func font_size() -> int:
	return EditorInterface.get_editor_theme().get_font_size("main_size", "EditorFonts")


static func small_font_size() -> int:
	return maxi(8, roundi(font_size() * 0.86))


static func badge_font_size() -> int:
	return maxi(8, roundi(font_size() * 0.78))


static func muted(label: Control) -> void:
	label.add_theme_color_override("font_color", color("font_readonly_color"))


static func small(label: Control) -> void:
	label.add_theme_font_size_override("font_size", small_font_size())


static func bold(label: Control) -> void:
	label.add_theme_font_override("font", font("bold"))


## Rounded, tinted chip (status pill, badge). The Label is the PanelContainer's only child.
static func chip(text: String, tint: Color, tooltip := "", small_text := true) -> PanelContainer:
	var p := PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_PASS
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var style := StyleBoxFlat.new()
	style.set_corner_radius_all(px(3))
	style.content_margin_left = px(5)
	style.content_margin_right = px(5)
	style.content_margin_top = 0
	style.content_margin_bottom = 0
	p.add_theme_stylebox_override("panel", style)
	var l := Label.new()
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	if small_text:
		l.add_theme_font_size_override("font_size", badge_font_size())
	p.add_child(l)
	set_chip(p, text, tint)
	p.tooltip_text = tooltip
	return p


## A rounder, slightly larger chip for header status (connection, environment, verdict).
static func pill(text: String, tint: Color, tooltip := "") -> PanelContainer:
	var p := chip(text, tint, tooltip)
	var style := p.get_theme_stylebox("panel") as StyleBoxFlat
	style.set_corner_radius_all(px(10))
	style.content_margin_left = px(8)
	style.content_margin_right = px(8)
	style.content_margin_top = px(1)
	style.content_margin_bottom = px(1)
	small(p.get_child(0) as Label)
	return p


static func set_chip(p: PanelContainer, text: String, tint: Color) -> void:
	var l := p.get_child(0) as Label
	l.text = text
	l.add_theme_color_override("font_color", tint)
	(p.get_theme_stylebox("panel") as StyleBoxFlat).bg_color = Color(tint, 0.16)


## A chip that is also a button (for example an experiment badge that opens the Experiments tab).
static func chip_button(text: String, tint: Color, tooltip: String) -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tooltip
	b.focus_mode = Control.FOCUS_NONE
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_size_override("font_size", badge_font_size())
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(state, tint)
	for state: String in ["normal", "hover", "pressed", "focus"]:
		var style := StyleBoxFlat.new()
		style.set_corner_radius_all(px(3))
		style.content_margin_left = px(5)
		style.content_margin_right = px(5)
		style.content_margin_top = 0
		style.content_margin_bottom = 0
		style.bg_color = Color(tint, 0.28 if state == "hover" else 0.16)
		if state == "focus":
			style.draw_center = false
		b.add_theme_stylebox_override(state, style)
	return b


## A tinted banner: icon, wrapping message and an optional action button.
static func banner(icon_name: String, tint: Color, message: String, action_text := "", action: Callable = Callable(), tooltip := "") -> PanelContainer:
	var p := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(tint, 0.12)
	style.border_color = Color(tint, 0.45)
	style.border_width_left = px(3)
	style.set_corner_radius_all(px(4))
	style.content_margin_left = px(8)
	style.content_margin_right = px(6)
	style.content_margin_top = px(5)
	style.content_margin_bottom = px(5)
	p.add_theme_stylebox_override("panel", style)
	p.tooltip_text = tooltip
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", px(6))
	p.add_child(row)
	var ic := TextureRect.new()
	ic.texture = icon(icon_name)
	ic.modulate = tint
	ic.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(ic)
	var l := Label.new()
	l.text = message
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.custom_minimum_size.x = px(120)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_PASS
	l.tooltip_text = tooltip
	small(l)
	row.add_child(l)
	if not action_text.is_empty():
		var b := Button.new()
		b.text = action_text
		b.tooltip_text = tooltip
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		small(b)
		b.pressed.connect(action)
		row.add_child(b)
	return p


static func spacer() -> Control:
	var c := Control.new()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


static func icon_button(icon_name: String, tooltip: String, callback: Callable, text := "") -> Button:
	var b := Button.new()
	b.icon = icon(icon_name)
	b.text = text
	b.flat = true
	b.tooltip_text = tooltip
	b.pressed.connect(callback)
	return b


## "12 s ago" / "3 min ago" for a Unix timestamp (0 = never).
static func ago(unix: float) -> String:
	if unix <= 0.0:
		return "never"
	var d := maxf(0.0, Time.get_unix_time_from_system() - unix)
	if d < 5.0:
		return "just now"
	if d < 60.0:
		return "%d s ago" % int(d)
	if d < 3600.0:
		return "%d min ago" % int(d / 60.0)
	return "%d h ago" % int(d / 3600.0)


## Opens an editor dialog through its main-menu item (there is no direct API), filters it to
## `filter` and selects the first matching section. Returns false if the menu item is missing.
static func open_editor_dialog(item_text: String, dialog_class: String, filter := "") -> bool:
	var base := EditorInterface.get_base_control()
	for node: Node in base.find_children("*", "PopupMenu", true, false):
		var menu := node as PopupMenu
		for i in menu.item_count:
			if menu.get_item_text(i) == item_text:
				menu.id_pressed.emit(menu.get_item_id(i))
				if not filter.is_empty():
					_filter_dialog.call_deferred(dialog_class, filter)
				return true
	return false


static func _filter_dialog(dialog_class: String, filter: String) -> void:
	for dialog: Node in EditorInterface.get_base_control().find_children("*", dialog_class, true, false):
		for node: Node in dialog.find_children("*", "LineEdit", true, false):
			var edit := node as LineEdit
			if edit.is_visible_in_tree() and edit.placeholder_text.to_lower().contains("filter"):
				edit.text = filter
				edit.text_changed.emit(filter)
				_select_first_section.call_deferred(dialog)
				return


## The sectioned inspector shows properties only once a section is selected.
static func _select_first_section(dialog: Node) -> void:
	for node: Node in dialog.find_children("*", "Tree", true, false):
		var tree := node as Tree
		var root := tree.get_root() if tree.is_visible_in_tree() else null
		var first := root.get_first_child() if root else null
		if first:
			first.select(0)
			return


static func open_editor_settings() -> bool:
	return open_editor_dialog("Editor Settings...", "EditorSettingsDialog", "liveforge")


static func open_project_settings() -> bool:
	return open_editor_dialog("Project Settings...", "ProjectSettingsEditor", "liveforge")
