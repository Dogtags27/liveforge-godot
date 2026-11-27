class_name LiveforgePatchNotes
extends VBoxContainer
## Drop into any HUD: shows a short "patch note" toast whenever a player-visible Flagsmith flag
## changes while the game is running ("Patch: Boss speed 140 → 110", "Patch: Dash enabled").
## Players see live changes explained instead of things silently shifting under them.

## Flags to announce. Empty = every flag.
@export var features: PackedStringArray = []
## Human-readable names, e.g. {"boss_speed": "Boss speed"}. Defaults to the capitalised flag name.
@export var labels: Dictionary = {}
@export var duration_sec := 4.0
@export var max_visible := 3
@export var prefix := "Patch:"

var _queue_style: StyleBoxFlat


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 6)
	_queue_style = StyleBoxFlat.new()
	_queue_style.bg_color = Color(0.08, 0.09, 0.12, 0.9)
	_queue_style.border_color = Color(0.55, 0.5, 1.0, 0.8)
	_queue_style.set_border_width_all(1)
	_queue_style.set_corner_radius_all(6)
	_queue_style.set_content_margin_all(8)
	var lf := get_node_or_null("/root/Liveforge")
	if lf:
		lf.flag_changed.connect(_on_flag_changed)


func _on_flag_changed(feature: String, old_value: Variant, new_value: Variant) -> void:
	if not features.is_empty() and not (feature in features):
		return
	var label := str(labels.get(feature, feature.capitalize()))
	var lf := get_node_or_null("/root/Liveforge")
	var text: String
	if old_value == null and new_value == null and lf:
		text = "%s %s %s" % [prefix, label, "enabled" if lf.is_enabled(feature) else "disabled"]
	else:
		text = "%s %s %s → %s" % [prefix, label, _fmt(old_value), _fmt(new_value)]
	show_toast(text)


## Shows any message as a toast (also usable directly by games).
func show_toast(text: String) -> void:
	while get_child_count() >= max_visible:
		get_child(0).free()
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _queue_style)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var lbl := Label.new()
	lbl.text = text
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	panel.add_child(lbl)
	panel.modulate.a = 0.0
	add_child(panel)
	var tw := panel.create_tween()
	tw.tween_property(panel, "modulate:a", 1.0, 0.2)
	tw.tween_interval(maxf(0.5, duration_sec))
	tw.tween_property(panel, "modulate:a", 0.0, 0.4)
	tw.tween_callback(panel.queue_free)


func _fmt(v: Variant) -> String:
	if v == null:
		return "—"
	if v is float and v == floor(v):
		return str(int(v))
	var s := str(v)
	return s if s.length() <= 24 else s.left(23) + "…"
