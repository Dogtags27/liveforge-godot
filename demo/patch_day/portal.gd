extends Node2D
## The exit portal: a stone arch, locked (barred, padlock) until the crystal is collected, then a
## swirling gate. `is_open` mirrors what is drawn, so the bot observation can read it.

const C := preload("res://demo/patch_day/pd_const.gd")

var is_open := false
var _t := 0.0
var _open_anim := 0.0
var _nudge := 0.0


func open() -> void:
	is_open = true


## A "clunk" when the player touches it while locked (visual only, no text).
func nudge() -> void:
	if _nudge <= 0.0:
		_nudge = 0.3


func _process(delta: float) -> void:
	_t += delta
	_nudge = maxf(0.0, _nudge - delta)
	if is_open:
		_open_anim = minf(1.0, _open_anim + delta * 2.5)
	queue_redraw()


func _arch(r: float, top_y: float, bottom_y: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 13:
		var a := PI + PI * float(i) / 12.0
		pts.append(Vector2(cos(a) * r, top_y + sin(a) * r))
	pts.append(Vector2(r, bottom_y))
	pts.append(Vector2(-r, bottom_y))
	return pts


func _draw() -> void:
	var shake := sin(_nudge * 80.0) * 2.0 * (_nudge / 0.3)
	draw_set_transform(Vector2(shake, 0), 0.0, Vector2.ONE)
	draw_colored_polygon(_arch(16.0, -18.0, 14.0), C.INK)
	draw_colored_polygon(_arch(14.0, -18.0, 13.0), C.STONE)
	draw_colored_polygon(_arch(14.0, -18.0, 13.0).slice(0, 7) + PackedVector2Array([Vector2(0, 13), Vector2(-14, 13)]), C.STONE_LIGHT)
	draw_colored_polygon(_arch(10.0, -18.0, 13.0), C.INK)
	var inner := _arch(9.0, -18.0, 12.0)
	if _open_anim <= 0.0:
		draw_colored_polygon(inner, C.NAVY)
		for x: float in [-5.0, 0.0, 5.0]:
			draw_line(Vector2(x, -25), Vector2(x, 12), C.SLATE, 2.0)
		# Padlock.
		draw_rect(Rect2(-5, -6, 10, 8), C.GOLD)
		draw_rect(Rect2(-5, -6, 10, 8), C.INK, false, 1.0)
		draw_arc(Vector2(0, -6), 3.5, PI, TAU, 8, C.GOLD, 2.0)
		draw_rect(Rect2(-1, -4, 2, 3), C.INK)
	else:
		var k := _open_anim
		draw_colored_polygon(inner, C.PLUM.lerp(C.MAGENTA, 0.4 * k))
		for i in 4:
			var ph := _t * (2.0 + i * 0.6) + i * 1.3
			var rr := (8.0 - i * 1.8) * k
			draw_set_transform(Vector2(shake, -4 + sin(ph) * 1.5), ph * 0.5, Vector2(1.0, 1.6))
			draw_arc(Vector2.ZERO, rr, ph, ph + PI * 1.3, 12, C.ORCHID.lerp(C.WHITE, i * 0.2), 1.5)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		var glow := 0.5 + 0.5 * sin(_t * 5.0)
		draw_circle(Vector2(0, -4), 22.0 + glow * 4.0, Color(C.ORCHID, 0.10 * k))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
