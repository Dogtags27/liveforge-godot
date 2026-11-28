extends RefCounted
## Patch Day's UI kit: the pixel display font, chunky buttons (keyboard and mouse), cards and titles,
## so every screen looks like the same game. Display text uses Press Start 2P (SIL OFL, see
## art/fonts/OFL.txt); longer reading text keeps the default font for legibility.

const C := preload("res://demo/patch_day/pd_const.gd")
const Sfx := preload("res://demo/patch_day/sfx.gd")
const Web := preload("res://demo/patch_day/web.gd")
const PIXEL_FONT := preload("res://demo/patch_day/art/fonts/PressStart2P-Regular.ttf")
const YELLOW := Color("ffff55")


## A label in the pixel font (sizes in multiples of 8 stay crisp).
static func pixel(text: String, size: int, color: Color, outline := 0) -> Label:
	var l := C.label(text, size, color, outline)
	l.add_theme_font_override("font", PIXEL_FONT)
	return l


## A chunky button. kind: "primary" (gold), "secondary" (stone) or "ghost" (text only).
static func button(text: String, kind := "secondary", min_width := 200.0) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_ALL
	# Thumbs need bigger targets than mouse pointers.
	var tall := Web.touch_mode()
	b.custom_minimum_size = Vector2(min_width, (40 if tall else 34) if kind != "ghost" else (32 if tall else 22))
	b.add_theme_font_override("font", PIXEL_FONT)
	b.add_theme_font_size_override("font_size", 10 if kind != "ghost" else 8)
	var face: Color
	var ink: Color
	match kind:
		"primary":
			face = C.GOLD
			ink = C.INK
		"ghost":
			face = Color(0, 0, 0, 0)
			ink = C.STONE_LIGHT
		_:
			face = C.SLATE
			ink = C.WHITE
	for state: String in ["normal", "hover", "pressed", "focus", "disabled"]:
		b.add_theme_stylebox_override(state, _face(face, state, kind == "ghost"))
	b.add_theme_color_override("font_color", ink)
	b.add_theme_color_override("font_hover_color", ink if kind != "ghost" else C.WHITE)
	b.add_theme_color_override("font_pressed_color", ink)
	b.add_theme_color_override("font_focus_color", ink if kind != "ghost" else C.WHITE)
	b.mouse_entered.connect(func() -> void:
		b.grab_focus())
	b.focus_entered.connect(func() -> void: Sfx.play("hover"))
	b.pressed.connect(func() -> void: Sfx.play("ui"))
	return b


static func _face(face: Color, state: String, ghost: bool) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.anti_aliasing = false
	sb.set_corner_radius_all(3)
	if ghost:
		sb.bg_color = Color(C.WHITE, 0.08) if state in ["hover", "focus"] else Color(0, 0, 0, 0)
		sb.content_margin_left = 8
		sb.content_margin_right = 8
		return sb
	var c := face
	match state:
		"hover", "focus":
			c = face.lightened(0.18)
		"pressed":
			c = face.darkened(0.12)
		"disabled":
			c = face.darkened(0.45)
	sb.bg_color = c
	sb.border_color = C.INK
	sb.set_border_width_all(2)
	# A thick darker bottom edge reads as a raised block; pressed sinks it.
	sb.border_width_bottom = 2 if state == "pressed" else 5
	sb.content_margin_top = 4 if state != "pressed" else 7
	sb.content_margin_bottom = 4
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	if state in ["hover", "focus"]:
		sb.shadow_color = Color(C.GOLD, 0.35) if face != C.GOLD else Color(C.WHITE, 0.35)
		sb.shadow_size = 3
	return sb


## The card all overlays sit on: dark navy, gold rim, soft shadow.
static func card(pad := Vector4(22, 16, 22, 16), rim := C.GOLD) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := C.panel_style(Color(C.NAVY, 0.97), rim, 2, 6, pad)
	sb.shadow_color = Color(0, 0, 0, 0.4)
	sb.shadow_size = 8
	p.add_theme_stylebox_override("panel", sb)
	return p


## Centres `node` on the base screen (call after it is in the tree and sized).
static func center(node: Control, offset := Vector2.ZERO) -> void:
	node.reset_size()
	node.position = ((Vector2(C.BASE_SIZE) - node.size) * 0.5 + offset).round()


## A full-screen dim layer that swallows clicks behind an overlay.
static func dim(alpha := 0.72) -> ColorRect:
	var r := ColorRect.new()
	r.color = Color(C.INK, alpha)
	r.size = Vector2(C.BASE_SIZE)
	r.mouse_filter = Control.MOUSE_FILTER_STOP
	return r


## Wires up/down focus between buttons in order (wrapping) and focuses the first.
static func chain_focus(buttons: Array) -> void:
	for i in buttons.size():
		var b: Control = buttons[i]
		b.focus_neighbor_bottom = b.get_path_to(buttons[(i + 1) % buttons.size()])
		b.focus_neighbor_top = b.get_path_to(buttons[(i - 1 + buttons.size()) % buttons.size()])
	if not buttons.is_empty():
		(buttons[0] as Control).grab_focus.call_deferred()
