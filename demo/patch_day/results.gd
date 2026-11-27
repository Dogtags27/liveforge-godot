extends CanvasLayer
## Results card after room 1: time, deaths, and "play again" (a practice run with no events).

signal again_requested

const C := preload("res://demo/patch_day/pd_const.gd")
const LiveEvent := preload("res://demo/patch_day/live_event.gd")

var seconds := 0.0
var deaths := 0
var _confirm_was_down := true
var _hint: Label
var _t := 0.0


func _ready() -> void:
	layer = 30
	var dim := ColorRect.new()
	dim.color = Color(C.INK, 0.7)
	dim.size = Vector2(C.BASE_SIZE)
	add_child(dim)
	var panel := PanelContainer.new()
	var sb := C.panel_style(C.NAVY, C.GOLD, 2, 6, Vector4(26, 14, 26, 16))
	sb.shadow_color = Color(0, 0, 0, 0.35)
	sb.shadow_size = 6
	panel.add_theme_stylebox_override("panel", sb)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	var title := C.label("ROOM 1 CLEARED", 22, C.GOLD, 6)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)
	var m := int(seconds) / 60
	var stats := C.label("Time  %d:%04.1f      Deaths  %d" % [m, fmod(seconds, 60.0), deaths], 14, C.SAND_LIGHT)
	stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(stats)
	var event := LiveEvent.current()
	if not event.is_empty():
		var line := "LIVE EVENT  ·  %s" % event["title"]
		if not str(event["banner"]).is_empty():
			line += "\n" + str(event["banner"])
		var ev := C.label(line, 12, C.GOLD, 4)
		ev.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(ev)
	var thanks := C.label("Thanks for playing Patch Day.\nThe boss's speed, your speed and the dash are tuned live\nfrom a self-hosted Flagsmith with Liveforge.", 10, C.STONE_LIGHT)
	thanks.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(thanks)
	_hint = C.label("Press ENTER to play again", 12, C.WHITE)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_hint)
	panel.add_child(col)
	add_child(panel)
	panel.reset_size()
	panel.position = ((Vector2(C.BASE_SIZE) - panel.get_combined_minimum_size()) * 0.5).round()
	panel.modulate.a = 0.0
	panel.create_tween().tween_property(panel, "modulate:a", 1.0, 0.25)
	_confirm_was_down = Input.is_action_pressed(C.A_CONFIRM)


func _process(delta: float) -> void:
	_t += delta
	_hint.modulate.a = 0.55 + 0.45 * sin(_t * 3.5)
	var down := Input.is_action_pressed(C.A_CONFIRM)
	if down and not _confirm_was_down:
		again_requested.emit()
	_confirm_was_down = down
