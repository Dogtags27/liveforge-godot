extends Node2D
## Sprint potion ("S"): a green bottle. Walking over it makes the hero sprint for SECONDS; it comes
## back RESPAWN_SEC later, so hard rooms can plan around it.

const C := preload("res://demo/patch_day/pd_const.gd")
const T_POTION := 114
const PICKUP_PX := 16.0
const SECONDS := 5.0
const RESPAWN_SEC := 9.0
const GREEN := Color("5ac54f")

var collected := false
var _back_in := 0.0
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
	_back_in = RESPAWN_SEC
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(self, "scale", Vector2(1.6, 1.6), 0.16)
	tw.tween_property(self, "modulate:a", 0.0, 0.16)


func _process(delta: float) -> void:
	_t += delta
	if collected:
		_back_in -= delta
		if _back_in <= 0.0:
			collected = false
			scale = Vector2.ONE
			var tw := create_tween()
			tw.tween_property(self, "modulate:a", 1.0, 0.3)
	_sprite.position.y = -10 + sin(_t * 3.5) * 2.0
	queue_redraw()


func _draw() -> void:
	if collected:
		return
	var pulse := 0.5 + 0.5 * sin(_t * 5.0)
	draw_circle(Vector2(0, -10), 11.0 + pulse * 2.5, Color(GREEN, 0.1 + pulse * 0.08))
	draw_set_transform(Vector2(0, 4), 0.0, Vector2(1.0, 0.4))
	draw_circle(Vector2.ZERO, 6.0, Color(C.INK, 0.3))
