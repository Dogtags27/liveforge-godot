extends CanvasLayer
## Room 1 onboarding, in the two styles of the `onboarding_style` experiment (see
## experiments/onboarding/PREREGISTRATION.md). The room decides the style; this node only shows it.
##  - guided (control): a modal "How to play" panel before play, dismissed with Confirm/Enter/click.
##  - learn_by_doing: no panel; the same information as short prompts at the moment each is needed.
## `modal_open`, `modal_text` and `visible_prompts()` report exactly what is on screen (bot observation).
## On phones (`touch`, set by main.gd when the on-screen controls are on) both styles name the touch
## controls instead of keys: the same information in the same places, for both arms. Bots and
## keyboard players always get the original wording.

signal dismissed

const C := preload("res://demo/patch_day/pd_const.gd")

const TITLE := "HOW TO PLAY"
const LINE_MOVE := "Move with WASD, the arrow keys or the left stick."
const LINE_DASH := "Press SPACE to dash through danger."
const LINE_GOAL := "Grab the crystal key to open the portal on the right, then step through."
const LINE_AVOID := "Avoid the boss and spikes: you have three hearts."
const BUTTON_TEXT := "Start  [Enter]"

const P_MOVE := "WASD / stick to move"
const P_DASH := "SPACE to dash"
const P_CRYSTAL := "Grab the crystal"
const P_PORTAL := "Portal open — go!"

## Touch wording (same information as LINE_MOVE / LINE_DASH / BUTTON_TEXT / P_MOVE / P_DASH).
const LINE_MOVE_TOUCH := "Move with the stick on the left of the screen."
const LINE_DASH_TOUCH := "Tap DASH to dash through danger."
const BUTTON_TEXT_TOUCH := "Start  [tap]"
const P_MOVE_TOUCH := "Drag the left side to move"
const P_DASH_TOUCH := "Tap DASH to dash"

static var touch := false

const BOSS_NEAR_PX := 120.0
const CRYSTAL_NEAR_PX := 110.0
const IDLE_HINT_SEC := 6.0

var modal_open := false
var modal_text := ""

var _modal: Control
var _confirm_was_down := true
var _prompts := {}
var _shown := {}
var _bottom_id := ""
var _t := 0.0


func _init() -> void:
	layer = 20
	name = "Onboarding"


# --- Guided (control) ---------------------------------------------------------------------------------

func show_guided(dash_on: bool) -> void:
	var move_line := LINE_MOVE_TOUCH if touch else LINE_MOVE
	var dash_line := LINE_DASH_TOUCH if touch else LINE_DASH
	var button_text := BUTTON_TEXT_TOUCH if touch else BUTTON_TEXT
	var lines: Array[String] = [move_line]
	if dash_on:
		lines.append(dash_line)
	lines.append(LINE_GOAL)
	lines.append(LINE_AVOID)
	modal_text = "\n".join(PackedStringArray([TITLE] + lines + [button_text]))

	_modal = Control.new()
	_modal.set_anchors_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = Color(C.INK, 0.62)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed:
			_dismiss())
	_modal.add_child(dim)

	var panel := PanelContainer.new()
	var sb := C.panel_style(C.NAVY, C.STONE_LIGHT, 2, 6, Vector4(18, 12, 18, 14))
	sb.shadow_color = Color(0, 0, 0, 0.35)
	sb.shadow_size = 6
	sb.shadow_offset = Vector2(0, 3)
	panel.add_theme_stylebox_override("panel", sb)
	if touch:
		# "Start [tap]": on a phone, a tap anywhere on the panel starts too.
		panel.gui_input.connect(func(ev: InputEvent) -> void:
			if ev is InputEventMouseButton and ev.pressed:
				_dismiss())
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 7)
	var title := C.label(TITLE, 18, C.GOLD, 4)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)
	var icons := {move_line: "move", dash_line: "dash", LINE_GOAL: "goal", LINE_AVOID: "boss"}
	for line in lines:
		col.add_child(_row(icons[line], line))
	var button := Button.new()
	button.text = button_text
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", 13)
	for state in ["normal", "hover", "pressed", "focus"]:
		var bs := C.panel_style(C.GOLD if state != "hover" else Color("ffc861"), C.INK, 2, 4, Vector4(14, 4, 14, 5))
		button.add_theme_stylebox_override(state, bs)
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		button.add_theme_color_override(c, C.INK)
	button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	button.pressed.connect(_dismiss)
	col.add_child(button)
	panel.add_child(col)
	panel.custom_minimum_size = Vector2(330, 0)
	_modal.add_child(panel)
	add_child(_modal)
	# Centre after layout.
	panel.reset_size()
	panel.position = (Vector2(C.BASE_SIZE) - panel.get_combined_minimum_size()) * 0.5
	panel.resized.connect(func() -> void: panel.position = (Vector2(C.BASE_SIZE) - panel.size) * 0.5)
	panel.modulate.a = 0.0
	panel.create_tween().tween_property(panel, "modulate:a", 1.0, 0.15)

	modal_open = true
	_confirm_was_down = Input.is_action_pressed(C.A_CONFIRM)


func _row(icon: String, text: String) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var ic := Control.new()
	ic.custom_minimum_size = Vector2(34, 26)
	ic.draw.connect(_draw_icon.bind(ic, icon))
	row.add_child(ic)
	var l := C.label(text, 12, C.STONE_LIGHT)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(250, 0)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(l)
	return row


func _draw_icon(ic: Control, kind: String) -> void:
	var tex := C.TILES
	match kind:
		"move":
			ic.draw_texture_rect_region(tex, Rect2(5, -3, 24, 24), C.tile_region(C.T_PLAYER))
			ic.draw_string(ThemeDB.fallback_font, Vector2(1, 25), "STICK" if touch else "WASD", HORIZONTAL_ALIGNMENT_LEFT, -1, 8, C.SAND_LIGHT)
		"dash":
			for i in 3:
				ic.draw_texture_rect_region(tex, Rect2(2 + i * 6, 1, 22, 22), C.tile_region(C.T_PLAYER), Color(C.CYAN, 0.3 + i * 0.35) if i < 2 else Color.WHITE)
		"goal":
			var o := Vector2(9, 13)
			var pts := PackedVector2Array([o + Vector2(0, -8), o + Vector2(5, -1), o + Vector2(0, 8), o + Vector2(-5, -1)])
			ic.draw_colored_polygon(pts, C.CYAN)
			ic.draw_polyline(pts + PackedVector2Array([pts[0]]), C.INK, 1.5)
			ic.draw_string(ThemeDB.fallback_font, Vector2(15, 17), "›", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, C.SAND_LIGHT)
			ic.draw_arc(Vector2(28, 13), 5.0, 0, TAU, 12, C.ORCHID, 2.0)
		"boss":
			ic.draw_texture_rect_region(tex, Rect2(4, -2, 26, 26), C.tile_region(C.T_BOSS))


func _dismiss() -> void:
	if not modal_open:
		return
	modal_open = false
	modal_text = ""
	if _modal:
		var m := _modal
		_modal = null
		m.queue_free()
	dismissed.emit()


# --- Learn by doing -------------------------------------------------------------------------------------

func start_learn_by_doing() -> void:
	_show_prompt("move", P_MOVE_TOUCH if touch else P_MOVE, null, -1.0)


## Called every frame by the room while playing. ctx: moved, boss_dist, crystal_dist, idle,
## has_key, dash_on, crystal_screen, portal_screen.
func tick_learn_by_doing(ctx: Dictionary) -> void:
	if _prompts.has("move") and float(ctx["moved"]) >= 24.0:
		_hide_prompt("move")
	if bool(ctx["dash_on"]) and not _shown.has("dash") and float(ctx["boss_dist"]) < BOSS_NEAR_PX:
		_show_prompt("dash", P_DASH_TOUCH if touch else P_DASH, null, 3.5)
	if not bool(ctx["has_key"]) and not _shown.has("crystal") \
			and (float(ctx["crystal_dist"]) < CRYSTAL_NEAR_PX or float(ctx["idle"]) >= IDLE_HINT_SEC):
		_show_prompt("crystal", P_CRYSTAL, ctx["crystal_screen"], 5.0)
	if bool(ctx["has_key"]) and not _shown.has("portal"):
		_hide_prompt("crystal")
		_show_prompt("portal", P_PORTAL, ctx["portal_screen"], 3.5)


func visible_prompts() -> Array[String]:
	var out: Array[String] = []
	for id: String in _prompts:
		var p: Dictionary = _prompts[id]
		var node: Control = p["node"]
		if is_instance_valid(node) and node.visible and node.modulate.a >= 0.35:
			out.append(str(p["text"]))
	return out


func clear_prompts() -> void:
	for id: String in _prompts.keys():
		_hide_prompt(id)


func _show_prompt(id: String, text: String, anchor: Variant, seconds: float) -> void:
	_shown[id] = true
	if anchor == null:
		if not _bottom_id.is_empty():
			_hide_prompt(_bottom_id)
		_bottom_id = id
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", C.panel_style(Color(C.INK, 0.92), C.SAND_LIGHT, 1, 5, Vector4(10, 3, 10, 4)))
	var l := C.label(text, 13 if anchor == null else 11, C.WHITE)
	panel.add_child(l)
	panel.modulate.a = 0.0
	add_child(panel)
	panel.reset_size()
	var entry := {"node": panel, "text": text, "anchor": anchor, "left": seconds}
	_prompts[id] = entry
	_place(entry, 6.0)
	var tw := panel.create_tween()
	tw.tween_property(panel, "modulate:a", 1.0, 0.2)


func _hide_prompt(id: String) -> void:
	if not _prompts.has(id):
		return
	var entry: Dictionary = _prompts[id]
	_prompts.erase(id)
	if _bottom_id == id:
		_bottom_id = ""
	var node: Control = entry["node"]
	if not is_instance_valid(node):
		return
	var tw := node.create_tween()
	tw.tween_property(node, "modulate:a", 0.0, 0.35)
	tw.tween_callback(node.queue_free)


func _place(entry: Dictionary, rise := 0.0) -> void:
	var node: Control = entry["node"]
	var sz := node.get_combined_minimum_size()
	var pos: Vector2
	if entry["anchor"] == null:
		pos = Vector2((C.BASE_SIZE.x - sz.x) * 0.5, C.BASE_SIZE.y - 52 + rise)
	else:
		var a: Vector2 = entry["anchor"]
		pos = a + Vector2(-sz.x * 0.5, -48 + sin(_t * 4.0) * 1.5)
	pos.x = clampf(pos.x, 6, C.BASE_SIZE.x - sz.x - 6)
	pos.y = clampf(pos.y, 30, C.BASE_SIZE.y - sz.y - 6)
	node.position = pos.round()


func _process(delta: float) -> void:
	_t += delta
	if modal_open:
		var down := Input.is_action_pressed(C.A_CONFIRM)
		if down and not _confirm_was_down:
			_dismiss()
		_confirm_was_down = down
	for id: String in _prompts.keys():
		var entry: Dictionary = _prompts[id]
		_place(entry)
		var left: float = entry["left"]
		if left > 0.0:
			left -= delta
			entry["left"] = left
			if left <= 0.0:
				_hide_prompt(id)
