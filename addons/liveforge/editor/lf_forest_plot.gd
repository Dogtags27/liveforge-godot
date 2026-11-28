@tool
extends Control
## Forest plot of relative lift vs control with 95% credible intervals, one row per variant.
## Marks follow the dataviz spec: 2 px whiskers with caps, a ≥ 8 px marker, a recessive zero
## baseline and grid, labels in text colours (never the mark colour), and a per-row hover tooltip.

## rows: [{label: String, lift: float, ci_low: float, ci_high: float, note: String}]
var rows: Array = []:
	set(v):
		rows = v
		update_minimum_size()
		queue_redraw()

const ROW_HEIGHT := 30.0
const AXIS_HEIGHT := 22.0
const LABEL_WIDTH := 110.0
const MARKER_RADIUS := 4.5


func _get_minimum_size() -> Vector2:
	var s := EditorInterface.get_editor_scale()
	return Vector2(240, (ROW_HEIGHT * maxi(1, rows.size()) + AXIS_HEIGHT + 8) * s)


## Symmetric, "nice" axis extent (in lift units) covering every interval and zero.
func _extent() -> float:
	var m := 0.05
	for r: Dictionary in rows:
		m = maxf(m, maxf(absf(float(r["ci_low"])), absf(float(r["ci_high"]))))
	for nice: float in [0.05, 0.1, 0.2, 0.25, 0.5, 1.0, 2.0, 5.0]:
		if m <= nice:
			return nice
	return ceilf(m)


func _x_for(v: float, left: float, width: float, ext: float) -> float:
	return left + (clampf(v, -ext, ext) + ext) / (2.0 * ext) * width


func _draw() -> void:
	var s := EditorInterface.get_editor_scale()
	var font := get_theme_font("main", "EditorFonts")
	var fsize := maxi(8, roundi(get_theme_font_size("main_size", "EditorFonts") * 0.86))
	var text := get_theme_color("font_color", "Editor")
	var muted := get_theme_color("font_readonly_color", "Editor")
	var mark := get_theme_color("accent_color", "Editor")
	var grid := Color(muted, 0.25)
	var ext := _extent()
	# Room for the outermost axis labels, and a label column only as wide as the variant names.
	var half_edge := font.get_string_size("+%d%%" % roundi(ext * 100.0), HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x / 2.0 + 2.0 * s
	var label_w := 0.0
	for r: Dictionary in rows:
		label_w = maxf(label_w, font.get_string_size(str(r["label"]), HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x)
	var left := maxf(half_edge, clampf(label_w + 10.0 * s, 40.0 * s, LABEL_WIDTH * s))
	var right := maxf(12.0 * s, half_edge)
	var width := maxf(40.0, size.x - left - right)
	var plot_bottom := ROW_HEIGHT * s * maxi(1, rows.size())

	# Grid + axis labels at -ext, -ext/2, 0, +ext/2, +ext.
	for i in 5:
		var v := -ext + i * ext / 2.0
		var x := _x_for(v, left, width, ext)
		draw_line(Vector2(x, 0), Vector2(x, plot_bottom), muted if is_zero_approx(v) else grid, (1.5 if is_zero_approx(v) else 1.0) * s)
		var label := "0" if is_zero_approx(v) else ("%s%d%%" % ["+" if v > 0 else "−", roundi(absf(v) * 100.0)])
		var tw := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x
		draw_string(font, Vector2(x - tw / 2.0, plot_bottom + 14 * s), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, muted)

	if rows.is_empty():
		draw_string(font, Vector2(left, ROW_HEIGHT * s * 0.6), "Collecting data…", HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, muted)
		return

	for i in rows.size():
		var r: Dictionary = rows[i]
		var cy := (i + 0.5) * ROW_HEIGHT * s
		draw_string(font, Vector2(0, cy + fsize * 0.35), str(r["label"]), HORIZONTAL_ALIGNMENT_LEFT, left - 8 * s, fsize, text)
		var x0 := _x_for(float(r["ci_low"]), left, width, ext)
		var x1 := _x_for(float(r["ci_high"]), left, width, ext)
		var xm := _x_for(float(r["lift"]), left, width, ext)
		var cap := 5.0 * s
		draw_line(Vector2(x0, cy), Vector2(x1, cy), mark, 2.0 * s, true)
		draw_line(Vector2(x0, cy - cap), Vector2(x0, cy + cap), mark, 2.0 * s, true)
		draw_line(Vector2(x1, cy - cap), Vector2(x1, cy + cap), mark, 2.0 * s, true)
		# 2 px surface ring keeps the marker legible over the whisker and grid.
		draw_circle(Vector2(xm, cy), (MARKER_RADIUS + 2.0) * s, get_theme_color("base_color", "Editor"))
		draw_circle(Vector2(xm, cy), MARKER_RADIUS * s, mark)


func _get_tooltip(at_position: Vector2) -> String:
	var s := EditorInterface.get_editor_scale()
	var i := int(at_position.y / (ROW_HEIGHT * s))
	if i < 0 or i >= rows.size():
		return ""
	var r: Dictionary = rows[i]
	return "%s\nLift vs control: %s\n95%% credible interval: %s to %s\n%s" % [
		r["label"], _pct(r["lift"]), _pct(r["ci_low"]), _pct(r["ci_high"]), r.get("note", "")]


func _pct(v: float) -> String:
	return "%s%.1f%%" % ["+" if v >= 0.0 else "−", absf(v) * 100.0]
