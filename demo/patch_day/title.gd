extends CanvasLayer
## Home screen: a living dungeon panorama, a chunky logo with a Minecraft-style yellow splash line,
## and big buttons: Play, Stats, Sound, Quit (desktop only).
##
## It deliberately shows no controls or goal (no "crystal", no "portal"): that information belongs to
## the onboarding tested in room 1. The same goes for the splash lines (splash.gd) and the stats panel,
## which only shows numbers to players who already finished a room.

signal start_requested
signal quit_requested

const C := preload("res://demo/patch_day/pd_const.gd")
const UI := preload("res://demo/patch_day/ui.gd")
const Art := preload("res://demo/patch_day/art.gd")
const Sfx := preload("res://demo/patch_day/sfx.gd")
const Diorama := preload("res://demo/patch_day/diorama.gd")
const Splash := preload("res://demo/patch_day/splash.gd")
const LiveEvent := preload("res://demo/patch_day/live_event.gd")
const Progress := preload("res://demo/patch_day/progress.gd")
const Web := preload("res://demo/patch_day/web.gd")
const VERSION := "Patch Day 0.3"

## Set by main.gd before add_child (Progress dictionary).
var stats: Dictionary = {}

var _t := 0.0
var _logo: Control
var _splash_text := ""
var _menu: VBoxContainer
var _sound: Button
var _full: Button
var _event_badge: PanelContainer
var _event_label: Label
var _stats_layer: Control
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	layer = 20
	_rng.randomize()
	if stats.is_empty():
		stats = Progress.blank()
	add_child(Diorama.new())
	var top_shade := ColorRect.new()
	top_shade.color = Color(C.INK, 0.35)
	top_shade.size = Vector2(C.BASE_SIZE.x, 118)
	top_shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(top_shade)

	_logo = Control.new()
	_logo.size = Vector2(C.BASE_SIZE)
	_logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_logo.draw.connect(_draw_logo)
	add_child(_logo)
	_new_splash()

	_menu = VBoxContainer.new()
	_menu.add_theme_constant_override("separation", 8)
	var play := UI.button("PLAY", "primary", 220)
	play.custom_minimum_size.y = 40
	play.add_theme_font_size_override("font_size", 14)
	play.pressed.connect(func() -> void: start_requested.emit())
	var stats_button := UI.button("STATS", "secondary", 220)
	stats_button.pressed.connect(_open_stats)
	_sound = UI.button("", "secondary", 220)
	_sound.pressed.connect(_toggle_sound)
	_update_sound()
	var buttons: Array = [play, stats_button, _sound]
	for b: Button in buttons:
		_menu.add_child(b)
	if Web.is_web() and Web.can_fullscreen():
		# Browsers: full screen instead of Quit (a tap, which browsers require).
		_full = UI.button("FULL SCREEN", "secondary", 220)
		_full.pressed.connect(func() -> void:
			Web.set_fullscreen(not Web.is_fullscreen())
			_full.text = "EXIT FULL SCREEN" if _full.text == "FULL SCREEN" else "FULL SCREEN")
		_menu.add_child(_full)
		buttons.append(_full)
	if not OS.has_feature("web") and not OS.has_feature("mobile"):
		var quit := UI.button("QUIT", "secondary", 220)
		quit.custom_minimum_size.y = 28
		quit.pressed.connect(func() -> void: quit_requested.emit())
		_menu.add_child(quit)
		buttons.append(quit)
	var backdrop := PanelContainer.new()
	backdrop.add_theme_stylebox_override("panel", C.panel_style(Color(C.INK, 0.55), Color(C.INK, 0.0), 0, 8, Vector4(14, 12, 14, 12)))
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop.add_child(_menu)
	add_child(backdrop)
	UI.center(backdrop, Vector2(0, 56))
	UI.chain_focus(buttons)

	var version := C.label(VERSION, 9, Color(C.STONE_LIGHT, 0.8), 3)
	version.position = Vector2(8, C.BASE_SIZE.y - 18)
	add_child(version)
	var credit := C.label("Kenney art  ·  Gradium voices  ·  Liveforge × Flagsmith", 9, Color(C.STONE_LIGHT, 0.8), 3)
	credit.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	credit.size = Vector2(500, 14)
	credit.position = Vector2(C.BASE_SIZE.x - 508, C.BASE_SIZE.y - 18)
	add_child(credit)

	_event_badge = PanelContainer.new()
	_event_badge.add_theme_stylebox_override("panel", C.panel_style(C.GOLD, C.INK, 2, 4, Vector4(8, 4, 8, 3)))
	_event_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_event_label = UI.pixel("", 8, C.INK)
	_event_badge.add_child(_event_label)
	_event_badge.position = Vector2(10, 10)
	_event_badge.visible = false
	add_child(_event_badge)
	Liveforge.flags_ready.connect(_on_flags)
	Liveforge.flags_updated.connect(_on_flags_updated)
	_on_flags()


func _on_flags_updated(_changed: PackedStringArray) -> void:
	_on_flags()


func _on_flags() -> void:
	if not is_inside_tree():
		return
	var event := LiveEvent.current()
	_event_badge.visible = not event.is_empty()
	if not event.is_empty():
		_event_label.text = "LIVE EVENT: %s" % str(event["title"]).to_upper()


func _new_splash() -> void:
	var event := LiveEvent.current()
	_splash_text = Splash.pick(Liveforge.get_json("splash_texts", []), str(event.get("title", "")), _rng)


func _process(delta: float) -> void:
	_t += delta
	_logo.queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and _stats_layer != null:
		_close_stats()
		get_viewport().set_input_as_handled()


# --- Logo and splash -------------------------------------------------------------------------------

func _draw_logo() -> void:
	var font := UI.PIXEL_FONT
	var text := "PATCH DAY"
	var size := 40
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var bob := sin(_t * 1.6) * 2.0
	var base := Vector2((C.BASE_SIZE.x - w) * 0.5, 74 + bob)
	# Extruded block letters: dark layers stepping down, then the gold face with an ink outline.
	for i in range(6, 0, -1):
		_logo.draw_string(font, base + Vector2(i * 0.5, i), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, C.BROWN.darkened(0.15 * (6 - i) / 6.0))
	_logo.draw_string_outline(font, base, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 6, C.INK)
	_logo.draw_string(font, base, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, C.GOLD)
	_logo.draw_string(font, base + Vector2(0, -2), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(C.SAND_LIGHT, 0.35))
	var sub := "A LIVEFORGE ADVENTURE"
	var sw := font.get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x
	_logo.draw_string_outline(font, Vector2((C.BASE_SIZE.x - sw) * 0.5, 96 + bob), sub, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, 4, C.INK)
	_logo.draw_string(font, Vector2((C.BASE_SIZE.x - sw) * 0.5, 96 + bob), sub, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, C.STONE_LIGHT)
	# Splash: tilted, pulsing yellow line at the logo's corner.
	var pulse := 1.0 + 0.07 * absf(sin(_t * PI * 1.8))
	var ss := font.get_string_size(_splash_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 8)
	_logo.draw_set_transform(Vector2(base.x + w - 6, base.y + 8), -0.32, Vector2(pulse, pulse))
	_logo.draw_string(font, Vector2(-ss.x * 0.5 + 1, 1), _splash_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color(0.25, 0.25, 0.0))
	_logo.draw_string(font, Vector2(-ss.x * 0.5, 0), _splash_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, UI.YELLOW)
	_logo.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


# --- Sound ------------------------------------------------------------------------------------------

func _toggle_sound() -> void:
	Sfx.set_muted(not Sfx.is_muted())
	_update_sound()


func _update_sound() -> void:
	_sound.text = "SOUND: OFF" if Sfx.is_muted() else "SOUND: ON"


# --- Stats ------------------------------------------------------------------------------------------

func _open_stats() -> void:
	if _stats_layer != null:
		return
	_stats_layer = Control.new()
	_stats_layer.size = Vector2(C.BASE_SIZE)
	_stats_layer.add_child(UI.dim(0.6))
	var card := UI.card(Vector4(24, 18, 24, 16))
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	var head := UI.pixel("YOUR STATS", 16, C.GOLD, 4)
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(head)
	if Progress.has_played(stats):
		var grid := GridContainer.new()
		grid.columns = 3
		grid.add_theme_constant_override("h_separation", 10)
		grid.add_theme_constant_override("v_separation", 10)
		var best := float(stats["best_run_seconds"])
		for tile: Array in [
			[str(stats["runs_completed"]), "runs finished"],
			[_fmt_time(best) if best > 0.0 else "--", "best run"],
			[str(stats["best_score"]), "best score"],
			[str(stats["rooms_cleared"]), "rooms cleared"],
			["%d/12" % Progress.total_stars(stats), "stars"],
			[str(stats["deaths"]), "oopses"],
		]:
			grid.add_child(_stat_tile(tile[0], tile[1]))
		col.add_child(grid)
	else:
		var none := C.label("No adventures yet!\nPress Play and make some history.", 13, C.STONE_LIGHT)
		none.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(none)
	var back := UI.button("BACK", "secondary", 160)
	back.pressed.connect(_close_stats)
	var row := CenterContainer.new()
	row.add_child(back)
	col.add_child(row)
	card.add_child(col)
	_stats_layer.add_child(card)
	add_child(_stats_layer)
	UI.center(card)
	card.pivot_offset = card.size * 0.5
	card.scale = Vector2(0.9, 0.9)
	card.create_tween().tween_property(card, "scale", Vector2.ONE, 0.12)
	back.grab_focus()


func _stat_tile(value: String, label: String) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", C.panel_style(Color(C.INK, 0.6), Color(C.SLATE, 0.8), 1, 4, Vector4(10, 8, 10, 8)))
	p.custom_minimum_size = Vector2(118, 0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	var big := UI.pixel(value, 14, C.GOLD, 0)
	big.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var small := C.label(label, 11, C.STONE_LIGHT)
	small.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(big)
	v.add_child(small)
	p.add_child(v)
	return p


func _close_stats() -> void:
	if _stats_layer == null:
		return
	_stats_layer.queue_free()
	_stats_layer = null
	(_menu.get_child(1) as Button).grab_focus()


static func _fmt_time(s: float) -> String:
	return "%d:%04.1f" % [int(s) / 60, fmod(s, 60.0)]
