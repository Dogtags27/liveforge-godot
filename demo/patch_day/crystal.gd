extends Node2D
## The crystal key: a bobbing, glowing gem. Hidden once collected (the observation reads `visible`).

const C := preload("res://demo/patch_day/pd_const.gd")

var collected := false
var _t := 0.0


func collect() -> void:
	if collected:
		return
	collected = true
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(self, "scale", Vector2(1.8, 1.8), 0.18)
	tw.tween_property(self, "modulate:a", 0.0, 0.18)
	tw.chain().tween_callback(hide)


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


func _draw() -> void:
	var bob := sin(_t * 3.0) * 2.5
	var pulse := 0.5 + 0.5 * sin(_t * 4.0)
	draw_set_transform(Vector2(0, 8), 0.0, Vector2(1.0, 0.4))
	draw_circle(Vector2.ZERO, 7.0 - bob * 0.4, Color(C.INK, 0.3))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var o := Vector2(0, -8 + bob)
	draw_circle(o, 15.0 + pulse * 3.0, Color(C.CYAN, 0.10 + pulse * 0.06))
	draw_circle(o, 9.0, Color(C.CYAN, 0.12))
	var top := o + Vector2(0, -11)
	var right := o + Vector2(7, -2)
	var bottom := o + Vector2(0, 10)
	var left := o + Vector2(-7, -2)
	var mid := o + Vector2(0, -2)
	draw_colored_polygon(PackedVector2Array([top, right, bottom, left]), C.BLUE)
	draw_colored_polygon(PackedVector2Array([top, mid, left]), C.CYAN)
	draw_colored_polygon(PackedVector2Array([top, right, mid]), Color("8ff8ff"))
	draw_colored_polygon(PackedVector2Array([left, mid, bottom]), C.DEEP_BLUE.lerp(C.BLUE, 0.4))
	draw_polyline(PackedVector2Array([top, right, bottom, left, top]), C.INK, 2.0)
	# Sparkle.
	var s := 2.0 + pulse * 2.0
	var sp := o + Vector2(5, -9)
	draw_line(sp - Vector2(s, 0), sp + Vector2(s, 0), Color(C.WHITE, 0.9), 1.0)
	draw_line(sp - Vector2(0, s), sp + Vector2(0, s), Color(C.WHITE, 0.9), 1.0)
