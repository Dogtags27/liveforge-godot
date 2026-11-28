extends Node2D
## Heart potion: restores one heart when you walk over it while hurt. Shown only while the
## `heart_pickups` flag is on (a candidate for a future experiment: do potions raise run completion?).

const C := preload("res://demo/patch_day/pd_const.gd")
const T_POTION := 115
const PICKUP_PX := 16.0

var collected := false
var _t := 0.0
var _sprite: Sprite2D


func _ready() -> void:
	_sprite = C.make_tile_sprite(T_POTION, 2.0)
	_sprite.position = Vector2(0, -10)
	add_child(_sprite)
	_t = randf() * TAU


func collect() -> void:
	if collected:
		return
	collected = true
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(self, "scale", Vector2(1.6, 1.6), 0.16)
	tw.tween_property(self, "modulate:a", 0.0, 0.16)
	tw.chain().tween_callback(hide)


func _process(delta: float) -> void:
	_t += delta
	_sprite.position.y = -10 + sin(_t * 3.0) * 2.0
	queue_redraw()


func _draw() -> void:
	var pulse := 0.5 + 0.5 * sin(_t * 4.0)
	draw_circle(Vector2(0, -10), 11.0 + pulse * 2.0, Color(C.RED, 0.08 + pulse * 0.05))
	draw_set_transform(Vector2(0, 4), 0.0, Vector2(1.0, 0.4))
	draw_circle(Vector2.ZERO, 6.0, Color(C.INK, 0.3))
